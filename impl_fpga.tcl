# CFRV32 FPGA Full Implementation Flow for AXU15EG
# Target: 200MHz on xczu15eg-ffvb1156-2-i
set part "xczu15eg-ffvb1156-2-i"
set top  "cfrv32_fpga_top"
set target_period 5.000

puts "============================================"
puts "  CFRV32 FPGA Implementation — AXU15EG"
puts "  Top:    $top"
puts "  Part:   $part"
puts "  Target: 200MHz ($target_period ns)"
puts "============================================"

# --- Read all RTL sources ---
set src_dir "./source"
foreach f [glob -nocomplain ${src_dir}/*.v] {
    if {[string match "*apb_mtime.v" $f]} { continue }
    read_verilog -sv $f
    puts "  READ: $f"
}
# Use synthesis stub for mtime (no $display/$isunknown)
read_verilog -sv "${src_dir}/apb_mtime_synth.v"
puts "  READ: ${src_dir}/apb_mtime_synth.v (synthesis stub)"

read_verilog -sv "${src_dir}/MYFIFOD.v"
read_verilog -sv "${src_dir}/ramXE_DUAL.v"
puts "  READ: ${src_dir}/MYFIFOD.v"
puts "  READ: ${src_dir}/ramXE_DUAL.v"

# --- Copy hex files for BRAM init ---
file copy -force "./my_soft/code.hex"  "./iram.hex"
file copy -force "./my_soft/data.hex"  "./dram.hex"
puts "  HEX: copied code.hex → iram.hex, data.hex → dram.hex"

# --- Read board constraints ---
read_xdc "./xdc/axu15eg_board.xdc"
puts "  XDC: axu15eg_board.xdc"

# --- Synthesis ---
puts "\nRunning synth_design (retiming + PerformanceOptimized)..."
if {[catch {synth_design -top $top -part $part -retiming -directive PerformanceOptimized} result]} {
    puts "ERROR: synth_design failed: $result"
    exit 1
}

puts "\n========================================"
puts "  Post-Synthesis Utilization"
puts "========================================"
report_utilization

# --- Implementation ---
puts "\nRunning opt_design..."
opt_design

puts "\nRunning place_design..."
place_design

puts "\nRunning phys_opt_design..."
phys_opt_design

puts "\nRunning route_design..."
route_design

# --- Timing report ---
puts "\n========================================"
puts "  Post-Implementation Timing Summary"
puts "========================================"
report_timing_summary

puts "\n========================================"
puts "  Top 10 Worst Setup Paths"
puts "========================================"
report_timing -max_paths 10 -delay_type max -sort_by slack

# --- fmax ---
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
