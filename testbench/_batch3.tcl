set tb_dir "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/testbench"
cd $tb_dir
if {[catch {exec xelab tb_cfrv32_core -generic_top "CODE_HEX=_diag_ld_code.txt" -generic_top "DATA_HEX=_diag_ld_data.txt" --timescale 1ns/1ps} err]} {
    puts "XELAB ERR: $err"
    quit
}
set sim_out [exec xsim tb_cfrv32_core --runall]
foreach line [split $sim_out "\n"] {
    if {[regexp {TOHOST|TEST|Final|Total|PASS|FAIL|write|TIMEOUT|DEADLOCK} $line]} {
        puts "  $line"
    }
}
quit
