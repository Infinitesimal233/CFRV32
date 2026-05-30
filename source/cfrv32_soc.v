`timescale 1ns / 10ps
// =============================================================================
// CFRV32 SoC — Top-Level Integration
//
//   cfrv32_core (AHB Master) → apb_bridge (AHB Slave → APB Master)
//       → apb_decoder → GPIO / UART / MTIME
//
// Address map:
//   0x0000_0000  IRAM 16KB   (core internal)
//   0x0000_4000  DRAM 16KB   (core internal)
//   0x1000_0000  GPIO 256B   (APB)
//   0x1000_0100  UART 256B   (APB)
//   0x1000_0200  MTIME 256B  (APB)
// =============================================================================

module cfrv32_soc #(
    parameter IRAM_DEPTH    = 4096,         // 16KB
    parameter DRAM_DEPTH    = 4096,         // 16KB
    parameter IRAM_HEX_FILE = "iram.hex",
    parameter DRAM_HEX_FILE = "dram.hex",

    parameter CLK_FREQ      = 50_000_000,
    parameter BAUD_RATE     = 115200,
    parameter FIFO_DEPTH    = 256
) (
    input           i_clk,
    input           i_rst_n,

    // GPIO
    input  [31:0]   i_gpio_in,
    output [31:0]   o_gpio_out,

    // UART
    input           i_ser_rx,
    output          o_ser_tx,

    // Debug
    output [31:0]   o_dbg_pc,
    output [31:0]   o_dbg_instr,

    // Timer debug
    output          o_dbg_timer_irq,
    output [31:0]   o_dbg_mtime_lo,
    output [31:0]   o_dbg_mtimecmp_lo,
    output [31:0]   o_dbg_mtimecmp_hi
);

    // ---- cfrv32_core ----
    wire [31:0] core_ahb_haddr;
    wire       core_ahb_hwrite;
    wire [2:0] core_ahb_hsize;
    wire [31:0] core_ahb_hwdata;
    wire [31:0] core_ahb_hrdata;
    wire       core_ahb_hready;
    wire       core_ahb_hresp;  // unused (AHB-Lite always OK)

    wire timer_irq, ext_irq;

    cfrv32_core #(
        .PC_START       (32'h00000000),
        .IRAM_DEPTH     (IRAM_DEPTH),
        .DRAM_DEPTH     (DRAM_DEPTH),
        .IRAM_HEX_FILE  (IRAM_HEX_FILE),
        .DRAM_HEX_FILE  (DRAM_HEX_FILE)
    ) u_core (
        .i_clk          (i_clk),
        .i_rst_n        (i_rst_n),
        .i_timer_irq    (timer_irq),
        .i_ext_irq      (ext_irq),
        .i_soft_irq     (1'b0),

        .o_ahb_haddr    (core_ahb_haddr),
        .o_ahb_hwrite   (core_ahb_hwrite),
        .o_ahb_hsize    (core_ahb_hsize),
        .o_ahb_hwdata   (core_ahb_hwdata),
        .i_ahb_hrdata   (core_ahb_hrdata),
        .i_ahb_hready   (core_ahb_hready),
        .i_ahb_hresp    (1'b0),

        .o_dbg_pc       (o_dbg_pc),
        .o_dbg_instr    (o_dbg_instr),
        .o_dbg_stall    (),
        .o_dbg_mem_wr   (),
        .o_dbg_mem_addr (),
        .o_dbg_mem_wdata()
    );

    // ---- AHB-to-APB Bridge ----
    wire apb_hsel = (core_ahb_haddr[31:12] == 20'h10000);
    wire bridge_hready;
    wire [31:0] bridge_hrdata;

    wire apb_psel, apb_penable, apb_pwrite;
    wire [31:0] apb_paddr, apb_pwdata, apb_prdata;
    wire apb_pready;

    apb_bridge u_bridge (
        .i_hclk     (i_clk),
        .i_hreset_n (i_rst_n),
        .i_hsel     (apb_hsel),
        .i_hwrite   (core_ahb_hwrite),
        .i_hsize    (core_ahb_hsize),
        .i_haddr    (core_ahb_haddr),
        .i_hwdata   (core_ahb_hwdata),
        .o_hready   (bridge_hready),
        .o_hrdata   (bridge_hrdata),

        .o_psel     (apb_psel),
        .o_penable  (apb_penable),
        .o_pwrite   (apb_pwrite),
        .o_paddr    (apb_paddr),
        .o_pwdata   (apb_pwdata),
        .i_prdata   (apb_prdata),
        .i_pready   (apb_pready)
    );

    // AHB response mux: bridge for APB region, immediate OK otherwise
    assign core_ahb_hready = apb_hsel ? bridge_hready : 1'b1;
    assign core_ahb_hrdata = apb_hsel ? bridge_hrdata : 32'h00000000;

    // ---- APB Decoder ----
    wire psel_gpio, psel_uart, psel_mtime;
    wire penable, pwrite;
    wire [31:0] paddr, pwdata;
    wire [31:0] prdata_gpio, prdata_uart, prdata_mtime;
    wire pready_gpio, pready_uart, pready_mtime;

    apb_decoder u_decoder (
        .i_psel         (apb_psel),
        .i_penable      (apb_penable),
        .i_pwrite       (apb_pwrite),
        .i_paddr        (apb_paddr),
        .i_pwdata       (apb_pwdata),
        .o_prdata       (apb_prdata),
        .o_pready       (apb_pready),

        .o_psel_gpio    (psel_gpio),
        .o_psel_uart    (psel_uart),
        .o_psel_mtime   (psel_mtime),
        .o_penable      (penable),
        .o_pwrite       (pwrite),
        .o_paddr        (paddr),
        .o_pwdata       (pwdata),

        .i_prdata_gpio  (prdata_gpio),
        .i_pready_gpio  (pready_gpio),
        .i_prdata_uart  (prdata_uart),
        .i_pready_uart  (pready_uart),
        .i_prdata_mtime (prdata_mtime),
        .i_pready_mtime (pready_mtime)
    );

    // ---- GPIO ----
    wire gpio_irq;

    apb_gpio u_gpio (
        .i_pclk     (i_clk),
        .i_preset_n (i_rst_n),
        .i_psel     (psel_gpio),
        .i_penable  (penable),
        .i_pwrite   (pwrite),
        .i_paddr    (paddr),
        .i_pwdata   (pwdata),
        .o_prdata   (prdata_gpio),
        .o_pready   (pready_gpio),

        .i_gpio_in  (i_gpio_in),
        .o_gpio_out (o_gpio_out),
        .o_irq      (gpio_irq)
    );

    // ---- UART ----
    wire uart_irq;

    apb_uart #
    (
        .CLK_FREQ   (CLK_FREQ  ),
        .BAUD_RATE  (BAUD_RATE ),
        .FIFO_DEPTH (FIFO_DEPTH)
    ) u_uart (
        .i_pclk     (i_clk),
        .i_preset_n (i_rst_n),
        .i_psel     (psel_uart),
        .i_penable  (penable),
        .i_pwrite   (pwrite),
        .i_paddr    (paddr),
        .i_pwdata   (pwdata),
        .o_prdata   (prdata_uart),
        .o_pready   (pready_uart),

        .i_ser_rx   (i_ser_rx),
        .o_ser_tx   (o_ser_tx),
        .o_irq      (uart_irq)
    );

    // ---- MTIME ----
    wire [31:0] dbg_mtime_lo, dbg_mtimecmp_lo, dbg_mtimecmp_hi;

    apb_mtime u_mtime (
        .i_pclk     (i_clk),
        .i_preset_n (i_rst_n),
        .i_psel     (psel_mtime),
        .i_penable  (penable),
        .i_pwrite   (pwrite),
        .i_paddr    (paddr),
        .i_pwdata   (pwdata),
        .o_prdata   (prdata_mtime),
        .o_pready   (pready_mtime),

        .o_irq      (timer_irq),

        .o_dbg_mtime_lo    (dbg_mtime_lo),
        .o_dbg_mtimecmp_lo (dbg_mtimecmp_lo),
        .o_dbg_mtimecmp_hi (dbg_mtimecmp_hi)
    );

    // ---- Interrupt merge ----
    assign ext_irq = uart_irq || gpio_irq;

    // ---- Timer debug outputs ----
    assign o_dbg_timer_irq   = timer_irq;
    assign o_dbg_mtime_lo    = dbg_mtime_lo;
    assign o_dbg_mtimecmp_lo = dbg_mtimecmp_lo;
    assign o_dbg_mtimecmp_hi = dbg_mtimecmp_hi;

endmodule
