// =============================================================================
// CFRV32 - APB UART Controller
//
// Register map (offset from 0x1000_0100):
//   0x00  TXDATA (WO) / RXDATA (RO)  8-bit FIFO interface
//   0x04  STATUS  (RO)
//           bit0:     TX FIFO full
//           bit1:     RX FIFO empty
//           bits[15:8]:  TX FIFO count
//           bits[23:16]: RX FIFO count
//   0x08  DIV     (RW)  Baud divider = clk_freq / baud_rate
//   0x0C  CTRL    (RW)
//           bit0:     TX interrupt enable
//           bit1:     RX interrupt enable
//
// Interrupts (level-sensitive):
//   TX IRQ = TX FIFO empty && TX IE
//   RX IRQ = RX FIFO not empty && RX IE
// =============================================================================

module apb_uart #(
    parameter CLK_FREQ  = 50_000_000,
    parameter BAUD_RATE = 115200,
    parameter FIFO_DEPTH = 256
) (
    // APB slave
    input           i_pclk,
    input           i_preset_n,
    input           i_psel,
    input           i_penable,
    input           i_pwrite,
    input  [31:0]   i_paddr,
    input  [31:0]   i_pwdata,
    output [31:0]   o_prdata,
    output          o_pready,

    // UART physical
    input           i_ser_rx,
    output          o_ser_tx,
    output          o_irq
);

    // Divider
    localparam DEFAULT_DIV = CLK_FREQ / BAUD_RATE;  // e.g. 434 for 50MHz/115200
    reg [31:0] div_reg;
    reg [31:0] baud_cnt;

    // ---- FIFOs ----
    wire        txfifo_empty, txfifo_full;
    wire [7:0]  txfifo_rdata;
    wire [10:0] txfifo_cnt;
    reg         txfifo_renc;

    MYFIFOD #(.WIDTH(8), .DEPTH(FIFO_DEPTH)) u_txfifo (
        .wclk     (i_pclk),
        .wenc     (i_psel && i_penable && i_pwrite && (i_paddr[5:2] == 2'd0)),
        .wdata    (i_pwdata[7:0]),
        .rclk     (i_pclk),
        .renc     (txfifo_renc),
        .rdata    (txfifo_rdata),
        .empty    (txfifo_empty),
        .full     (txfifo_full),
        .data_cnt (txfifo_cnt)
    );

    wire        rxfifo_empty, rxfifo_full;
    wire [7:0]  rxfifo_rdata;
    wire [10:0] rxfifo_cnt;
    reg         rxfifo_wenc;
    reg  [7:0]  rxfifo_wdata;

    MYFIFOD #(.WIDTH(8), .DEPTH(FIFO_DEPTH)) u_rxfifo (
        .wclk     (i_pclk),
        .wenc     (rxfifo_wenc),
        .wdata    (rxfifo_wdata),
        .rclk     (i_pclk),
        .renc     (i_psel && i_penable && !i_pwrite && (i_paddr[5:2] == 2'd0)),
        .rdata    (rxfifo_rdata),
        .empty    (rxfifo_empty),
        .full     (rxfifo_full),
        .data_cnt (rxfifo_cnt)
    );

    // ---- Control register ----
    reg tx_ie, rx_ie;

    always @(posedge i_pclk or negedge i_preset_n) begin
        if (!i_preset_n) begin
            div_reg <= DEFAULT_DIV;
            tx_ie   <= 1'b0;
            rx_ie   <= 1'b0;
        end else if (i_psel && i_penable && i_pwrite) begin
            case (i_paddr[5:2])
                2'd2: div_reg <= i_pwdata;
                2'd3: {rx_ie, tx_ie} <= i_pwdata[1:0];
                default: ;
            endcase
        end
    end

    // ---- APB read mux ----
    reg [31:0] prdata_r;
    always @(*) begin
        case (i_paddr[5:2])
            2'd0: prdata_r = {24'd0, rxfifo_rdata};
            2'd1: prdata_r = {8'd0, rxfifo_cnt[10:0], 5'd0, txfifo_cnt[10:0], rxfifo_empty, txfifo_full};
            2'd2: prdata_r = div_reg;
            2'd3: prdata_r = {30'd0, rx_ie, tx_ie};
            default: prdata_r = 32'd0;
        endcase
    end
    assign o_prdata = prdata_r;
    assign o_pready = i_psel && i_penable &&
        // back-pressure on TX FIFO: stall CPU when FIFO is full
        !(i_pwrite && (i_paddr[5:2] == 4'd0) && txfifo_full);

    // =========================================================================
    // TX State Machine
    // =========================================================================
    localparam TX_IDLE = 3'd0;
    localparam TX_LOAD = 3'd1;
    localparam TX_START = 3'd2;
    localparam TX_DATA  = 3'd3;
    localparam TX_STOP  = 3'd4;

    reg [2:0] tx_state;
    reg [2:0] tx_bitcnt;
    reg [7:0] tx_shift;
    reg       tx_line;

    always @(posedge i_pclk or negedge i_preset_n) begin
        if (!i_preset_n) begin
            tx_state   <= TX_IDLE;
            tx_bitcnt  <= 3'd0;
            tx_shift   <= 8'd0;
            tx_line    <= 1'b1;  // idle high
            txfifo_renc <= 1'b0;
            baud_cnt   <= 32'd0;
        end else begin
            txfifo_renc <= 1'b0;  // default: no fifo read

            case (tx_state)
                TX_IDLE: begin
                    tx_line <= 1'b1;
                    if (!txfifo_empty) begin
                        txfifo_renc <= 1'b1;  // FIFO read, data available next cycle
                        tx_state    <= TX_LOAD;
                        baud_cnt    <= 32'd0;
                    end
                end

                TX_LOAD: begin
                    tx_line  <= 1'b1;  // still idle during load
                    tx_shift <= txfifo_rdata;  // capture FIFO output
                    tx_state <= TX_START;
                end

                TX_START: begin
                    tx_line <= 1'b0;  // start bit
                    if (baud_cnt == div_reg - 1) begin
                        baud_cnt <= 32'd0;
                        tx_bitcnt <= 3'd0;
                        tx_state  <= TX_DATA;
                    end else begin
                        baud_cnt <= baud_cnt + 32'd1;
                    end
                end

                TX_DATA: begin
                    tx_line <= tx_shift[0];
                    if (baud_cnt == div_reg - 1) begin
                        baud_cnt  <= 32'd0;
                        tx_shift  <= {1'b0, tx_shift[7:1]};
                        if (tx_bitcnt == 3'd7) begin
                            tx_state <= TX_STOP;
                        end else begin
                            tx_bitcnt <= tx_bitcnt + 3'd1;
                        end
                    end else begin
                        baud_cnt <= baud_cnt + 32'd1;
                    end
                end

                TX_STOP: begin
                    tx_line <= 1'b1;
                    if (baud_cnt == div_reg - 1) begin
                        baud_cnt <= 32'd0;
                        tx_state <= TX_IDLE;
                    end else begin
                        baud_cnt <= baud_cnt + 32'd1;
                    end
                end

                default: tx_state <= TX_IDLE;
            endcase
        end
    end

    assign o_ser_tx = tx_line;

    // =========================================================================
    // RX State Machine (mid-bit sampling)
    // =========================================================================
    localparam RX_IDLE = 2'd0;
    localparam RX_START = 2'd1;
    localparam RX_DATA  = 2'd2;
    localparam RX_STOP  = 2'd3;

    reg [1:0] rx_state;
    reg [2:0] rx_bitcnt;
    reg [7:0] rx_shift;
    reg [31:0] rx_cnt;
    reg [2:0] rx_sync;  // 3-stage synchronizer

    always @(posedge i_pclk or negedge i_preset_n) begin
        if (!i_preset_n) begin
            rx_state   <= RX_IDLE;
            rx_bitcnt  <= 3'd0;
            rx_shift   <= 8'd0;
            rx_cnt     <= 32'd0;
            rx_sync    <= 3'b111;
            rxfifo_wenc <= 1'b0;
            rxfifo_wdata <= 8'd0;
        end else begin
            rxfifo_wenc <= 1'b0;  // default: no fifo write
            rx_sync <= {rx_sync[1:0], i_ser_rx};

            case (rx_state)
                RX_IDLE: begin
                    // Detect start bit (line goes low)
                    if (rx_sync[2:1] == 2'b10) begin
                        rx_cnt  <= 32'd0;
                        rx_state <= RX_START;
                    end
                end

                RX_START: begin
                    // Wait half a bit period to sample mid-bit
                    if (rx_cnt == (div_reg >> 1) - 1) begin
                        rx_cnt    <= 32'd0;
                        rx_bitcnt <= 3'd0;
                        rx_state  <= RX_DATA;
                    end else begin
                        rx_cnt <= rx_cnt + 32'd1;
                    end
                end

                RX_DATA: begin
                    if (rx_cnt == div_reg - 1) begin
                        rx_cnt   <= 32'd0;
                        rx_shift <= {rx_sync[2], rx_shift[7:1]};
                        if (rx_bitcnt == 3'd7) begin
                            rx_state <= RX_STOP;
                        end else begin
                            rx_bitcnt <= rx_bitcnt + 3'd1;
                        end
                    end else begin
                        rx_cnt <= rx_cnt + 32'd1;
                    end
                end

                RX_STOP: begin
                    if (rx_cnt == div_reg - 1) begin
                        rx_cnt <= 32'd0;
                        if (rx_sync[2] && !rxfifo_full) begin
                            rxfifo_wenc  <= 1'b1;
                            rxfifo_wdata <= rx_shift;
                        end
                        rx_state <= RX_IDLE;
                    end else begin
                        rx_cnt <= rx_cnt + 32'd1;
                    end
                end
            endcase
        end
    end

    // ---- Interrupts (level-sensitive) ----
    wire tx_irq_cond = txfifo_empty && tx_ie;
    wire rx_irq_cond = !rxfifo_empty && rx_ie;
    assign o_irq = tx_irq_cond || rx_irq_cond;

endmodule
