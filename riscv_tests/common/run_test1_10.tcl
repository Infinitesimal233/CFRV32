set common_dir [file dirname [info script]]
set base_dir [file normalize "${common_dir}/../.."]
set tb_dir   "${base_dir}/testbench"
set src_dir  "${base_dir}/source"

# Compile once
cd ${tb_dir}
file delete -force xsim.dir
puts "Compiling..."
if {[catch {exec xvlog --sv {*}[glob ${src_dir}/*.v] tb_cfrv32_core.sv} result]} {
    puts "xvlog: $result"
    quit
}

set PASS 0
set FAIL 0

for {set i 1} {$i <= 10} {incr i} {
    set code_hex "${base_dir}/riscv_tests/test${i}/t${i}_code.txt"
    set data_hex "${base_dir}/riscv_tests/test${i}/t${i}_data.txt"

    puts -nonewline [format "  test%-2d ... " $i]
    flush stdout

    if {[catch {exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}" --timescale 1ns/1ps} result]} {
        puts "XELAB ERR"
        incr FAIL
        continue
    }

    catch {exec xsim tb_cfrv32_core --runall} sim_out
    set f [open "${tb_dir}/xsim.log" r]
    set log [read $f]
    close $f

    if {[string match "*TEST PASSED*" $log]} {
        puts "PASS"
        incr PASS
    } elseif {[string match "*TEST FAILED*" $log]} {
        regexp {TOHOST: value = 0x[0-9a-fA-F]+ \((-?\d+)\)} $log -> code
        puts "FAIL (code=$code)"
        incr FAIL
    } else {
        puts "UNKNOWN"
        incr FAIL
    }
}

puts ""
puts "  ${PASS}/10 passed, ${FAIL} failed"
quit
