set common_dir [file dirname [info script]]
set base_dir [file normalize "${common_dir}/../.."]
set test_dir $common_dir
set tb_dir   "${base_dir}/testbench"
set src_dir  "${base_dir}/source"

set data_hex "${test_dir}/minimal_data.txt"

cd $tb_dir

file delete -force xsim.dir
if {[catch {exec xvlog --sv {*}[glob ${src_dir}/*.v] tb_cfrv32_core.sv} result]} {
    puts "XVLOG ERR: $result"
    quit
}

foreach test {bisect_a bisect_b bisect_c} {
    set code_hex "${test_dir}/${test}_code.txt"
    puts "=== $test ==="

    exec xelab tb_cfrv32_core \
        -generic_top "CODE_HEX=${code_hex}" \
        -generic_top "DATA_HEX=${data_hex}" \
        --timescale 1ns/1ps

    set sim_out [exec xsim tb_cfrv32_core --runall]

    foreach line [split $sim_out "\n"] {
        if {[regexp {TOHOST|TEST|Final|Total cyc|Instruction|PASS|FAIL|Reason|write detected} $line]} {
            puts "  $line"
        }
    }
    puts ""
}

quit
