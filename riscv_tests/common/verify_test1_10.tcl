set common_dir [file dirname [info script]]
set base_dir [file normalize "${common_dir}/../.."]
set tb_dir   "${base_dir}/testbench"
set src_dir  "${base_dir}/source"
set tests_dir "${base_dir}/riscv_tests"

cd ${tb_dir}
file delete -force xsim.dir
puts "Compiling..."
if {[catch {exec xvlog --sv {*}[glob ${src_dir}/*.v] tb_cfrv32_core.sv} result]} {
    puts "xvlog: $result"
    quit
}

puts "=========================================="
puts "  test1-test10 — Detailed Verification"
puts "=========================================="
puts ""

set all_pass 1

for {set i 1} {$i <= 10} {incr i} {
    set code_hex "${tests_dir}/test${i}/t${i}_code.txt"
    set data_hex "${tests_dir}/test${i}/t${i}_data.txt"

    puts "------------------------------------------"
    puts "  test${i}"
    puts "------------------------------------------"

    if {[catch {exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}" --timescale 1ns/1ps} result]} {
        puts "  XELAB ERR"
        set all_pass 0
        continue
    }

    catch {exec xsim tb_cfrv32_core --runall} sim_out

    set f [open "${tb_dir}/xsim.log" r]
    set log [read $f]
    close $f

    # Extract key lines
    foreach line [split $log "\n"] {
        if {[regexp {TOHOST|Final PC|Total cycles|Instructions|Stall|TEST PASSED|TEST FAILED|Reason} $line]} {
            puts "    $line"
        }
    }

    if {![string match "*TEST PASSED*" $log]} {
        set all_pass 0
    }
    puts ""
}

puts "=========================================="
if {$all_pass} {
    puts "  ALL 10/10 VERIFIED — tohost=0 on every test"
} else {
    puts "  SOME TESTS FAILED"
}
puts "=========================================="
quit
