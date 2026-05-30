// =============================================================================
// CFRV32 - MEM/WB Pipeline Register
//
// 功能: 锁存访存结果，传递给 WB 段
//   传递内容:
//     - 控制信号: reg_wr, mem2reg
//     - 数据: mem_rdata（load 结果）, alu_result（运算结果）
//     - 写回目标: rd_addr
// =============================================================================

module mem_wb (
    input           i_clk,
    input           i_rst_n,

    input           i_stall,            // 1=保持当前值 (AHB wait)

    // ---- 控制信号 ----
    input           i_reg_wr,
    input           i_mem2reg,

    // ---- 数据 ----
    input  [31:0]   i_mem_rdata,        // 从 DRAM 读出的数据
    input  [31:0]   i_alu_result,       // ALU 运算结果
    input  [31:0]   i_link_pc,          // pc+4 (JAL/JALR 返回地址)
    input           i_link_sel,         // 1=WB 选 link_pc (JAL/JALR)
    input           i_csr_sel,          // CSR 指令标志
    input  [31:0]   i_csr_rdata,        // CSR 读数据

    // ---- 寄存器地址 / mem 控制 ----
    input   [4:0]   i_rd_addr,
    input   [2:0]   i_mem_op,           // funct3 (load/store 类型)
    input   [1:0]   i_addr_low,         // 地址低 2 位 (load 对齐用)

    // ---- 输出 ----
    output reg          o_reg_wr,
    output reg          o_mem2reg,

    output reg [31:0]   o_mem_rdata,
    output reg [31:0]   o_alu_result,
    output reg [31:0]   o_link_pc,
    output reg          o_link_sel,
    output reg          o_csr_sel,
    output reg [31:0]   o_csr_rdata,

    output reg  [4:0]   o_rd_addr,
    output reg  [2:0]   o_mem_op,
    output reg  [1:0]   o_addr_low
);

    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            o_reg_wr     <= 1'b0;
            o_mem2reg    <= 1'b0;
            o_mem_rdata  <= 32'h00000000;
            o_alu_result <= 32'h00000000;
            o_link_pc    <= 32'h00000000;
            o_link_sel   <= 1'b0;
            o_csr_sel    <= 1'b0;
            o_csr_rdata  <= 32'h00000000;
            o_rd_addr    <= 5'b00000;
            o_mem_op     <= 3'b000;
            o_addr_low   <= 2'b00;
        end else if (!i_stall) begin
            o_reg_wr     <= i_reg_wr;
            o_mem2reg    <= i_mem2reg;
            o_mem_rdata  <= i_mem_rdata;
            o_alu_result <= i_alu_result;
            o_link_pc    <= i_link_pc;
            o_link_sel   <= i_link_sel;
            o_csr_sel    <= i_csr_sel;
            o_csr_rdata  <= i_csr_rdata;
            o_rd_addr    <= i_rd_addr;
            o_mem_op     <= i_mem_op;
            o_addr_low   <= i_addr_low;
        end
    end

endmodule
