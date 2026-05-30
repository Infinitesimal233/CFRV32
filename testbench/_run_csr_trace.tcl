set code_hex "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official/csr_test_code.txt"
set data_hex "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official/csr_test_data.txt"

if {[catch {exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}" --timescale 1ns/1ps} result]} {
    puts "XELAB ERR: $result"
    quit
}

puts "Running simulation (limited time)..."
catch {exec xsim tb_cfrv32_core --run 2000ns} sim_out

puts ""
puts "=== All PC_X / MRET / TOHOST (first 2000ns) ==="
foreach line [split $sim_out "\n"] {
    if {[regexp {TOHOST|PC_X|MRET|exc_taken} $line]} {
        puts $line
    }
}

puts ""
puts "=== CSR reads of mepc during handler ==="
foreach line [split $sim_out "\n"] {
    if {[regexp {mepc} $line]} {
        puts $line
    }
}

quit
