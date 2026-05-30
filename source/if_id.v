// =============================================================================
// CFRV32 - IF/ID Pipeline Register
//
// 功能: 锁存取指结果，传递给 ID 段
//   - i_if_flush: 1=注入 NOP (0x00000013 = addi x0,x0,0)
//   - i_stall:    1=保持当前值 (load-use 或 AHB stall)
// =============================================================================

module if_id (
    input           i_clk,
    input           i_rst_n,

    input           i_if_flush,         // 1=刷新 IF/ID
    input           i_stall,            // 1=流水线停顿，保持当前值
    input  [31:0]   i_pc,               // 当前取指地址
    input  [31:0]   i_instr,            // 取出的指令

    output reg [31:0] o_pc,             // 传递给 ID 段的 PC
    output reg [31:0] o_instr           // 传递给 ID 段的指令
);

    // NOP 指令: addi x0, x0, 0
    localparam NOP = 32'h00000013;

    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            o_pc    <= 32'h00000000;
            o_instr <= NOP;
        end else if (i_if_flush) begin
            o_pc    <= 32'h00000000;
            o_instr <= NOP;
        end else if (!i_stall) begin
            o_pc    <= i_pc;
            o_instr <= i_instr;
        end
    end

endmodule
