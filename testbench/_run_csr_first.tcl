set code_hex "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official/csr_test_code.txt"
set data_hex "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official/csr_test_data.txt"

if {[catch {exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}" --timescale 1ns/1ps} result]} {
    puts "XELAB ERR: $result"
    quit
}

# Use Tcl mode for timed simulation
puts "Running simulation (first 1200ns via Tcl)..."
set sim_out [exec xsim tb_cfrv32_core --tclbatch <<TCLEND]
run 1200ns
quit
TCLEND
puts $sim_out]

# Write output to file
set f [open "_first_1200ns.txt" w]
puts $f $sim_out
close $f

puts ""
puts "=== Key events ==="
foreach line [split $sim_out "\n"] {
    if {[string match "*TOHOST*" $line]} { puts $line }
    if {[string match "*PC_X*" $line]} { puts $line }
    if {[string match "*MRET*" $line]} { puts $line }
    if {[string match "*mepc*" $line]} { puts $line }
}
quit
