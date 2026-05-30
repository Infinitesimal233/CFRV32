set common_dir [file dirname [info script]]
set base_dir [file normalize "${common_dir}/../.."]
set code_hex "${base_dir}/riscv_tests/min_lh/min_lh_code.txt"
set data_hex "${base_dir}/riscv_tests/min_lh/min_lh_data.txt"

puts "=== CFRV32 Minimal LH Test ==="
set src_dir "${base_dir}/source"
set tb_dir  "${base_dir}/testbench"
cd ${tb_dir}

puts "Compiling..."
file delete -force xsim.dir
if {[catch {exec xvlog --sv {*}[glob ${src_dir}/*.v] tb_cfrv32_core.sv} result]} {
    puts "xvlog: $result"
}

puts "Elaborating..."
if {[catch {exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}" --timescale 1ns/1ps} xelab_out]} {
    puts "xelab: $xelab_out"
}

puts "Simulating..."
catch {exec xsim tb_cfrv32_core --runall} sim_out

set f [open "${tb_dir}/xsim.log" r]
set log [read $f]
close $f

set result "UNKNOWN"
foreach line [split $log "\n"] {
    if {[string match "*TOHOST:*" $line]} { puts $line }
    if {[string match "*TEST PASSED*" $line]} { set result "PASS" }
    if {[string match "*TEST FAILED*" $line]}  { set result "FAIL" }
}
puts "  Result: $result"
quit
