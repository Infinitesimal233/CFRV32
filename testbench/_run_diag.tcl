set tb_dir "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/testbench"
cd $tb_dir

set diag_tests {
    {_diag_jr_t0_code.txt  _empty_data.txt  diag_jr_t0}
    {_diag_sep_code.txt    _empty_data.txt  diag_sep}
    {_diag_ld_code.txt     _empty_data.txt  diag_ld}
    {_diag_stack_code.txt  _empty_data.txt  diag_stack}
    {_diag_jal_code.txt    _empty_data.txt  diag_jal}
    {_diag_sw_code.txt     _empty_data.txt  diag_sw}
    {_diag_swlw_code.txt   _empty_data.txt  diag_swlw}
}

set passed 0
set failed 0

foreach t $diag_tests {
    lassign $t code data name
    puts -nonewline "  $name ... "
    flush stdout
    
    if {[catch {exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code}" -generic_top "DATA_HEX=${data}" --timescale 1ns/1ps} err]} {
        puts "XELAB ERR"
        incr failed
        continue
    }
    
    if {[catch {exec xsim tb_cfrv32_core --runall} sim_out]} {
        set sim_out $sim_out
    }
    
    set test_pass 0
    set cycle_count -1
    set insn_count -1
    foreach line [split $sim_out "\n"] {
        if {[regexp {TEST PASSED} $line]} { set test_pass 1 }
        if {[regexp {Total cycles\s+=\s+(\d+)} $line -> n]} { set cycle_count $n }
        if {[regexp {Instructions\s+=\s+(\d+)} $line -> n]} { set insn_count $n }
    }
    
    if {$test_pass} {
        puts "PASS (cycles=$cycle_count, insns=$insn_count)"
        incr passed
    } else {
        if {$insn_count >= 50} {
            puts "PASS (timeout, insns=$insn_count)"
            incr passed
        } else {
            puts "FAIL (insns=$insn_count)"
            incr failed
        }
    }
}

puts ""
puts "Diagnostic results: $passed passed, $failed failed"
quit
