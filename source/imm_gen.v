// =============================================================================
// CFRV32 - Immediate Generator (ID stage)
//
// 功能: 从 32-bit 指令中提取立即数，支持 5 种 RISC-V 立即数格式:
//   I-type  (ADDI/LW/JALR/CSR): {20{instr[31]}, instr[31:20]}
//   S-type  (SW):               {20{instr[31]}, instr[31:25], instr[11:7]}
//   B-type  (BEQ/BNE/...):      {19{instr[31]}, instr[31], instr[7], instr[30:25], instr[11:8], 1'b0}
//   U-type  (LUI/AUIPC):        {instr[31:12], 12'b0}
//   J-type  (JAL):              {11{instr[31]}, instr[31], instr[19:12], instr[20], instr[30:21], 1'b0}
// =============================================================================

module imm_gen (
    input  [31:0]   i_instr,            // 完整指令
    output reg [31:0] o_imm             // 符号扩展后的 32-bit 立即数
);

    // ---- opcode 常量 ----
    localparam I_TYPE_ALU = 7'b0010011;  // ADDI, SLTI, ...
    localparam I_TYPE_LD  = 7'b0000011;  // LW, LH, LB, ...
    localparam I_TYPE_JR  = 7'b1100111;  // JALR
    localparam S_TYPE     = 7'b0100011;  // SW, SH, SB
    localparam B_TYPE     = 7'b1100011;  // BEQ, BNE, ...
    localparam U_TYPE     = 7'b0110111;  // LUI
    localparam UA_TYPE    = 7'b0010111;  // AUIPC
    localparam J_TYPE     = 7'b1101111;  // JAL

    // ---- 信号声明 ----
    wire [6:0] opcode = i_instr[6:0];      // 指令操作码 (决定立即数格式)

    // ---- 主体 ----
    always @(*) begin
        case (opcode)
            I_TYPE_ALU, I_TYPE_LD, I_TYPE_JR:
                o_imm = {{20{i_instr[31]}}, i_instr[31:20]};

            S_TYPE:
                o_imm = {{20{i_instr[31]}}, i_instr[31:25], i_instr[11:7]};

            B_TYPE:
                o_imm = {{19{i_instr[31]}}, i_instr[31], i_instr[7], i_instr[30:25], i_instr[11:8], 1'b0};

            U_TYPE, UA_TYPE:
                o_imm = {i_instr[31:12], 12'b0};

            J_TYPE:
                o_imm = {{11{i_instr[31]}}, i_instr[31], i_instr[19:12], i_instr[20], i_instr[30:21], 1'b0};

            default:
                o_imm = 32'b0;
        endcase
    end

endmodule
