set tb_dir "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/testbench"
cd $tb_dir

# Re-analyze all source files
set src_dir "../source"
exec xvlog -sv \
    ${src_dir}/cfrv32_core.v \
    ${src_dir}/cfrv32_csr.v \
    ${src_dir}/id_ex.v \
    ${src_dir}/if_id.v \
    ${src_dir}/ex_mem.v \
    ${src_dir}/mem_wb.v \
    ${src_dir}/decoder.v \
    ${src_dir}/regfile.v \
    ${src_dir}/imm_gen.v \
    ${src_dir}/alu.v \
    ${src_dir}/branch_comp.v \
    ${src_dir}/forward_mux.v \
    ${src_dir}/forward_unit.v \
    ${src_dir}/hazard_detect.v \
    ${src_dir}/interrupt_ctrl.v \
    ${src_dir}/mem_handler.v \
    ${src_dir}/pc_reg.v \
    ${src_dir}/bus_mux.v \
    ${src_dir}/ahb_master.v \
    tb_cfrv32_core.sv

exec xelab tb_cfrv32_core -generic_top "CODE_HEX=d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official/ecall_mini_code.txt" -generic_top "DATA_HEX=d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official/ecall_mini_data.txt" --timescale 1ns/1ps

set sim_out [exec xsim tb_cfrv32_core --runall]
foreach line [split $sim_out "\n"] {
    if {[regexp {INT_CTRL|CSR_EXC|TOHOST|MRET|PC_X|TIMEOUT|DEADLOCK|Final|Total|Instructions|write detected|\[    \d\]|\[   \d\d\]|\[  \d\d\d\]|\[ \d\d\d\d\]} $line]} {
        puts "  $line"
    }
}
quit
