set code_hex "../riscv_tests/common/soc_periph_code.txt"
set data_hex "../riscv_tests/common/soc_periph_data.txt"

file delete -force xsim.dir

puts "Compiling SoC..."
if {[catch {exec xvlog --sv {*}[glob ../source/*.v] ../source/MYFIFOD.v ../source/ramXE_DUAL.v tb_cfrv32_soc.sv} result]} {
    puts "XVLOG ERR: $result"
    quit
}
puts "  Compile OK"

puts "Elaborating..."
if {[catch {exec xelab tb_cfrv32_soc -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}" --timescale 1ns/1ps} result]} {
    puts "XELAB ERR: $result"
    quit
}
puts "  Elab OK"

puts "Simulating..."
catch {exec xsim tb_cfrv32_soc --runall} sim_out

# Status prints and key debug
foreach line [split $sim_out "\n"] {
    if {[regexp {^\[|TOHOST|TEST (PASSED|FAILED)\*\*|Final PC|Total cycles|GPIO_OUT|PC=0x} $line]} {
        puts $line
    }
}

quit
