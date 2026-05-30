// =============================================================================
// CFRV32 - RV32I Instruction Decoder (ID stage)
//
// 功能: 从 32-bit 指令中提取所有控制信号
//
// 支持的指令格式:
//   R-type (0110011): ADD/SUB/SLL/SLT/SLTU/XOR/SRL/SRA/OR/AND
//   I-type (0010011): ADDI/SLTI/SLTIU/XORI/ORI/ANDI/SLLI/SRLI/SRAI
//   I-type (0000011): LW/LH/LB/LHU/LBU
//   S-type (0100011): SW/SH/SB
//   B-type (1100011): BEQ/BNE/BLT/BGE/BLTU/BGEU
//   J-type (1101111): JAL
//   I-type (1100111): JALR
//   U-type (0110111): LUI
//   U-type (0010111): AUIPC
//   SYSTEM (1110011): CSRRW/CSRRS/CSRRC/CSRRWI/CSRRSI/CSRRCI/ECALL/EBREAK/MRET
// =============================================================================

module decoder (
    input  [31:0]   i_instr,            // 32-bit RISC-V 指令

    // ---- ALU 控制 ----
    output reg [3:0] o_alu_ctrl,        // ALU 操作码

    // ---- 写回控制 ----
    output reg       o_reg_wr,          // 寄存器写使能
    output reg       o_mem2reg,         // 0=mem_rdata, 1=alu_result → WB

    // ---- 访存控制 ----
    output reg       o_mem_wr,          // 写内存使能
    output reg       o_mem_rd,          // 读内存使能
    output reg [2:0] o_mem_op,          // funct3 (000=byte,001=half,010=word,100=u_byte,101=u_half)

    // ---- 数据通路控制 ----
    output reg       o_alu_src,         // 0=reg2, 1=imm → ALU data1
    output reg       o_pc_sel,          // 1=ALU src1 选 PC (AUIPC)
    output reg       o_link_sel,        // 1=WB 数据选 pc+4 (JAL/JALR)

    // ---- 分支/跳转 ----
    output reg [2:0] o_branch_type,     // funct3: 000=BEQ,001=BNE,100=BLT,101=BGE,110=BLTU,111=BGEU
    output reg       o_branch,          // 1=当前指令为 B-type
    output reg       o_jump,            // 1=JAL/JALR
    output reg       o_jalr,            // 1=JALR（需要 rs1 数据计算目标）

    // ---- CSR / 特权 ----
    output reg       o_csr_sel,         // 1=CSR 指令
    output reg       o_ecall,           // 1=ECALL
    output reg       o_ebreak,          // 1=EBREAK
    output reg       o_mret,            // 1=MRET
    output reg       o_illegal          // 1=非法指令
);

    // ---- 指令字段提取 ----
    wire [6:0] opcode = i_instr[6:0];      // 指令操作码
    wire [2:0] funct3 = i_instr[14:12];    // 指令 funct3 字段
    wire [6:0] funct7 = i_instr[31:25];    // 指令 funct7 字段
    wire       bit30  = i_instr[30];    // funct7[5], 区分 ADD/SUB, SRL/SRA

    // ---- opcode 常量 ----
    localparam R_TYPE  = 7'b0110011;       // R-type: ADD/SUB/SLL/SLT/XOR/SRL/SRA/OR/AND
    localparam I_ALU   = 7'b0010011;       // I-type ALU: ADDI/SLTI/SLTIU/XORI/ORI/ANDI/SLLI/SRLI/SRAI
    localparam I_LD    = 7'b0000011;       // I-type Load: LB/LH/LW/LBU/LHU
    localparam S_TYPE  = 7'b0100011;       // S-type Store: SB/SH/SW
    localparam B_TYPE  = 7'b1100011;       // B-type Branch: BEQ/BNE/BLT/BGE/BLTU/BGEU
    localparam JAL     = 7'b1101111;       // J-type: JAL
    localparam JALR    = 7'b1100111;       // I-type: JALR
    localparam LUI     = 7'b0110111;       // U-type: LUI
    localparam AUIPC   = 7'b0010111;       // U-type: AUIPC
    localparam SYSTEM  = 7'b1110011;       // SYSTEM: ECALL/EBREAK/MRET/CSR

    // ---- ALU 操作码 ----
    localparam ALU_ADD  = 4'b0000;         // 加法 (ADD/ADDI/LW/SW/AUIPC 等)
    localparam ALU_SUB  = 4'b0001;         // 减法 (SUB)
    localparam ALU_SLL  = 4'b0010;         // 逻辑左移 (SLL/SLLI)
    localparam ALU_SLT  = 4'b0011;         // 有符号比较 (SLT/SLTI)
    localparam ALU_SLTU = 4'b0100;         // 无符号比较 (SLTU/SLTUI)
    localparam ALU_XOR  = 4'b0101;         // 异或 (XOR/XORI)
    localparam ALU_SRL  = 4'b0110;         // 逻辑右移 (SRL/SRLI)
    localparam ALU_SRA  = 4'b0111;         // 算术右移 (SRA/SRAI)
    localparam ALU_OR   = 4'b1000;         // 或 (OR/ORI)
    localparam ALU_AND  = 4'b1001;         // 与 (AND/ANDI)
    localparam ALU_SRC1 = 4'b1010;         // 直通 src1 (LUI/JAL/JALR)

    // ---- 主体 ----
    always @(*) begin
        // ---- 默认值（NOP / 非法指令） ----
        o_alu_ctrl     = ALU_ADD;
        o_reg_wr       = 1'b0;
        o_mem2reg      = 1'b0;
        o_mem_wr       = 1'b0;
        o_mem_rd       = 1'b0;
        o_mem_op       = funct3;
        o_alu_src      = 1'b0;
        o_pc_sel       = 1'b0;
        o_link_sel     = 1'b0;
        o_branch_type  = funct3;
        o_branch       = 1'b0;
        o_jump         = 1'b0;
        o_jalr         = 1'b0;
        o_csr_sel      = 1'b0;
        o_ecall        = 1'b0;
        o_ebreak       = 1'b0;
        o_mret         = 1'b0;
        o_illegal      = 1'b0;

        case (opcode)
            // ---- R-type: ADD/SUB/SLL/SLT/SLTU/XOR/SRL/SRA/OR/AND ----
            R_TYPE: begin
                o_reg_wr  = 1'b1;
                o_mem2reg = 1'b1;       // WB 来自 ALU 结果
                o_alu_src = 1'b0;       // data1 = reg2 (不是立即数)
                case ({bit30, funct3})
                    {1'b0, 3'b000}: o_alu_ctrl = ALU_ADD;
                    {1'b1, 3'b000}: o_alu_ctrl = ALU_SUB;
                    {1'b0, 3'b001}: o_alu_ctrl = ALU_SLL;
                    {1'b0, 3'b010}: o_alu_ctrl = ALU_SLT;
                    {1'b0, 3'b011}: o_alu_ctrl = ALU_SLTU;
                    {1'b0, 3'b100}: o_alu_ctrl = ALU_XOR;
                    {1'b0, 3'b101}: o_alu_ctrl = ALU_SRL;
                    {1'b1, 3'b101}: o_alu_ctrl = ALU_SRA;
                    {1'b0, 3'b110}: o_alu_ctrl = ALU_OR;
                    {1'b0, 3'b111}: o_alu_ctrl = ALU_AND;
                    default:        o_illegal = 1'b1;
                endcase
            end

            // ---- I-type ALU: ADDI/SLTI/SLTIU/XORI/ORI/ANDI/SLLI/SRLI/SRAI ----
            I_ALU: begin
                o_reg_wr  = 1'b1;
                o_mem2reg = 1'b1;
                o_alu_src = 1'b1;       // data1 = imm
                // 非移位指令 (ADDI/SLTI/SLTIU/XORI/ORI/ANDI): bit30 是立即数位, 忽略
                // 移位指令 (SLLI/SRLI/SRAI): bit30=funct7[5] 区分 SRLI(0)/SRAI(1)
                case (funct3)
                    3'b000: o_alu_ctrl = ALU_ADD;   // ADDI
                    3'b010: o_alu_ctrl = ALU_SLT;   // SLTI
                    3'b011: o_alu_ctrl = ALU_SLTU;  // SLTIU
                    3'b100: o_alu_ctrl = ALU_XOR;   // XORI
                    3'b110: o_alu_ctrl = ALU_OR;    // ORI
                    3'b111: o_alu_ctrl = ALU_AND;   // ANDI
                    3'b001: begin                   // SLLI (funct7=0000000)
                        if (bit30) o_illegal = 1'b1; else o_alu_ctrl = ALU_SLL;
                    end
                    3'b101: begin                   // SRLI (funct7=0000000) / SRAI (funct7=0100000)
                        if (bit30) o_alu_ctrl = ALU_SRA; else o_alu_ctrl = ALU_SRL;
                    end
                    default: o_illegal = 1'b1;
                endcase
            end

            // ---- I-type Load: LW/LH/LB/LHU/LBU ----
            I_LD: begin
                o_reg_wr  = 1'b1;
                o_mem2reg = 1'b0;       // WB 来自内存读出
                o_mem_rd  = 1'b1;
                o_alu_src = 1'b1;       // data1 = imm (地址偏移)
                o_alu_ctrl = ALU_ADD;   // 地址 = rs1 + offset
                if (funct3 == 3'b011 || funct3 == 3'b110 || funct3 == 3'b111)
                    o_illegal = 1'b1;
            end

            // ---- S-type Store: SW/SH/SB ----
            S_TYPE: begin
                o_reg_wr  = 1'b0;
                o_mem_wr  = 1'b1;
                o_alu_src = 1'b1;
                o_alu_ctrl = ALU_ADD;
                if (funct3 != 3'b000 && funct3 != 3'b001 && funct3 != 3'b010)
                    o_illegal = 1'b1;    // SB(000) / SH(001) / SW(010) 之外均保留
            end

            // ---- B-type Branch: BEQ/BNE/BLT/BGE/BLTU/BGEU ----
            B_TYPE: begin
                o_reg_wr      = 1'b0;
                o_branch      = 1'b1;
                o_branch_type = funct3;
                o_alu_ctrl    = ALU_SUB;
                o_alu_src     = 1'b0;
                if (funct3 == 3'b010 || funct3 == 3'b011)
                    o_illegal = 1'b1;    // funct3=010/011 保留
            end

            // ---- J-type JAL ----
            JAL: begin
                o_reg_wr   = 1'b1;
                o_mem2reg  = 1'b1;
                o_jump     = 1'b1;
                o_link_sel = 1'b1;       // WB ← pc+4
                o_alu_ctrl = ALU_ADD;
                o_alu_src  = 1'b0;
            end

            // ---- I-type JALR ----
            JALR: begin
                o_reg_wr   = 1'b1;
                o_mem2reg  = 1'b1;
                o_jump     = 1'b1;
                o_jalr     = 1'b1;
                o_link_sel = 1'b1;       // WB ← pc+4
                o_alu_ctrl = ALU_ADD;
                o_alu_src  = 1'b1;
                if (funct3 != 3'b000)
                    o_illegal = 1'b1;
            end

            // ---- U-type LUI ----
            LUI: begin
                o_reg_wr  = 1'b1;
                o_mem2reg = 1'b1;
                o_alu_src  = 1'b1;
                o_alu_ctrl = ALU_SRC1;
            end

            // ---- U-type AUIPC ----
            AUIPC: begin
                o_reg_wr  = 1'b1;
                o_mem2reg = 1'b1;
                o_alu_src  = 1'b1;
                o_pc_sel   = 1'b1;       // ALU src1 ← PC
                o_alu_ctrl = ALU_ADD;    // rd ← PC + imm
            end

            // ---- SYSTEM: ECALL / EBREAK / MRET / CSR ----
            SYSTEM: begin
                if (funct3 == 3'b000) begin
                    // 特权指令: funct12 (instr[31:20]) 区分
                    if (i_instr[31:20] == 12'h000)
                        o_ecall = 1'b1;              // ECALL
                    else if (i_instr[31:20] == 12'h001)
                        o_ebreak = 1'b1;             // EBREAK
                    else if (i_instr[31:20] == 12'h302)
                        o_mret = 1'b1;               // MRET
                    else
                        o_illegal = 1'b1;
                end else if (funct3 != 3'b100) begin
                    // CSR 指令: 001=RW, 010=RS, 011=RC, 101=RWI, 110=RSI, 111=RCI
                    o_csr_sel = 1'b1;
                    o_reg_wr  = 1'b1;
                    o_mem2reg = 1'b1;
                end else begin
                    o_illegal = 1'b1;    // funct3=100 保留
                end
            end

            default: begin
                o_illegal = 1'b1;
            end
        endcase
    end

endmodule
