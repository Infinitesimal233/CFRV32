// =============================================================================
// CFRV32 - RISC-V Machine Timer (mtime / mtimecmp)
//
// 64-bit free-running counter + 64-bit compare register.
// Compatible with FreeRTOS standard RISC-V port.
//
// Register map (offset from 0x1000_0200):
//   0x00  MTIME_LO      RO  mtime[31:0]
//   0x04  MTIME_HI      RO  mtime[63:32]
//   0x08  MTIMECMP_LO   RW  mtimecmp[31:0]
//   0x0C  MTIMECMP_HI   RW  mtimecmp[63:32]
//
// RV32 atomic read: software reads MTIME_HI → MTIME_LO → MTIME_HI,
// retries if HI changed. No hardware latching needed.
//
// o_irq = (mtime >= mtimecmp) && (mtimecmp != 0), level-sensitive.
// Writing mtimecmp to a value > mtime automatically clears the interrupt.
// =============================================================================

module apb_mtime (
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

    // Timer interrupt
    output          o_irq,

    // Debug outputs
    output [31:0]   o_dbg_mtime_lo,
    output [31:0]   o_dbg_mtimecmp_lo,
    output [31:0]   o_dbg_mtimecmp_hi
);

    // 32-bit counter and compare registers (split to avoid 64-bit sim issues)
    reg [31:0] mtime_lo, mtime_hi;
    reg [31:0] mtimecmp_lo, mtimecmp_hi;

    wire apb_write = i_psel && i_penable && i_pwrite;
    wire [3:0] reg_sel = i_paddr[5:2];

    // mtime: free-running 64-bit counter, increments every cycle
    always @(posedge i_pclk or negedge i_preset_n) begin
        if (!i_preset_n) begin
            mtime_lo <= 32'd0;
            mtime_hi <= 32'd0;
        end else if (mtime_lo == 32'hFFFFFFFF) begin
            mtime_lo <= 32'd0;
            mtime_hi <= mtime_hi + 32'd1;
        end else begin
            mtime_lo <= mtime_lo + 32'd1;
        end
    end

    // mtimecmp: directly writable in 32-bit halves (standard RV32 sequence:
    //   1) write -1 to mtimecmp_lo  → prevent premature match
    //   2) write desired value to mtimecmp_hi
    //   3) write desired value to mtimecmp_lo)
    always @(posedge i_pclk or negedge i_preset_n) begin
        if (!i_preset_n) begin
            mtimecmp_lo     <= 32'hFFFF_FFFF;  // max → no irq at reset
            mtimecmp_hi     <= 32'hFFFF_FFFF;
        end else if (apb_write) begin
            case (reg_sel)
                4'h2: mtimecmp_lo <= i_pwdata;
                4'h3: mtimecmp_hi <= i_pwdata;
                default: ;
            endcase
        end
    end

    // APB read mux
    reg [31:0] prdata_r;
    always @(*) begin
        case (reg_sel)
            4'h0: prdata_r = mtime_lo;
            4'h1: prdata_r = mtime_hi;
            4'h2: prdata_r = mtimecmp_lo;
            4'h3: prdata_r = mtimecmp_hi;
            default: prdata_r = 32'd0;
        endcase
    end

    assign o_prdata = prdata_r;
    assign o_pready = i_psel && i_penable;

    // Level-sensitive interrupt: mtime >= mtimecmp, gated by non-zero compare
    wire mtime_gte = (mtime_hi > mtimecmp_hi) ||
                      (mtime_hi == mtimecmp_hi && mtime_lo >= mtimecmp_lo);
    wire mtimecmp_nz = (mtimecmp_hi != 32'd0) || (mtimecmp_lo != 32'd0);
    assign o_irq = mtime_gte && mtimecmp_nz;

    // Debug outputs
    assign o_dbg_mtime_lo    = mtime_lo;
    assign o_dbg_mtimecmp_lo = mtimecmp_lo;
    assign o_dbg_mtimecmp_hi = mtimecmp_hi;

    // Debug: track write operations
    always @(posedge i_pclk) begin
        if (!i_preset_n)
            $display("[mtime] RESET: mtimecmp_hi=%08h mtimecmp_lo=%08h", mtimecmp_hi, mtimecmp_lo);
        else if (apb_write && (reg_sel == 4'h2 || reg_sel == 4'h3))
            $display("[mtime] WRITE reg=%d pwdata=%08h → mtimecmp_hi=%08h mtimecmp_lo=%08h",
                     reg_sel, i_pwdata, mtimecmp_hi, mtimecmp_lo);
    end

    // Track mtimecmp_hi value changes (detect X)
    reg [31:0] prev_mtimecmp_hi;
    always @(posedge i_pclk) begin
        if ($isunknown(mtimecmp_hi) && !$isunknown(prev_mtimecmp_hi))
            $display("[mtime] *** mtimecmp_hi became X! prev=%08h", prev_mtimecmp_hi);
        prev_mtimecmp_hi <= mtimecmp_hi;
    end

    // Track irq changes
    reg prev_irq;
    always @(posedge i_pclk) begin
        if (o_irq != prev_irq)
            $display("[mtime] IRQ changed: %b → %b (mtime=%08h_%08h mtimecmp=%08h_%08h gte=%b nz=%b)",
                     prev_irq, o_irq, mtime_hi, mtime_lo,
                     mtimecmp_hi, mtimecmp_lo, mtime_gte, mtimecmp_nz);
        prev_irq <= o_irq;
    end

endmodule
