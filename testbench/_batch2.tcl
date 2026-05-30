set tb_dir "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/testbench"
cd $tb_dir

set tests [list \
    {_diag_jr_t0_code.txt _empty_data.txt diag_jr_t0} \
    {_diag_sep_code.txt _empty_data.txt diag_sep} \
    {_diag_ld_code.txt _empty_data.txt diag_ld} \
    {_diag_stack_code.txt _empty_data.txt diag_stack} \
    {_diag_jal_code.txt _empty_data.txt diag_jal} \
    {_diag_sw_code.txt _empty_data.txt diag_sw} \
    {_diag_swlw_code.txt _empty_data.txt diag_swlw} \
]

foreach t $tests {
    lassign $t code data name
    if {![file exists $code]} {
        puts "  $name: SKIP (no hex)"
        continue
    }
    if {[catch {exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code}" -generic_top "DATA_HEX=${data}" --timescale 1ns/1ps} err]} {
        puts "  $name: XELAB ERR: $err"
        continue
    }
    set sim_out [exec xsim tb_cfrv32_core --runall]
    set ok 0
    foreach line [split $sim_out "\n"] {
        if {[regexp {TOHOST:.*PASS} $line]} {
            puts "  $name: PASS [regexp -inline {cycle \d+} $line]"
            set ok 1
        } elseif {[regexp {TOHOST:.*FAIL} $line]} {
            puts "  $name: FAIL $line"
            set ok 1
        }
    }
    if {!$ok} {
        foreach line [split $sim_out "\n"] {
            if {[regexp {TIMEOUT|DEADLOCK|TOHOST} $line]} { puts "  $name: $line" }
        }
    }
}
quit
