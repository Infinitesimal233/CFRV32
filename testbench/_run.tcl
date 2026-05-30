exec xelab tb_cfrv32_core -generic_top "CODE_HEX=crt0v3_code.txt" -generic_top "DATA_HEX=crt0v3_data.txt" --timescale 1ns/1ps
puts "--- XELAB DONE ---"
set sim_out [exec xsim tb_cfrv32_core --runall]
foreach line [split $sim_out "\n"] {
    if {[regexp {TOHOST|TEST|Final|Total cyc|Instruction|PASS|FAIL|Reason|write detected|PC=0x|insns=|TIMEOUT|DEADLOCK|Reset|stuck} $line]} {
        puts "  $line"
    }
}
quit
