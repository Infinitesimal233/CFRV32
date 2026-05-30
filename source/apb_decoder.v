// =============================================================================
// CFRV32 - APB Address Decoder
//
// PADDR[11:8] decodes to per-slave PSEL:
//   0x0: GPIO   (0x1000_0000)
//   0x1: UART   (0x1000_0100)
//   0x2: MTIME  (0x1000_0200)
//   0x3-0xF: reserved
//
// Broadcasts PENABLE/PWRITE/PADDR/PWDATA to all slaves.
// Muxes PRDATA/PREADY from selected slave back to bridge.
// =============================================================================

module apb_decoder (
    // Bridge side
    input           i_psel,
    input           i_penable,
    input           i_pwrite,
    input  [31:0]   i_paddr,
    input  [31:0]   i_pwdata,
    output [31:0]   o_prdata,
    output          o_pready,

    // Slave side — broadcast controls
    output          o_psel_gpio,
    output          o_psel_uart,
    output          o_psel_mtime,
    output          o_penable,
    output          o_pwrite,
    output [31:0]   o_paddr,
    output [31:0]   o_pwdata,

    // Readback from each slave
    input  [31:0]   i_prdata_gpio,
    input           i_pready_gpio,
    input  [31:0]   i_prdata_uart,
    input           i_pready_uart,
    input  [31:0]   i_prdata_mtime,
    input           i_pready_mtime
);

    // Address decode
    wire [3:0] slave_sel = i_paddr[11:8];

    wire sel_gpio  = i_psel && (slave_sel == 4'h0);
    wire sel_uart  = i_psel && (slave_sel == 4'h1);
    wire sel_mtime = i_psel && (slave_sel == 4'h2);

    assign o_psel_gpio  = sel_gpio;
    assign o_psel_uart  = sel_uart;
    assign o_psel_mtime = sel_mtime;

    // Broadcast
    assign o_penable = i_penable;
    assign o_pwrite  = i_pwrite;
    assign o_paddr   = i_paddr;
    assign o_pwdata  = i_pwdata;

    // Readback mux
    assign o_prdata = sel_gpio  ? i_prdata_gpio  :
                      sel_uart  ? i_prdata_uart  :
                      sel_mtime ? i_prdata_mtime :
                      32'hDEAD_BEEF;

    assign o_pready = sel_gpio  ? i_pready_gpio  :
                      sel_uart  ? i_pready_uart  :
                      sel_mtime ? i_pready_mtime :
                      1'b1;

endmodule
