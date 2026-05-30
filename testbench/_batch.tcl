set tests {
    {_tc.txt _td.txt "crt0+main"}
}
cd d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/testbench
exec xelab tb_cfrv32_core -generic_top "CODE_HEX=_tc.txt" -generic_top "DATA_HEX=_td.txt" --timescale 1ns/1ps
set sim_out [exec xsim tb_cfrv32_core --runall]
set tohost_seen 0
foreach line [split $sim_out "\n"] {
    if {[regexp {TOHOST:} $line]} {
        puts "  crt0+main: $line"
        set tohost_seen 1
    }
}
if {!$tohost_seen} { puts "  crt0+main: NO TOHOST" }
quit
