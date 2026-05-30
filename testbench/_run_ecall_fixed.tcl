# Quick run ECALL mini test with all fixes applied
set src_dir "../source"
file delete -force xsim.dir

puts "=== Compiling... ==="
if {[catch {exec xvlog -sv \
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
    tb_cfrv32_core.sv} err]} {
    puts "XVLOG ERROR: $err"
    quit
}

puts "=== Elaborating... ==="
if {[catch {exec xelab tb_cfrv32_core \
    -generic_top "CODE_HEX=../riscv_tests/official/ecall_mini_code.txt" \
    -generic_top "DATA_HEX=../riscv_tests/official/ecall_mini_data.txt" \
    --timescale 1ns/1ps} err]} {
    puts "XELAB ERROR: $err"
    quit
}

puts "=== Simulating... ==="
set sim_start [clock seconds]
catch {exec xsim tb_cfrv32_core --runall} sim_out
set sim_elapsed [expr {[clock seconds] - $sim_start}]

puts ""
puts "=== Key Events ==="
set tohost_val "NONE"
foreach line [split $sim_out "\n"] {
    if {[regexp {TOHOST|PASSED|FAILED|Final PC|Instructions|mtvec=0x|mepc=0x|pc_next=0x|ILLEGAL|ECALL|CSR_DEBUG} $line]} {
        puts "  $line"
    }
    if {[regexp {TOHOST:.*value\s*=\s*(0x[0-9a-fA-F]+)} $line -> v]} {
        set tohost_val $v
    }
}

puts ""
puts "=== Summary ==="
puts "  sim_time=${sim_elapsed}s  tohost=$tohost_val"
quit
