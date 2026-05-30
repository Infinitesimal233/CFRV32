# CFRV32 synthesis — target 200MHz on UltraScale+
set part "xczu15eg-ffvb1156-2-i"
set top   "cfrv32_core"
set target_period 5.000

puts "========================================"
puts "  CFRV32 Synthesis — Target 200MHz"
puts "  Part: $part"
puts "  Period: ${target_period}ns"
puts "========================================"

foreach f [glob -nocomplain source/*.v] {
    read_verilog -sv $f
}

# Read 200MHz timing constraints
read_xdc synth_timing_200mhz.xdc

puts "\n\[1/2\] Running synth_design (retiming + PerformanceOptimized)..."
if {[catch {synth_design -top $top -part $part -retiming -directive PerformanceOptimized} result]} {
    puts "ERROR: synth_design failed: $result"
    exit 1
}

puts "\n\[2/2\] Reporting..."

puts "\n========================================"
puts "  Utilization"
puts "========================================"
report_utilization

puts "\n========================================"
puts "  Timing Summary (target 5ns = 200MHz)"
puts "========================================"
report_timing_summary

puts "\n========================================"
puts "  Top 20 Worst-Case Setup Paths"
puts "========================================"
report_timing -max_paths 20 -delay_type max -sort_by slack

puts "\n========================================"
puts "  Max Frequency Estimate"
puts "========================================"
set wns [get_property SLACK [get_timing_paths -delay_type max -max_paths 1 -nworst 1]]
if {$wns != ""} {
    set period_min [expr {${target_period} - $wns}]
    set fmax [expr {1000.0 / $period_min}]
    puts "  WNS  = ${wns} ns"
    puts "  Tmin = ${period_min} ns"
    puts "  fmax ≈ [format %.1f $fmax] MHz"
} else {
    puts "  (no timing paths found)"
}

puts "\nDone."
