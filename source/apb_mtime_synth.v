// =============================================================================
// apb_mtime synthesis stub — same logic as apb_mtime.v minus $isunknown debug
// =============================================================================

module apb_mtime (
    input           i_pclk,
    input           i_preset_n,
    input           i_psel,
    input           i_penable,
    input           i_pwrite,
    input  [31:0]   i_paddr,
    input  [31:0]   i_pwdata,
    output [31:0]   o_prdata,
    output          o_pready,

    output          o_irq,
    output [31:0]   o_dbg_mtime_lo,
    output [31:0]   o_dbg_mtimecmp_lo,
    output [31:0]   o_dbg_mtimecmp_hi
);

    reg [31:0] mtime_lo, mtime_hi;
    reg [31:0] mtimecmp_lo, mtimecmp_hi;

    assign o_pready = 1'b1;

    // mtime free-running counter
    always @(posedge i_pclk or negedge i_preset_n) begin
        if (!i_preset_n) begin
            mtime_lo <= 32'd0;
            mtime_hi <= 32'd0;
        end else begin
            {mtime_hi, mtime_lo} <= {mtime_hi, mtime_lo} + 64'd1;
        end
    end

    // mtimecmp write
    always @(posedge i_pclk or negedge i_preset_n) begin
        if (!i_preset_n) begin
            mtimecmp_lo <= 32'hFFFFFFFF;
            mtimecmp_hi <= 32'hFFFFFFFF;
        end else if (i_psel && i_penable && i_pwrite) begin
            case (i_paddr[3:2])
                2'd2: mtimecmp_lo <= i_pwdata;
                2'd3: mtimecmp_hi <= i_pwdata;
                default: ;
            endcase
        end
    end

    // APB read mux
    reg [31:0] prdata;
    always @(*) begin
        case (i_paddr[3:2])
            2'd0: prdata = mtime_lo;
            2'd1: prdata = mtime_hi;
            2'd2: prdata = mtimecmp_lo;
            2'd3: prdata = mtimecmp_hi;
            default: prdata = 32'd0;
        endcase
    end
    assign o_prdata = prdata;

    // Timer interrupt (level-sensitive)
    wire [63:0] mtime     = {mtime_hi,     mtime_lo};
    wire [63:0] mtimecmp  = {mtimecmp_hi,  mtimecmp_lo};
    assign o_irq = (mtime >= mtimecmp) && (mtimecmp != 64'd0);

    // Debug
    assign o_dbg_mtime_lo    = mtime_lo;
    assign o_dbg_mtimecmp_lo = mtimecmp_lo;
    assign o_dbg_mtimecmp_hi = mtimecmp_hi;

endmodule
