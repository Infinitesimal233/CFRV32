set code_hex "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official/csr_code.txt"
set data_hex "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official/csr_data.txt"
exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}" --timescale 1ns/1ps
puts "Running simulation..."
catch {exec xsim tb_cfrv32_core --runall} sim_out
# Print TOHOST line
foreach line [split $sim_out "\n"] {
    if {[regexp {TOHOST|TEST PASSED|TEST FAILED|CSR_BR|PC_X|MRET} $line]} {
        puts $line
    }
}
# Print last 15 lines
set lines [split $sim_out "\n"]
set start [expr {[llength $lines] - 15}]
if {$start < 0} { set start 0 }
puts ""
puts "=== Last 15 lines ==="
foreach line [lrange $lines $start end] {
    puts $line
}
quit
