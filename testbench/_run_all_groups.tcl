# Comprehensive test runner: test1-10, _diag, official
set tb_dir "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/testbench"
set test_base "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests"
cd $tb_dir

set all_results {}
set pass_count 0
set fail_count 0
set skip_count 0

proc run_one_test {code_hex data_hex label} {
    # xelab
    if {[catch {exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}" --timescale 1ns/1ps} err]} {
        return [list "SKIP" "xelab error" -1 -1]
    }
    # xsim
    if {[catch {exec xsim tb_cfrv32_core --runall} sim_out]} {
        set sim_out $sim_out
    }

    set tohost_found 0
    set tohost_val -999
    set cycle_count -1
    set insn_count -1
    set deadlock 0

    foreach line [split $sim_out "\n"] {
        if {[regexp {TOHOST: write detected at cycle (\d+)} $line -> cyc]} {
            set cycle_count $cyc
        }
        if {[regexp {TOHOST: value = 0x([0-9a-fA-F]+)} $line -> hex]} {
            set tohost_val [expr 0x$hex]
            set tohost_found 1
        }
        if {[regexp {Instructions\s+=\s+(\d+)} $line -> insn]} {
            set insn_count $insn
        }
        if {[regexp {DEADLOCK|deadlock} $line]} {
            set deadlock 1
        }
    }

    if {$tohost_found} {
        if {$tohost_val == 0} {
            return [list "PASS" "tohost=0" $cycle_count $insn_count]
        } else {
            return [list "FAIL" "tohost=$tohost_val" $cycle_count $insn_count]
        }
    } else {
        if {$deadlock} {
            return [list "FAIL" "DEADLOCK" $cycle_count $insn_count]
        } elseif {$insn_count >= 50} {
            return [list "WARN" "TIMEOUT (no tohost, $insn_count insns)" $cycle_count $insn_count]
        } else {
            return [list "FAIL" "TIMEOUT ($insn_count insns)" $cycle_count $insn_count]
        }
    }
}

# ============================================================
# Group 1: test1 - test10
# ============================================================
puts "========== test1 - test10 =========="
for {set i 1} {$i <= 10} {incr i} {
    set code_hex "${test_base}/test${i}/t${i}_code.txt"
    set data_hex "${test_base}/test${i}/t${i}_data.txt"

    if {![file exists $code_hex] || ![file exists $data_hex]} {
        puts "  test$i: SKIP (missing hex files)"
        lappend all_results [list "test$i" "SKIP" "missing hex" -1 -1]
        incr skip_count
        continue
    }

    puts -nonewline "  test$i ... "
    flush stdout
    set result [run_one_test $code_hex $data_hex "test$i"]
    lassign $result status detail cycles insns
    puts "$status ($detail, cycles=$cycles, insns=$insns)"
    lappend all_results [list "test$i" $status $detail $cycles $insns]
    if {$status eq "PASS"} { incr pass_count } else { incr fail_count }
}

# ============================================================
# Group 2: Diagnostic tests
# ============================================================
puts ""
puts "========== Diagnostic tests =========="
set diag_tests {
    {_diag_jr_t0_code.txt  _empty_data.txt  diag_jr_t0}
    {_diag_sep_code.txt    _empty_data.txt  diag_sep}
    {_diag_ld_code.txt     _empty_data.txt  diag_ld}
    {_diag_stack_code.txt  _empty_data.txt  diag_stack}
    {_diag_jal_code.txt    _empty_data.txt  diag_jal}
    {_diag_sw_code.txt     _empty_data.txt  diag_sw}
    {_diag_swlw_code.txt   _empty_data.txt  diag_swlw}
}

foreach t $diag_tests {
    lassign $t code data name
    set code_hex "${code}"
    set data_hex "${data}"

    if {![file exists $code_hex]} {
        puts "  $name: SKIP (missing $code_hex)"
        lappend all_results [list $name "SKIP" "missing code hex" -1 -1]
        incr skip_count
        continue
    }

    puts -nonewline "  $name ... "
    flush stdout
    set result [run_one_test $code_hex $data_hex $name]
    lassign $result status detail cycles insns
    puts "$status ($detail, cycles=$cycles, insns=$insns)"
    lappend all_results [list $name $status $detail $cycles $insns]
    if {$status eq "PASS"} { incr pass_count } else { incr fail_count }
}

# ============================================================
# Group 3: Official riscv-tests
# ============================================================
puts ""
puts "========== Official RV32I tests =========="
set official_dir "${test_base}/official"

# Build list from matching code/data pairs (skip csr_debug which has no data)
set official_tests {}
foreach code_file [glob -directory $official_dir *_code.txt] {
    set base [file rootname $code_file]
    # strip _code suffix: add_code.txt -> add
    set name [file tail $base]
    regsub {_code$} $name {} name

    set data_file "${official_dir}/${name}_data.txt"
    if {[file exists $data_file]} {
        lappend official_tests [list $code_file $data_file $name]
    }
}

foreach t $official_tests {
    lassign $t code data name

    puts -nonewline "  $name ... "
    flush stdout
    set result [run_one_test $code $data $name]
    lassign $result status detail cycles insns
    puts "$status ($detail, cycles=$cycles, insns=$insns)"
    lappend all_results [list $name $status $detail $cycles $insns]
    if {$status eq "PASS"} { incr pass_count } else { incr fail_count }
}

# ============================================================
# Final summary
# ============================================================
puts ""
puts "========================================"
puts "           FINAL SUMMARY"
puts "========================================"
puts " PASS:  $pass_count"
puts " FAIL:  $fail_count"
puts " SKIP:  $skip_count"
puts " TOTAL: [expr $pass_count + $fail_count + $skip_count]"
puts ""

# Print failures
if {$fail_count > 0} {
    puts "=== FAILURES ==="
    foreach r $all_results {
        lassign $r name status detail cycles insns
        if {$status eq "FAIL" || $status eq "WARN"} {
            puts [format "  %-20s %-6s %-30s cycles=%-6s insns=%s" $name $status $detail $cycles $insns]
        }
    }
}

# Print all results table
puts ""
puts "=== FULL RESULTS TABLE ==="
foreach r $all_results {
    lassign $r name status detail cycles insns
    puts [format "  %-20s %-6s %-30s cycles=%-6s insns=%s" $name $status $detail $cycles $insns]
}

quit
