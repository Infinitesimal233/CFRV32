// =============================================================================
// CFRV32 - APB GPIO Controller
//
// 32-bit GPIO with per-bit direction, input sync, edge-detect interrupt.
// Register map (offset from 0x1000_0000):
//   0x00  GPIO_OUT   RW   Output value
//   0x04  GPIO_DIR   RW   Direction (1=out, 0=in), reset 0x0000_003F
//   0x08  GPIO_IN    RO   Sampled input pins
//   0x0C  GPIO_IE    RW   Interrupt enable (per bit)
//   0x10  GPIO_IP    RW1C Interrupt pending (write 1 to clear)
//
// Interrupt: posedge on any GPIO_IN[n] with GPIO_IE[n]==1 sets GPIO_IP[n].
// o_irq = |(GPIO_IE & GPIO_IP).
// =============================================================================

module apb_gpio (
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

    // GPIO physical
    input  [31:0]   i_gpio_in,
    output [31:0]   o_gpio_out,
    output          o_irq
);

    // Registers
    reg [31:0] gpio_out, gpio_dir, gpio_ie, gpio_ip;

    // Input synchronizer (2-stage, avoids metastability)
    reg [31:0] gpio_in_s1, gpio_in_s2;
    wire [31:0] gpio_in_synced = gpio_in_s2;

    always @(posedge i_pclk or negedge i_preset_n) begin
        if (!i_preset_n) begin
            gpio_in_s1 <= 32'd0;
            gpio_in_s2 <= 32'd0;
        end else begin
            gpio_in_s1 <= i_gpio_in;
            gpio_in_s2 <= gpio_in_s1;
        end
    end

    // Edge detect (0→1), one cycle delayed for sync
    reg [31:0] gpio_in_prev;
    wire [31:0] gpio_rise;
    always @(posedge i_pclk or negedge i_preset_n) begin
        if (!i_preset_n)
            gpio_in_prev <= 32'd0;
        else
            gpio_in_prev <= gpio_in_synced;
    end
    assign gpio_rise = gpio_in_synced & ~gpio_in_prev;

    // Interrupt pending: set on rising edge with IE enabled
    wire [31:0] ip_set = gpio_rise & gpio_ie;

    // APB write / register updates
    wire apb_write = i_psel && i_penable && i_pwrite;
    wire [3:0] reg_sel = i_paddr[5:2];  // word offset within 256B window

    always @(posedge i_pclk or negedge i_preset_n) begin
        if (!i_preset_n) begin
            gpio_out  <= 32'd0;
            gpio_dir  <= 32'h0000_003F;  // lower 6 bits = output (LEDs)
            gpio_ie   <= 32'd0;
            gpio_ip   <= 32'd0;
        end else begin
            // Interrupt pending set / clear
            gpio_ip <= (gpio_ip | ip_set) & ~(apb_write && (reg_sel == 4'h4) ? i_pwdata : 32'd0);

            if (apb_write) begin
                case (reg_sel)
                    4'h0: gpio_out <= i_pwdata;
                    4'h1: gpio_dir <= i_pwdata;
                    4'h3: gpio_ie  <= i_pwdata;
                    // GPIO_IN (4'h2) is read-only; GPIO_IP (4'h4) handled above as RW1C
                    default: ;
                endcase
            end
        end
    end

    // APB read mux
    reg [31:0] prdata_r;
    always @(*) begin
        case (reg_sel)
            4'h0: prdata_r = gpio_out;
            4'h1: prdata_r = gpio_dir;
            4'h2: prdata_r = gpio_in_synced;
            4'h3: prdata_r = gpio_ie;
            4'h4: prdata_r = gpio_ip;
            default: prdata_r = 32'd0;
        endcase
    end

    assign o_prdata = prdata_r;
    assign o_pready = i_psel && i_penable;  // single-cycle response

    // GPIO output register — breaks OBUF timing path (1 cycle latency, invisible to SW)
    reg [31:0] gpio_out_reg;
    always @(posedge i_pclk or negedge i_preset_n) begin
        if (!i_preset_n)
            gpio_out_reg <= 32'd0;
        else
            gpio_out_reg <= gpio_out & gpio_dir;
    end
    assign o_gpio_out = gpio_out_reg;

    // Interrupt output
    assign o_irq = |(gpio_ie & gpio_ip);

endmodule
