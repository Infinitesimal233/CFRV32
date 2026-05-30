# CFRV32 SoC synthesis — target 200MHz on UltraScale+ (optimized, fair comparison with core-only)
set part "xczu15eg-ffvb1156-2-i"
set top   "cfrv32_soc"
set target_period 5.000

puts "========================================"
puts "  CFRV32 SoC Synthesis — UltraScale+ OPT"
puts "  Top: $top"
puts "  Part: $part"
puts "  Target: 200MHz (${target_period}ns)"
puts "  Options: -retiming -directive PerformanceOptimized"
puts "========================================"

# Read all source files (core + SoC peripherals)
foreach f [glob -nocomplain source/*.v] {
    if {[string match "*apb_mtime.v" $f]} { continue }
    if {[string match "*apb_mtime_synth.v" $f]} { continue }
    read_verilog -sv $f
    puts "  READ: $f"
}
read_verilog -sv "source/apb_mtime_synth.v"
puts "  READ: source/apb_mtime_synth.v (synthesis stub)"
read_verilog -sv "source/MYFIFOD.v"
read_verilog -sv "source/ramXE_DUAL.v"
puts "  READ: source/MYFIFOD.v"
puts "  READ: source/ramXE_DUAL.v"

# Match core synthesis: 0ns I/O delay
puts "\nCreating constraints (200MHz, 0ns I/O)..."
set fh [open "synth_soc_200mhz.xdc" w]
puts $fh "create_clock -period ${target_period} -name clk \[get_ports i_clk\]"
puts $fh "set_input_delay -clock clk 0.0 \[all_inputs\]"
puts $fh "set_output_delay -clock clk 0.0 \[all_outputs\]"
puts $fh "# Debug outputs — non-functional monitoring taps; exclude from timing"
puts $fh "set_false_path -to \[get_ports {o_dbg_pc\[\*\] o_dbg_instr\[\*\] o_dbg_timer_irq o_dbg_mtime_lo\[\*\] o_dbg_mtimecmp_lo\[\*\] o_dbg_mtimecmp_hi\[\*\]}\]"
close $fh
read_xdc synth_soc_200mhz.xdc

puts "\nRunning synth_design (retiming + PerformanceOptimized)..."
if {[catch {synth_design -top $top -part $part -retiming -directive PerformanceOptimized} result]} {
    puts "ERROR: synth_design failed: $result"
    exit 1
}

puts "\n========================================"
puts "  Utilization"
puts "========================================"
report_utilization

puts "\n========================================"
puts "  Timing Summary (target 5ns = 200MHz)"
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
    set period_min [expr {${target_period} - $wns}]
    set fmax [expr {1000.0 / $period_min}]
    puts "  Target period  = ${target_period} ns"
    puts "  WNS            = ${wns} ns"
    puts "  Min period     = ${period_min} ns"
    puts "  fmax           = [format %.1f $fmax] MHz"

    if {$wns < 0} {
        puts "\n  *** TIMING NOT MET at 200 MHz ***"
        puts "  fmax = [format %.1f $fmax] MHz"
    } else {
        puts "\n  *** TIMING MET at 200 MHz ***"
        puts "  Positive slack: ${wns} ns margin"
    }
}

puts "\nDone."
