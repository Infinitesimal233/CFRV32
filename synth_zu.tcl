# CFRV32 synthesis — Zynq UltraScale+
set part "xczu15eg-ffvb1156-2-i"
set top   "cfrv32_core"

puts "========================================"
puts "  CFRV32 Synthesis — UltraScale+"
puts "  Part: $part"
puts "========================================"

foreach f [glob -nocomplain source/*.v] {
    read_verilog -sv $f
}

read_xdc synth_timing.xdc

puts "\nRunning synth_design..."
synth_design -top $top -part $part

puts "\n========================================"
puts "  Utilization"
puts "========================================"
report_utilization

puts "\n========================================"
puts "  Timing Summary (post-synth, 10ns = 100MHz)"
puts "========================================"
report_timing_summary

puts "\n========================================"
puts "  Top 5 Worst-Case Setup Paths"
puts "========================================"
report_timing -max_paths 5 -delay_type max -sort_by slack

puts "\nDone."
