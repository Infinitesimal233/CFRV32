# CFRV32 synthesis — Zynq UltraScale+ (optimized: retiming + DSP48)
set part "xczu15eg-ffvb1156-2-i"
set top   "cfrv32_core"

puts "========================================"
puts "  CFRV32 Synthesis — UltraScale+ OPTIMIZED"
puts "  Part: $part"
puts "  Options: -retiming -directive PerformanceOptimized"
puts "========================================"

foreach f [glob -nocomplain source/*.v] {
    read_verilog -sv $f
}

read_xdc synth_timing.xdc

puts "\nRunning synth_design (optimized)..."
synth_design -top $top -part $part -retiming -directive PerformanceOptimized

puts "\n========================================"
puts "  Utilization"
puts "========================================"
report_utilization

puts "\n========================================"
puts "  Timing Summary (post-synth, 10ns = 100MHz)"
puts "========================================"
report_timing_summary

puts "\n========================================"
puts "  Top 10 Worst-Case Setup Paths"
puts "========================================"
report_timing -max_paths 10 -delay_type max -sort_by slack

puts "\n========================================"
puts "  Max Frequency Estimate"
puts "========================================"
# WNS < 0 means negative slack at 100MHz
# fmax ≈ 1 / (10ns - WNS)
set wns [get_property SLACK [get_timing_paths -delay_type max -max_paths 1 -nworst 1]]
if {$wns != ""} {
    set period [expr {10.0 - $wns}]
    set fmax [expr {1000.0 / $period}]
    puts "  WNS  = ${wns} ns"
    puts "  Period min = ${period} ns"
    puts "  fmax ≈ [format %.1f $fmax] MHz"
} else {
    puts "  (no timing paths found)"
}

puts "\nDone."
