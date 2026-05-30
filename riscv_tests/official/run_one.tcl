# Quick single-test runner — use: vivado -mode tcl -source run_one.tcl -tclargs add
set script_dir [file dirname [info script]]
set tb_dir     [file normalize "${script_dir}/../../testbench"]

set test_name "simple"
if {$argc > 0} { set test_name [lindex $argv 0] }

set code_hex "${script_dir}/${test_name}_code.txt"
set data_hex "${script_dir}/${test_name}_data.txt"

puts "=== CFRV32 riscv-test: ${test_name} ==="
puts "CODE: ${code_hex}"
puts "DATA: ${data_hex}"

cd $tb_dir

puts "Elaborating..."
if {[catch {exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}" --timescale 1ns/1ps} xelab_out]} {
    puts "xelab: $xelab_out"
}

puts "Simulating..."
if {[catch {exec xsim tb_cfrv32_core --runall} sim_out]} {
    puts "xsim exited with error"
}

# Print TOHOST result from log
set f [open "${tb_dir}/xsim.log" r]
set log [read $f]
close $f
foreach line [split $log "\n"] {
    if {[string match "*TOHOST:*" $line]} {
        puts $line
    }
}
if {[string match "*TEST PASSED*" $log]} {
    puts "  *** TEST PASSED ***"
} elseif {[string match "*TEST FAILED*" $log]} {
    puts "  *** TEST FAILED ***"
}
quit
