// =============================================================================
// CFRV32 - ID/EX Pipeline Register
//
// 功能: 锁存译码结果，传递给 EX 段
//   - i_flush: 1=注入 bubble（控制信号清零 → NOP）
//   传递内容:
//     - 控制信号: reg_wr, mem2reg, mem_wr, mem_rd, mem_op
//     - ALU 相关: alu_ctrl, alu_src, rs1_data, rs2_data, imm
//     - CSR 写端口: csr_wr, csr_addr, csr_wdata, csr_op (EX 段写 CSR)
//     - 写回目标: rd_addr
//     - 源寄存器地址: rs1_addr, rs2_addr（用于 forwarding 判断）
// =============================================================================

module id_ex (
    input           i_clk,
    input           i_rst_n,

    input           i_flush,            // 1=注入 NOP bubble
    input           i_stall,            // 1=保持当前值 (AHB wait)

    // ---- 控制信号 ----
    input           i_reg_wr,
    input           i_mem2reg,          // 0=mem_rdata → WB, 1=alu_result → WB
    input           i_mem_wr,
    input           i_mem_rd,
    input   [2:0]   i_mem_op,           // funct3: 000=byte, 001=half, 010=word
    input           i_alu_src,          // 0=reg2, 1=imm
    input   [3:0]   i_alu_ctrl,
    input           i_jalr,             // JALR flag
    input           i_pc_sel,           // 1=AUIPC: ALU src1 选 PC
    input           i_link_sel,         // 1=JAL/JALR: WB 写 pc+4 到 rd
    input           i_branch,           // B-type 分支指令标志
    input   [2:0]   i_branch_type,      // 分支类型 (funct3)
    input           i_csr_sel,          // CSR 指令标志
    input  [31:0]   i_csr_rdata,        // CSR 读数据

    // ---- CSR 写端口 (ID 段产生, EX 段写入 CSR) ----
    input           i_csr_wr,
    input  [11:0]   i_csr_addr,
    input  [31:0]   i_csr_wdata,
    input   [2:0]   i_csr_op,

    // ---- 数据 ----
    input  [31:0]   i_pc,               // ID 段 PC (用于 AUIPC / JAL/JALR)
    input  [31:0]   i_rs1_data,
    input  [31:0]   i_rs2_data,
    input  [31:0]   i_imm,

    // ---- 寄存器地址 ----
    input   [4:0]   i_rd_addr,
    input   [4:0]   i_rs1_addr,
    input   [4:0]   i_rs2_addr,

    // ---- 输出 ----
    output reg          o_reg_wr,
    output reg          o_mem2reg,
    output reg          o_mem_wr,
    output reg          o_mem_rd,
    output reg  [2:0]   o_mem_op,
    output reg          o_alu_src,
    output reg  [3:0]   o_alu_ctrl,
    output reg          o_jalr,
    output reg          o_pc_sel,
    output reg          o_link_sel,
    output reg          o_branch,
    output reg  [2:0]   o_branch_type,
    output reg          o_csr_sel,
    output reg [31:0]   o_csr_rdata,

    // ---- CSR 写端口输出 (已寄存) ----
    output reg          o_csr_wr_ex,
    output reg [11:0]   o_csr_addr_ex,
    output reg [31:0]   o_csr_wdata_ex,
    output reg  [2:0]   o_csr_op_ex,

    output reg [31:0]   o_pc,
    output reg [31:0]   o_rs1_data,
    output reg [31:0]   o_rs2_data,
    output reg [31:0]   o_imm,

    output reg  [4:0]   o_rd_addr,
    output reg  [4:0]   o_rs1_addr,
    output reg  [4:0]   o_rs2_addr
);

    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            o_reg_wr    <= 1'b0;
            o_mem2reg   <= 1'b0;
            o_mem_wr    <= 1'b0;
            o_mem_rd    <= 1'b0;
            o_mem_op    <= 3'b000;
            o_alu_src   <= 1'b0;
            o_alu_ctrl  <= 4'b0000;
            o_jalr      <= 1'b0;
            o_pc_sel    <= 1'b0;
            o_link_sel  <= 1'b0;
            o_branch    <= 1'b0;
            o_branch_type <= 3'b000;
            o_csr_sel   <= 1'b0;
            o_csr_rdata <= 32'h00000000;
            o_csr_wr_ex   <= 1'b0;
            o_csr_addr_ex <= 12'd0;
            o_csr_wdata_ex <= 32'd0;
            o_csr_op_ex   <= 3'd0;
            o_pc        <= 32'h00000000;
            o_rs1_data  <= 32'h00000000;
            o_rs2_data  <= 32'h00000000;
            o_imm       <= 32'h00000000;
            o_rd_addr   <= 5'b00000;
            o_rs1_addr  <= 5'b00000;
            o_rs2_addr  <= 5'b00000;
        end else if (i_stall) begin
            // Stall overrides flush: if the instruction in EX cannot advance
            // to MEM (eg. AHB wait), preserve it.  Flushing here would drop a
            // load whose result is needed by a stalled branch in ID — a
            // simultaneous APB-store stall + load-use hazard would lose the
            // load instruction permanently.
        end else if (i_flush) begin
            o_reg_wr    <= 1'b0;
            o_mem2reg   <= 1'b0;
            o_mem_wr    <= 1'b0;
            o_mem_rd    <= 1'b0;
            o_mem_op    <= 3'b000;
            o_alu_src   <= 1'b0;
            o_alu_ctrl  <= 4'b0000;
            o_jalr      <= 1'b0;
            o_pc_sel    <= 1'b0;
            o_link_sel  <= 1'b0;
            o_branch    <= 1'b0;
            o_branch_type <= 3'b000;
            o_csr_sel   <= 1'b0;
            o_csr_rdata <= 32'h00000000;
            o_csr_wr_ex   <= 1'b0;
            o_csr_addr_ex <= 12'd0;
            o_csr_wdata_ex <= 32'd0;
            o_csr_op_ex   <= 3'd0;
            o_pc        <= i_pc;
            o_rs1_data  <= i_rs1_data;
            o_rs2_data  <= i_rs2_data;
            o_imm       <= i_imm;
            o_rd_addr   <= i_rd_addr;
            o_rs1_addr  <= i_rs1_addr;
            o_rs2_addr  <= i_rs2_addr;
        end else begin
            o_csr_rdata <= i_csr_rdata;
            o_csr_wr_ex   <= i_csr_wr;
            o_csr_addr_ex <= i_csr_addr;
            o_csr_wdata_ex <= i_csr_wdata;
            o_csr_op_ex   <= i_csr_op;
            o_reg_wr    <= i_reg_wr;
            o_mem2reg   <= i_mem2reg;
            o_mem_wr    <= i_mem_wr;
            o_mem_rd    <= i_mem_rd;
            o_mem_op    <= i_mem_op;
            o_alu_src   <= i_alu_src;
            o_alu_ctrl  <= i_alu_ctrl;
            o_jalr      <= i_jalr;
            o_pc_sel    <= i_pc_sel;
            o_link_sel  <= i_link_sel;
            o_branch    <= i_branch;
            o_branch_type <= i_branch_type;
            o_csr_sel   <= i_csr_sel;
            o_pc        <= i_pc;
            o_rs1_data  <= i_rs1_data;
            o_rs2_data  <= i_rs2_data;
            o_imm       <= i_imm;
            o_rd_addr   <= i_rd_addr;
            o_rs1_addr  <= i_rs1_addr;
            o_rs2_addr  <= i_rs2_addr;
        end
    end

endmodule
