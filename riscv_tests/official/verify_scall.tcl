set script_dir [file dirname [info script]]
set base_dir   [file normalize "${script_dir}/../.."]
set tb_dir     "${base_dir}/testbench"
set src_dir    "${base_dir}/source"
cd $tb_dir
file delete -force xsim.dir
exec xvlog --sv {*}[glob ${src_dir}/*.v] tb_cfrv32_core.sv
exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${script_dir}/scall_code.txt" -generic_top "DATA_HEX=${script_dir}/scall_data.txt" --timescale 1ns/1ps
set sim_out [exec xsim tb_cfrv32_core --runall]
foreach line [split $sim_out "\n"] {
    if {[regexp {TOHOST|TEST|Final|PASS|FAIL|Reason|Total cyc|Instruction} $line]} {
        puts $line
    }
}
quit
