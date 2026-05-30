set code_path "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/testbench/_soc_smoke_code.txt"
set data_path "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official/simple_data.txt"
set src_dir "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/source"
set root_dir "d:/max_riscv/max_riscv_master/max_riscv_master"
set tb_dir "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/testbench"

# Recompile with all dependencies
exec xvlog -sv \
    ${root_dir}/ramXE_DUAL.v \
    ${root_dir}/MYFIFOD.v \
    ${src_dir}/ahb_master.v \
    ${src_dir}/alu.v \
    ${src_dir}/apb_bridge.v \
    ${src_dir}/apb_decoder.v \
    ${src_dir}/apb_gpio.v \
    ${src_dir}/apb_mtime.v \
    ${src_dir}/apb_uart.v \
    ${src_dir}/branch_comp.v \
    ${src_dir}/bus_mux.v \
    ${src_dir}/cfrv32_core.v \
    ${src_dir}/cfrv32_csr.v \
    ${src_dir}/decoder.v \
    ${src_dir}/ex_mem.v \
    ${src_dir}/forward_mux.v \
    ${src_dir}/forward_unit.v \
    ${src_dir}/hazard_detect.v \
    ${src_dir}/id_ex.v \
    ${src_dir}/if_id.v \
    ${src_dir}/imm_gen.v \
    ${src_dir}/interrupt_ctrl.v \
    ${src_dir}/mem_handler.v \
    ${src_dir}/mem_wb.v \
    ${src_dir}/pc_reg.v \
    ${src_dir}/regfile.v \
    ${src_dir}/cfrv32_soc.v \
    ${tb_dir}/tb_cfrv32_soc.sv

exec xelab tb_cfrv32_soc \
    -generic_top "CODE_HEX=${code_path}" \
    -generic_top "DATA_HEX=${data_path}" \
    --timescale 1ns/1ps

set sim_out [exec xsim tb_cfrv32_soc --runall]

set tohost ""
regexp {TOHOST: value = 0x[0-9a-fA-F]+ \((-?\d+)\)} $sim_out -> tohost
puts ""
if {$tohost eq "0"} {
    puts "*** SoC SMOKE TEST PASSED (GPIO+UART+MTIME) ***"
} elseif {$tohost ne ""} {
    puts "*** SoC SMOKE TEST FAILED (tohost=$tohost) ***"
} else {
    puts "*** SoC SMOKE TEST: NO TOHOST (timeout/deadlock) ***"
}
puts $sim_out
quit
