set common_dir [file dirname [info script]]
set base_dir [file normalize "${common_dir}/../.."]
set tb_dir "${base_dir}/testbench"
set code_hex "${base_dir}/riscv_tests/official/lh_code.txt"
set data_hex "${base_dir}/riscv_tests/official/lh_data.txt"

cd ${tb_dir}

puts "Elaborating lh test..."
if {[catch {exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}" --timescale 1ns/1ps} result]} {
    puts "xelab: $result"
}

puts "Simulating..."
catch {exec xsim tb_cfrv32_core --runall} sim_out

set f [open "${tb_dir}/xsim.log" r]
set log [read $f]
close $f

# Print all TOHOST-related lines and PC traces
set in_trace 0
foreach line [split $log "\n"] {
    if {[string match "*TOHOST:*" $line]} {
        puts $line
    }
    if {[string match "*TEST PASSED*" $line] || [string match "*TEST FAILED*" $line]} {
        puts $line
    }
    if {[string match "*Total cycles*" $line] || [string match "*Instructions*" $line]} {
        puts $line
    }
}

quit
