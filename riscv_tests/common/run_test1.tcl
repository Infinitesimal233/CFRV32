set common_dir [file dirname [info script]]
set base_dir [file normalize "${common_dir}/../.."]
set code_hex "${base_dir}/riscv_tests/test1/t1_code.txt"
set data_hex "${base_dir}/riscv_tests/test1/t1_data.txt"

puts "=== CFRV32 test1 ==="
puts "CODE: ${code_hex}"
puts "DATA: ${data_hex}"

set tb_dir "${base_dir}/testbench"
cd ${tb_dir}

puts "Elaborating..."
if {[catch {exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}" --timescale 1ns/1ps} xelab_out]} {
    puts "xelab: $xelab_out"
}

puts "Simulating..."
if {[catch {exec xsim tb_cfrv32_core --runall} sim_out]} {
    puts "xsim exited with error"
}

set f [open "${tb_dir}/xsim.log" r]
set log [read $f]
close $f

set result "UNKNOWN"
foreach line [split $log "\n"] {
    if {[string match "*TEST PASSED*" $line]} { set result "PASS" }
    if {[string match "*TEST FAILED*" $line]}  { set result "FAIL" }
    if {[string match "*TOHOST:*" $line]} {
        puts $line
    }
}
puts "  Result: $result"
quit
