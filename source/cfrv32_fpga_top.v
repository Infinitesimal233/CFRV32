`timescale 1ns / 10ps
// CFRV32 FPGA Top-Level Wrapper for ALINX AXU15EG
// Part: xczu15eg-ffvb1156-2-i
//
// Wraps cfrv32_soc with:
//   - IBUFDS + BUFG for 200MHz differential clock
//   - Internal power-on reset counter + external PL_KEY
//   - Debug ports left unconnected (optimized away by synthesis)

module cfrv32_fpga_top #
(
    parameter IRAM_DEPTH    = 4096,         // 16KB
    parameter DRAM_DEPTH    = 4096,         // 16KB
    parameter IRAM_HEX_FILE = "code.hex",
    parameter DRAM_HEX_FILE = "data.hex",

    parameter CLK_FREQ      = 200_000_000,
    parameter BAUD_RATE     = 115200,
    parameter FIFO_DEPTH    = 256
) (
    input         i_sys_clk_p,     // 200MHz diff clk P (AL8)
    input         i_sys_clk_n,     // 200MHz diff clk N (AL7)
    input         i_ext_rst_n,     // PL KEY, low-active (AN12)
    output        o_led1,          // PL_LED1 (AM13)
    output        o_led2,          // PL_LED2 (AP12)
    output        o_ser_tx,        // PL UART TX (D10)
    input         i_ser_rx         // PL UART RX (D11)
);

    // ---- Clock: 200MHz differential -> single-ended global clock ----
    wire clk_unbuf;
    wire clk;

    IBUFDS u_ibufds (
        .I  (i_sys_clk_p),
        .IB (i_sys_clk_n),
        .O  (clk_unbuf)
    );

    BUFG u_bufg (
        .I (clk_unbuf),
        .O (clk)
    );

    // ---- Reset: internal POR + external PL_KEY ----
    reg [7:0] rst_cnt = 8'd0;
    always @(posedge clk) begin
        if (rst_cnt != 255)
            rst_cnt <= rst_cnt + 1;
    end
    wire rst_n_por = (rst_cnt == 255);
    wire rst_n = rst_n_por && i_ext_rst_n;

    // ---- SoC instantiation ----
    wire [31:0] gpio_out;

    cfrv32_soc #(
        .IRAM_DEPTH     (IRAM_DEPTH),
        .DRAM_DEPTH     (DRAM_DEPTH),
        .IRAM_HEX_FILE  (IRAM_HEX_FILE),
        .DRAM_HEX_FILE  (DRAM_HEX_FILE),

        .CLK_FREQ       (CLK_FREQ  ),
        .BAUD_RATE      (BAUD_RATE ),
        .FIFO_DEPTH     (FIFO_DEPTH)
    ) u_soc (
        .i_clk              (clk),
        .i_rst_n            (rst_n),
        .i_gpio_in          (32'd0),
        .o_gpio_out         (gpio_out),
        .i_ser_rx           (i_ser_rx),
        .o_ser_tx           (o_ser_tx),
        // Debug ports — not connected, optimized away
        .o_dbg_pc           (),
        .o_dbg_instr        (),
        .o_dbg_timer_irq    (),
        .o_dbg_mtime_lo     (),
        .o_dbg_mtimecmp_lo  (),
        .o_dbg_mtimecmp_hi  ()
    );

    // ---- GPIO mapping: only low 2 bits connected to board LEDs ----
    assign o_led1 = gpio_out[0];
    assign o_led2 = gpio_out[1];

endmodule
