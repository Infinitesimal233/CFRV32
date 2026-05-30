// =============================================================================
// CFRV32 - Program Counter Register (IF stage)
//
// 功能: 维护当前 PC，支持:
//   - i_pc_stall : 流水线停顿（load-use hazard / AHB wait）
//   - i_pc_flush : IF 段刷新（branch taken / jump / exception）
//   - i_pc_next  : 下一 PC 值
// 复位后 PC = 0x00000000（与 link.lds ROM ORIGIN 一致）
// =============================================================================

module pc_reg (
    input           i_clk,
    input           i_rst_n,

    input           i_pc_stall,     // 1=停顿，PC 保持不变
    input           i_pc_flush,     // 1=刷新，PC 跳到 i_pc_next
    input  [31:0]   i_pc_next,      // 下一 PC 值（PC+4 / branch target / jump target / mtvec）

    output reg [31:0] o_pc          // 当前程序计数器
);

    // PC 更新条件: flush (跳转/异常) 或 未被 stall (正常流水)
    //   唯一不更新 PC 的情况: stall=1 且 flush=0 (AHB 等待 / load-use)
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            o_pc <= 32'h00000000;       // 复位到 ROM 起始地址
        end else if (i_pc_flush || !i_pc_stall) begin
            o_pc <= i_pc_next;          // 更新: flush 强制跳转 或 正常 pc+4
        end
    end

endmodule
