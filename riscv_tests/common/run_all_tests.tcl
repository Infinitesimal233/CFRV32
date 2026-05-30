set common_dir [file dirname [info script]]
set base_dir [file normalize "${common_dir}/../.."]
set tb_dir "${base_dir}/testbench"

set results {}
set passed 0
set failed 0

for {set i 1} {$i <= 10} {incr i} {
    set code_hex "${base_dir}/riscv_tests/test${i}/t${i}_code.txt"
    set data_hex "${base_dir}/riscv_tests/test${i}/t${i}_data.txt"

    puts ""
    puts "=== CFRV32 test${i} ==="
    puts "CODE: ${code_hex}"
    puts "DATA: ${data_hex}"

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
    set tohost_line ""
    foreach line [split $log "\n"] {
        if {[string match "*TEST PASSED*" $line]} { set result "PASS" }
        if {[string match "*TEST FAILED*" $line]}  { set result "FAIL" }
        if {[string match "*TOHOST:*" $line]}       { set tohost_line $line }
    }

    if {$result eq "PASS"} {
        incr passed
        puts "  Result: PASS  $tohost_line"
    } else {
        incr failed
        puts "  Result: FAIL  $tohost_line"
    }
    lappend results "test${i}: $result"
}

puts ""
puts "=============================="
puts "  Summary: ${passed}/10 passed"
foreach r $results { puts "  $r" }
puts "=============================="
quit
