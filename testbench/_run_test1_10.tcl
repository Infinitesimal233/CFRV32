set tb_dir "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/testbench"
set test_base "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests"
cd $tb_dir

set results {}
set passed 0
set failed 0

for {set i 1} {$i <= 10} {incr i} {
    set code_hex "${test_base}/test${i}/T${i}code.txt"
    set data_hex "${test_base}/test${i}/T${i}data.txt"

    if {![file exists $code_hex]} {
        lappend results "test$i  SKIP (no hex)"
        continue
    }

    if {[catch {exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}" --timescale 1ns/1ps} err]} {
        lappend results "test$i  XELAB ERR"
        incr failed
        continue
    }

    set sim_out [exec xsim tb_cfrv32_core --runall]
    set tohost_found 0
    set tohost_val -1
    set cycle_count -1
    set insn_count -1
    set test_pass 0
    foreach line [split $sim_out "\n"] {
        if {[regexp {TEST PASSED} $line]} { set test_pass 1 }
        if {[regexp {TOHOST: write detected at cycle (\d+)} $line -> cyc]} {
            set cycle_count $cyc
        }
        if {[regexp {TOHOST: value = 0x[0-9a-fA-F]+ \((-?\d+)\)} $line -> val]} {
            set tohost_val $val
            set tohost_found 1
        }
        if {[regexp {Instructions\s+=\s+(\d+)} $line -> insn]} {
            set insn_count $insn
        }
    }

    if {$tohost_found} {
        if {$tohost_val == 0} {
            lappend results "test$i  PASS  tohost=0  cycles=$cycle_count  insns=$insn_count"
            incr passed
        } else {
            lappend results "test$i  FAIL  tohost=$tohost_val  cycles=$cycle_count  insns=$insn_count"
            incr failed
        }
    } elseif {$test_pass} {
        lappend results "test$i  PASS  (by self-check)  cycles=$cycle_count  insns=$insn_count"
        incr passed
    } else {
        set reason "TIMEOUT"
        foreach line [split $sim_out "\n"] {
            if {[regexp {DEADLOCK} $line]} { set reason "DEADLOCK" }
        }
        lappend results "test$i  FAIL  $reason  insns=$insn_count"
        incr failed
    }
}

puts ""
puts "=== test1 ~ test10 (C programs) ==="
puts "Results: $passed passed, $failed failed"
foreach r $results { puts "  $r" }
quit
