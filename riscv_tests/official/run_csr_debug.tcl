set script_dir [file dirname [info script]]
set tb_dir     [file normalize "${script_dir}/../../testbench"]
set src_dir    [file normalize "${script_dir}/../../source"]

cd $tb_dir
file delete -force xsim.dir

if {[catch {exec xvlog --sv {*}[glob ${src_dir}/*.v] tb_cfrv32_core.sv} result]} {
    puts "XVLOG ERR: $result"
    quit
}

set code_hex "${script_dir}/csr_code.txt"
set data_hex "${script_dir}/csr_data.txt"

puts "============================================================"
puts " CSR Debug Test"
puts " CODE: $code_hex"
puts "============================================================"

if {[catch {exec xelab tb_cfrv32_core \
    -generic_top "CODE_HEX=${code_hex}" \
    -generic_top "DATA_HEX=${data_hex}" \
    --timescale 1ns/1ps} result]} {
    puts "XELAB ERR: $result"
    quit
}

catch {exec xsim tb_cfrv32_core --runall} sim_out

# Print key lines
foreach line [split $sim_out "\n"] {
    if {[regexp {TOHOST|TEST|DEADLOCK|TIMEOUT|Final|Total|Instructions|Stall|PC=0x[0-9a-fA-F]+ } $line]} {
        puts $line
    }
    if {[regexp {CSR_DEBUG} $line]} {
        puts $line
    }
}

puts ""
puts "Full output (last 30 lines):"
set lines [split $sim_out "\n"]
set start [expr {[llength $lines] - 30}]
if {$start < 0} { set start 0 }
foreach line [lrange $lines $start end] {
    puts $line
}

quit
