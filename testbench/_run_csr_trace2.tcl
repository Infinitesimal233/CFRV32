set code_hex "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official/csr_test_code.txt"
set data_hex "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official/csr_test_data.txt"

if {[catch {exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}" --timescale 1ns/1ps} result]} {
    puts "XELAB ERR: $result"
    quit
}

puts "Running simulation (1000ns)..."
catch {exec xsim tb_cfrv32_core --run 1000ns} sim_out

# Write full output to file for inspection
set f [open "_csr_trace_output.txt" w]
puts $f $sim_out
close $f

puts "Output written to _csr_trace_output.txt"
puts ""
puts "=== Searching for key patterns ==="
foreach line [split $sim_out "\n"] {
    if {[string match "*TOHOST*" $line] || [string match "*PC_X*" $line] || [string match "*MRET*" $line]} {
        puts $line
    }
}
quit
