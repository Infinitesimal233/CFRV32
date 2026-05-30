set code_path "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/common/mtime_bb_diag_code.txt"
set data_path "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official/simple_data.txt"
exec xelab tb_cfrv32_soc -generic_top "CODE_HEX=$code_path" -generic_top "DATA_HEX=$data_path" --timescale 1ns/1ps
quit
