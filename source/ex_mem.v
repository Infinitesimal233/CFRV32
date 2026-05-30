// =============================================================================
// CFRV32 - EX/MEM Pipeline Register
//
// 功能: 锁存执行结果，传递给 MEM 段
//   传递内容:
//     - 控制信号: reg_wr, mem2reg, mem_wr, mem_rd, mem_op
//     - 数据: alu_result（地址或运算结果）, rs2_data（store 数据）
//     - 写回目标: rd_addr
// =============================================================================

module ex_mem (
    input           i_clk,
    input           i_rst_n,

    input           i_stall,            // 1=保持当前值 (AHB wait)

    // ---- 控制信号 ----
    input           i_reg_wr,
    input           i_mem2reg,
    input           i_mem_wr,
    input           i_mem_rd,
    input   [2:0]   i_mem_op,

    // ---- 数据 ----
    input  [31:0]   i_alu_result,
    input  [31:0]   i_rs2_data,

    // ---- PC (for exception reporting) ----
    input  [31:0]   i_pc,               // 指令 PC (随流水线传递, 用于异常报告)

    // ---- JAL/JALR 链接地址 ----
    input  [31:0]   i_link_pc,          // pc+4 (JAL/JALR 的返回地址)
    input           i_link_sel,         // 1=WB 选 link_pc

    // ---- CSR 数据 ----
    input           i_csr_sel,
    input  [31:0]   i_csr_rdata,

    // ---- 寄存器地址 ----
    input   [4:0]   i_rd_addr,

    // ---- 输出 ----
    output reg          o_reg_wr,
    output reg          o_mem2reg,
    output reg          o_mem_wr,
    output reg          o_mem_rd,
    output reg  [2:0]   o_mem_op,

    output reg [31:0]   o_pc,
    output reg [31:0]   o_alu_result,
    output reg [31:0]   o_rs2_data,
    output reg [31:0]   o_link_pc,
    output reg          o_link_sel,
    output reg          o_csr_sel,
    output reg [31:0]   o_csr_rdata,

    output reg  [4:0]   o_rd_addr
);

    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            o_pc         <= 32'h00000000;
            o_reg_wr     <= 1'b0;
            o_mem2reg    <= 1'b0;
            o_mem_wr     <= 1'b0;
            o_mem_rd     <= 1'b0;
            o_mem_op     <= 3'b000;
            o_alu_result <= 32'h00000000;
            o_rs2_data   <= 32'h00000000;
            o_link_pc    <= 32'h00000000;
            o_link_sel   <= 1'b0;
            o_csr_sel    <= 1'b0;
            o_csr_rdata  <= 32'h00000000;
            o_rd_addr    <= 5'b00000;
        end else if (!i_stall) begin
            o_pc         <= i_pc;
            o_reg_wr     <= i_reg_wr;
            o_mem2reg    <= i_mem2reg;
            o_mem_wr     <= i_mem_wr;
            o_mem_rd     <= i_mem_rd;
            o_mem_op     <= i_mem_op;
            o_alu_result <= i_alu_result;
            o_rs2_data   <= i_rs2_data;
            o_link_pc    <= i_link_pc;
            o_link_sel   <= i_link_sel;
            o_csr_sel    <= i_csr_sel;
            o_csr_rdata  <= i_csr_rdata;
            o_rd_addr    <= i_rd_addr;
        end
    end

endmodule
