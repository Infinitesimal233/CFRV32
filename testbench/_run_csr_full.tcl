set script_dir "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official"
set src_dir    "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/source"

file delete -force xsim.dir
if {[catch {exec xvlog --sv {*}[glob ${src_dir}/*.v] tb_cfrv32_core.sv} result]} {
    puts "XVLOG ERR: $result"
    quit
}

set code_hex "${script_dir}/csr_code.txt"
set data_hex "${script_dir}/csr_data.txt"

if {[catch {exec xelab tb_cfrv32_core \
    -generic_top "CODE_HEX=${code_hex}" \
    -generic_top "DATA_HEX=${data_hex}" \
    --timescale 1ns/1ps} result]} {
    puts "XELAB ERR: $result"
    quit
}

puts "Running simulation..."
catch {exec xsim tb_cfrv32_core --runall} sim_out

# Check for TOHOST result
puts ""
puts "=== TOHOST and key events ==="
foreach line [split $sim_out "\n"] {
    if {[regexp {TOHOST|TEST PASSED|TEST FAILED|CSR_BR|PC_X|MRET} $line]} {
        puts $line
    }
}

puts ""
puts "=== Last 15 lines ==="
set lines [split $sim_out "\n"]
set start [expr {[llength $lines] - 15}]
if {$start < 0} { set start 0 }
foreach line [lrange $lines $start end] {
    puts $line
}

quit
