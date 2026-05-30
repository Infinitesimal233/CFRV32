set script_dir [file dirname [info script]]
set tb_dir     [file normalize "${script_dir}/../../testbench"]
set test_name  "csr_test"

set code_hex "${script_dir}/${test_name}_code.txt"
set data_hex "${script_dir}/${test_name}_data.txt"

puts "=== CFRV32 CSR Test ==="
puts "CODE: ${code_hex}"

cd $tb_dir

puts "Compiling RTL..."
if {[catch {exec xvlog -sv ../source/*.v tb_cfrv32_core.sv} xvlog_out]} {
    puts "xvlog output:"
    puts $xvlog_out
}

puts "Elaborating..."
if {[catch {exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}" --timescale 1ns/1ps} xelab_out]} {
    puts "xelab output:"
    puts $xelab_out
}

puts "Simulating..."
if {[catch {exec xsim tb_cfrv32_core --runall} sim_out]} {
    # xsim often returns non-zero even on success
}

set f [open "${tb_dir}/xsim.log" r]
set log [read $f]
close $f

foreach line [split $log "\n"] {
    if {[string match "*TOHOST:*" $line] || [string match "*PASS*" $line] || [string match "*FAIL*" $line] || [string match "*Final*" $line] || [string match "*Instructions*" $line]} {
        puts $line
    }
}

puts "\n--- Log tail ---"
set lines [split $log "\n"]
set start [expr {[llength $lines] - 40}]
if {$start < 0} { set start 0 }
for {set i $start} {$i < [llength $lines]} {incr i} {
    puts [lindex $lines $i]
}

quit
