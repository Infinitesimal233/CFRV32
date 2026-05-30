set script_dir [file dirname [info script]]
set tb_dir     [file normalize "${script_dir}/../../testbench"]
set test_name  "csr"

set code_hex "${script_dir}/${test_name}_code.txt"
set data_hex "${script_dir}/${test_name}_data.txt"

puts "=== Debug: ${test_name} ==="
cd $tb_dir

catch {exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}" --timescale 1ns/1ps} xelab_out
catch {exec xsim tb_cfrv32_core --runall} sim_out

set f [open "${tb_dir}/xsim.log" r]
set log [read $f]
close $f

# Print lines with TOHOST, test_, mcause, mepc, mstatus
foreach line [split $log "\n"] {
    if {[string match "*TOHOST:*" $line] || [string match "*PASS*" $line] || [string match "*FAIL*" $line] || [string match "*Final*" $line] || [string match "*Instructions*" $line] || [string match "*cycles*" $line] || [string match "*Stall*" $line]} {
        puts $line
    }
}

puts ""
puts "--- Log tail (last 20 lines) ---"
set lines [split $log "\n"]
set start [expr {[llength $lines] - 25}]
if {$start < 0} { set start 0 }
for {set i $start} {$i < [llength $lines]} {incr i} {
    puts [lindex $lines $i]
}

quit
