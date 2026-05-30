set tests_dir "../riscv_tests"
set PASS 0
set FAIL 0

for {set i 1} {$i <= 10} {incr i} {
    set code_hex "${tests_dir}/test${i}/t${i}_code.txt"
    set data_hex "${tests_dir}/test${i}/t${i}_data.txt"

    if {![file exists $code_hex]} {
        puts [format "  test%-2d  SKIP (no hex)" $i]
        continue
    }
    if {![file exists $data_hex]} {
        set data_hex "${tests_dir}/common/minimal_data.txt"
    }

    puts -nonewline [format "  test%-2d ... " $i]
    flush stdout

    if {[catch {exec xelab tb_cfrv32_core \
        -generic_top "CODE_HEX=${code_hex}" \
        -generic_top "DATA_HEX=${data_hex}" \
        --timescale 1ns/1ps} result]} {
        puts "XELAB ERR"
        incr FAIL
        continue
    }

    catch {exec xsim tb_cfrv32_core --runall} sim_out

    set logfile "xsim.log"
    if {[file exists $logfile]} {
        set f [open $logfile r]
        set log [read $f]
        close $f

        set tohost_val ""
        set cycles ""
        set insns ""
        regexp {TOHOST: value = 0x[0-9a-fA-F]+ \((-?\d+)\)} $log -> tohost_val
        regexp {Total cycles\s+=\s+(\d+)} $log -> cycles
        regexp {Instructions\s+=\s+(\d+)} $log -> insns

        set ipc ""
        if {$cycles ne "" && $insns ne "" && $cycles > 0} {
            set ipc [format "%.3f" [expr {double($insns) / $cycles}]]
        }

        if {$tohost_val eq "0"} {
            puts [format "PASS  (%s cyc, %s insn, IPC=%s)" $cycles $insns $ipc]
            incr PASS
        } elseif {$tohost_val ne ""} {
            puts [format "FAIL  (code=%s, %s cyc)" $tohost_val $cycles]
            incr FAIL
        } else {
            if {[regexp {TOHOST: write detected} $log]} {
                puts [format "PASS  (%s cyc, %s insn, IPC=%s)" $cycles $insns $ipc]
                incr PASS
            } else {
                puts [format "FAIL  (no tohost, %s cyc)" $cycles]
                incr FAIL
            }
        }
    } else {
        puts "FAIL  (no log)"
        incr FAIL
    }
}

puts ""
puts "Results: $PASS passed, $FAIL failed out of 10"
quit
