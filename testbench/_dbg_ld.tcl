set tb_dir "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/testbench"
set code "${tb_dir}/_diag_ld_code.txt"
set data "${tb_dir}/_diag_ld_data.txt"
if {![file exists $data] || [file size $data] < 4} {
    set data "${tb_dir}/_empty_data.txt"
}
exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code}" -generic_top "DATA_HEX=${data}" --timescale 1ns/1ps
set sim_out [exec xsim tb_cfrv32_core --runall]
set tohost ""
set cycles ""
set insns ""
regexp {TOHOST: value = 0x[0-9a-fA-F]+ \((-?\d+)\)} $sim_out -> tohost
regexp {Total cycles\s+=\s+(\d+)} $sim_out -> cycles
regexp {Instructions\s+=\s+(\d+)} $sim_out -> insns
if {$cycles ne "" && $insns ne "" && $cycles > 0} {
    set ipc [format "%.3f" [expr {double($insns) / $cycles}]]
} else { set ipc "N/A" }
if {$tohost eq "0"} {
    puts "PASS  IPC=$ipc  (${cycles} cyc, ${insns} insns)"
} elseif {$tohost ne ""} {
    puts "FAIL  tohost=$tohost  (${cycles} cyc, ${insns} insns)"
} else {
    puts "NO_TOHOST  (${cycles} cyc, ${insns} insns)"
}
quit
