set common_dir [file dirname [info script]]
set base_dir [file normalize "${common_dir}/../.."]
set src_dir "${base_dir}/source"
set tb_dir  "${base_dir}/testbench"

cd ${tb_dir}

puts "Compiling..."
file delete -force xsim.dir
if {[catch {exec xvlog --sv {*}[glob ${src_dir}/*.v] tb_cfrv32_debug.sv} result]} {
    puts "XVLOG: $result"
    quit
}

puts "Elaborating..."
if {[catch {exec xelab tb_cfrv32_debug --timescale 1ns/1ps} result]} {
    puts "xelab: $result"
    quit
}

puts "Simulating..."
catch {exec xsim tb_cfrv32_debug --runall} sim_out
puts $sim_out

quit
