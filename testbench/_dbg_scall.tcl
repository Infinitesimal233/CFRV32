set tb_dir "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/testbench"
cd $tb_dir

exec xelab tb_cfrv32_core -generic_top "CODE_HEX=d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official/scall_code.txt" -generic_top "DATA_HEX=d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official/scall_data.txt" --timescale 1ns/1ps

set sim_out [exec xsim tb_cfrv32_core --runall]
foreach line [split $sim_out "\n"] {
    if {[regexp {PC=|TOHOST|PASS|FAIL|DEADLOCK|TIMEOUT|stuck|mtvec|mcause|mepc|csr|trap|handler|Final|Total|Instructions} $line]} {
        puts "  $line"
    }
}
quit
