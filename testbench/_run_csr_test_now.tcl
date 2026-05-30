set code_hex "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official/csr_test_code.txt"
set data_hex "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official/csr_test_data.txt"
if {[catch {exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}" --timescale 1ns/1ps} result]} {
    puts "XELAB ERR: $result"
}
puts "Running simulation..."
catch {exec xsim tb_cfrv32_core --runall} sim_out
foreach line [split $sim_out "\n"] {
    if {[regexp {TOHOST|TEST PASSED|TEST FAILED|CSR_DEBUG|CSR_WB|CSR_BR} $line]} {
        puts $line
    }
}
puts ""
puts "=== Last 10 lines ==="
set lines [split $sim_out "\n"]
set start [expr {[llength $lines] - 10}]
if {$start < 0} { set start 0 }
foreach line [lrange $lines $start end] {
    puts $line
}
quit
