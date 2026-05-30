set tb_dir     [file dirname [info script]]
set script_dir [file normalize "${tb_dir}/../riscv_tests/official"]
set src_dir    [file normalize "${tb_dir}/../source"]

# Clean and recompile (source changed)
file delete -force xsim.dir
if {[catch {exec xvlog --sv {*}[glob ${src_dir}/*.v] tb_cfrv32_core.sv} result]} {
    puts "XVLOG ERR: $result"
    quit
}

set code_hex "${script_dir}/csr_code.txt"
set data_hex "${script_dir}/csr_data.txt"

puts "============================================================"
puts " CSR Debug Test with display tracing"
puts " CODE: $code_hex"
puts "============================================================"

if {[catch {exec xelab tb_cfrv32_core \
    -generic_top "CODE_HEX=${code_hex}" \
    -generic_top "DATA_HEX=${data_hex}" \
    --timescale 1ns/1ps} result]} {
    puts "XELAB ERR: $result"
    quit
}

puts "Running simulation..."
catch {exec xsim tb_cfrv32_core --runall} sim_out

# Print all CSR_DEBUG lines
puts ""
puts "=== CSR_DEBUG trace ==="
foreach line [split $sim_out "\n"] {
    if {[regexp {CSR_DEBUG|TOHOST|TEST} $line]} {
        puts $line
    }
}

# Print last 30 lines
puts ""
puts "=== Last 30 lines of output ==="
set lines [split $sim_out "\n"]
set start [expr {[llength $lines] - 30}]
if {$start < 0} { set start 0 }
foreach line [lrange $lines $start end] {
    puts $line
}

quit
