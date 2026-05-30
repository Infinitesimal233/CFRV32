set script_dir [file dirname [info script]]
set test_dir [file normalize "${script_dir}/../riscv_tests/common"]
set tb_dir   [file normalize "${script_dir}"]
set src_dir  [file normalize "${script_dir}/../source"]

set code_hex "${test_dir}/crt0_v3_code.txt"
set data_hex "${test_dir}/minimal_data.txt"

cd $tb_dir
file delete -force xsim.dir

if {[catch {exec xvlog --sv {*}[glob ${src_dir}/*.v] tb_cfrv32_core.sv} result]} {
    puts "XVLOG ERR: $result"
    quit
}

exec xelab tb_cfrv32_core \
    -generic_top "CODE_HEX=${code_hex}" \
    -generic_top "DATA_HEX=${data_hex}" \
    --timescale 1ns/1ps

set sim_out [exec xsim tb_cfrv32_core --runall]

foreach line [split $sim_out "\n"] {
    if {[regexp {TOHOST|TEST|Final|Total cyc|Instruction|PASS|FAIL|Reason|write detected|PC=0x|insns=|TIMEOUT|DEADLOCK|Reset|stuck} $line]} {
        puts "  $line"
    }
}
quit
