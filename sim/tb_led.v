`timescale 1ns / 100ps
// =============================================================================
// tb_led — 验证 cfrv32_fpga_top LED 交替闪烁功能
//
// 连接关系:
//   cfrv32_fpga_top (device under test)
//     ├── 200MHz 差分时钟由 testbench 产生
//     ├── POR 复位 + PL_KEY 释放
//     ├── UART RX 接空闲 (1)
//     └── LED1/2 输出检查
//
// 预期行为:
//   上电后 GPIO_DIR=0x03, GPIO_OUT=0x01 (LED1亮, LED2灭)
//   1us 后 GPIO_OUT=0x02 (LED1灭, LED2亮), 如此往复
//   每次翻转 = 200 个时钟周期 @ 200MHz
// =============================================================================

module tb_led;

    // ---- DUT ports ----
    reg         i_sys_clk_p;
    reg         i_sys_clk_n;
    reg         i_ext_rst_n;
    wire        o_led1;
    wire        o_led2;
    wire        o_ser_tx;
    wire        i_ser_rx;

    // ---- 200MHz differential clock (period = 5ns, half = 2.5ns) ----
    // P: rises at 0ns, falls at 2.5ns, repeats every 5ns
    // N: 180 degrees out of phase (rises at 2.5ns, falls at 5ns)
    always #2.5 i_sys_clk_p = ~i_sys_clk_p;
    always #2.5 i_sys_clk_n = ~i_sys_clk_n;

    // ---- Reset sequence ----
    initial begin
        i_sys_clk_p  = 1'b0;
        i_sys_clk_n  = 1'b1;
        i_ext_rst_n  = 1'b0;       // 按住复位

        // 保持复位 256 个周期 (确保超过 POR 计数器的 255)
        #(256 * 5);
        i_ext_rst_n = 1'b1;        // 释放复位

        // 跑 2000 个时钟周期 (约 10us, 足够看 5 次完整翻转)
        #(2000 * 5);

        $display("========================================");
        $display("  tb_led: Simulation finished");
        $display("  LED1 = %b, LED2 = %b", o_led1, o_led2);
        $display("  UART TX = %b", o_ser_tx);
        $display("========================================");
        $finish;
    end

    // ---- UART RX 接空闲 (空闲 = 高电平) ----
    assign i_ser_rx = 1'b1;

    // ---- Device Under Test ----
    cfrv32_fpga_top #(
        .IRAM_DEPTH    (4096),
        .DRAM_DEPTH    (4096),
        .IRAM_HEX_FILE ("code.hex"),
        .DRAM_HEX_FILE ("data.hex"),
        .CLK_FREQ      (200_000_000),
        .BAUD_RATE     (115200),
        .FIFO_DEPTH    (256)
    ) u_dut (
        .i_sys_clk_p    (i_sys_clk_p),
        .i_sys_clk_n    (i_sys_clk_n),
        .i_ext_rst_n    (i_ext_rst_n),
        .o_led1         (o_led1),
        .o_led2         (o_led2),
        .o_ser_tx       (o_ser_tx),
        .i_ser_rx       (i_ser_rx)
    );

    // ---- 监控 LED 变化 ----
    reg prev_led1, prev_led2;
    integer led_change_count;

    initial begin
        prev_led1 = 1'b0;
        prev_led2 = 1'b0;
        led_change_count = 0;
    end

    always @(o_led1, o_led2) begin
        if (o_led1 !== prev_led1 || o_led2 !== prev_led2) begin
            $display("[%0t] LED changed: led1=%b led2=%b (change #%0d)",
                     $time, o_led1, o_led2, led_change_count);
            prev_led1 = o_led1;
            prev_led2 = o_led2;
            led_change_count = led_change_count + 1;
        end
    end

    // ---- Dump waveform ----
    initial begin
        $dumpfile("tb_led.vcd");
        $dumpvars(0, tb_led);
    end

endmodule
