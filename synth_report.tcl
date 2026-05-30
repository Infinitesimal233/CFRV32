# CFRV32 synthesis + timing — with clock constraint, synth-only
set part "xc7a35tcsg324-2"
set top   "cfrv32_core"

puts "========================================"
puts "  CFRV32 Synthesis & Timing Report"
puts "  Part: $part"
puts "========================================"

# Read all RTL
foreach f [glob -nocomplain source/*.v] {
    read_verilog -sv $f
}

# Read timing constraints
read_xdc synth_timing.xdc

puts "\n\[1/2\] Running synth_design..."
if {[catch {synth_design -top $top -part $part} result]} {
    puts "ERROR: synth_design failed: $result"
    exit 1
}

puts "\n\[2/2\] Reporting..."

# ── Utilization ──
puts "\n========================================"
puts "  Utilization"
puts "========================================"
report_utilization

# ── Timing Summary ──
puts "\n========================================"
puts "  Timing Summary (post-synthesis, 10ns = 100MHz)"
puts "========================================"
report_timing_summary

# ── Top critical paths ──
puts "\n========================================"
puts "  Top 10 Worst-Case Setup Paths"
puts "========================================"
report_timing -max_paths 10 -delay_type max -sort_by slack

puts "\nDone."
