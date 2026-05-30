# CFRV32 SoC synthesis — Full SoC (core + all peripherals)
set part "xczu15eg-ffvb1156-2-i"
set top   "cfrv32_soc"

puts "========================================"
puts "  CFRV32 SoC Synthesis — UltraScale+"
puts "  Top: $top"
puts "  Part: $part"
puts "========================================"

# Read all source files (core + SoC peripherals)
# apb_mtime.v replaced with apb_mtime_synth.v (synthesizable version)
foreach f [glob -nocomplain source/*.v] {
    if {[string match "*apb_mtime.v" $f]} { continue }
    if {[string match "*apb_mtime_synth.v" $f]} { continue }
    read_verilog -sv $f
    puts "  READ: $f"
}
read_verilog -sv "source/apb_mtime_synth.v"
puts "  READ: source/apb_mtime_synth.v (synthesis stub)"
# Also read MYFIFOD.v and ramXE_DUAL (used by apb_uart)
read_verilog -sv "source/MYFIFOD.v"
read_verilog -sv "source/ramXE_DUAL.v"
puts "  READ: source/MYFIFOD.v"
puts "  READ: source/ramXE_DUAL.v"

read_xdc synth_soc.xdc

puts "\nRunning synth_design..."
synth_design -top $top -part $part

puts "\n========================================"
puts "  Utilization"
puts "========================================"
report_utilization

puts "\n========================================"
puts "  Timing Summary"
puts "========================================"
report_timing_summary

puts "\n========================================"
puts "  Top 10 Worst Setup Paths"
puts "========================================"
report_timing -max_paths 10 -delay_type max -sort_by slack

puts "\n========================================"
puts "  Max Frequency (fmax) Estimate"
puts "========================================"
set wns [get_property SLACK [get_timing_paths -delay_type max -max_paths 1 -nworst 1]]
if {$wns != ""} {
    set period [get_property PERIOD [get_clocks clk]]
    set period_min [expr {$period - $wns}]
    set fmax [expr {1000.0 / $period_min}]
    puts "  Target period  = ${period} ns"
    puts "  WNS            = ${wns} ns"
    puts "  Min period     = ${period_min} ns"
    puts "  fmax           = [format %.1f $fmax] MHz"

    # Also report negative slack if any
    if {$wns < 0} {
        puts "\n  *** TIMING NOT MET at [expr {1000.0/$period}] MHz ***"
        puts "  fmax = [format %.1f $fmax] MHz"
    } else {
        puts "\n  *** TIMING MET at [expr {1000.0/$period}] MHz ***"
        puts "  Positive slack: ${wns} ns margin"
    }
}

puts "\nDone."
