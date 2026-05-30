set code_path "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/common/mtime_bb_diag_code.txt"
set data_path "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official/simple_data.txt"
exec xelab tb_cfrv32_soc -generic_top "CODE_HEX=$code_path" -generic_top "DATA_HEX=$data_path" --timescale 1ns/1ps
set sim_out [exec xsim tb_cfrv32_soc --runall]
set tohost ""
regexp {TOHOST: value = 0x[0-9a-fA-F]+ \((-?\d+)\)} $sim_out -> tohost
puts ""
if {$tohost eq "0"} {
    puts "*** MTIME_BB_DIAG TEST PASSED ***"
} elseif {$tohost ne ""} {
    puts "*** MTIME_BB_DIAG TEST FAILED (tohost=$tohost) ***"
} else {
    puts "*** MTIME_BB_DIAG TEST: NO TOHOST (timeout/deadlock) ***"
}
puts $sim_out
quit
