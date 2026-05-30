// =============================================================================
// CFRV32 - Register File (32 x 32bit)
//
// 功能: 双读口 + 单写口寄存器堆
//   - x0 硬连线为 0，写 x0 无效
//   - 写发生在 WB 段，读发生在 ID 段
//   - i_forwardD: WB→ID 同周期转发，解决"同一周期先写后读"问题
//     forwardD=1: rs1 用 WB 写数据; forwardD=2: rs2 用 WB 写数据
//
// 综合提示: 当前写法是组合逻辑读 (assign o_rs1/rs2_data = regs[addr]),
// 综合为 distributed RAM (LUTRAM), 不是 BRAM。BRAM 要求读数据从寄存器输出
// (1 周期延迟), 会破坏 ID 段同周期读的时序。32×32 用 ~32 个 LUT, 可以接受。
// 若扩展到 64+ 寄存器可考虑改为 BRAM + 提前读 (在 IF 段末读, ID 段锁存)。
// =============================================================================

module regfile (
    input           i_clk,
    input           i_rst_n,

    // ---- 写口 (WB stage) ----
    input           i_wr_en,            // 写使能
    input   [4:0]   i_wr_addr,          // 写目标寄存器
    input  [31:0]   i_wr_data,          // 写数据

    // ---- 读口 1 (ID stage, rs1) ----
    input   [4:0]   i_rs1_addr,
    output [31:0]   o_rs1_data,

    // ---- 读口 2 (ID stage, rs2) ----
    input   [4:0]   i_rs2_addr,
    output [31:0]   o_rs2_data,

    // ---- 同周期转发控制 (WB→ID bypass) ----
    input   [1:0]   i_forwardD          // 0=none, 1=forward to rs1, 2=forward to rs2
);

    // ---- 寄存器阵列 ----
    reg [31:0] regs [0:31];               // 32×32bit 寄存器阵列 (x0 硬连线为 0)

    // 仿真初始化: 清零所有寄存器, 避免 X 传播
    integer k;
    initial begin
        for (k = 0; k < 32; k = k + 1)
            regs[k] = 32'd0;
    end

    // ---- 读操作: 带同周期转发 ----
    // 如果 WB 阶段正在写且 rs_addr == wr_addr，返回 wr_data（bypass 新值）
    // 否则返回 regs 中锁存的值
    assign o_rs1_data = (i_forwardD == 2'd1) ? i_wr_data :
                        (i_rs1_addr == 5'd0) ? 32'd0 : regs[i_rs1_addr];

    assign o_rs2_data = (i_forwardD == 2'd2) ? i_wr_data :
                        (i_rs2_addr == 5'd0) ? 32'd0 : regs[i_rs2_addr];

    // ---- 写操作 ----
    always @(posedge i_clk) begin
        if (i_wr_en && (i_wr_addr != 5'd0))
            regs[i_wr_addr] <= i_wr_data;       // x0 不可写
    end

endmodule
