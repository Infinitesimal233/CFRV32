set script_dir [file dirname [info script]]
set tb_dir     [file normalize "${script_dir}/../../testbench"]

# rv32mi tests that built successfully
set all_tests {csr scall illegal mcsr zicntr}

puts "============================================================"
puts " CFRV32 — rv32mi privileged tests"
puts " [llength $all_tests] tests"
puts "============================================================"
puts ""

cd $tb_dir

set PASS 0
set FAIL 0
set FAIL_LIST {}

foreach test_name $all_tests {
    set code_hex "${script_dir}/${test_name}_code.txt"
    set data_hex "${script_dir}/${test_name}_data.txt"

    if {![file exists $code_hex]} {
        puts [format "  %-10s  SKIP (no hex)" $test_name]
        continue
    }

    puts -nonewline [format "  %-10s ... " $test_name]
    flush stdout

    # Elaborate
    if {[catch {exec xelab tb_cfrv32_core \
        -generic_top "CODE_HEX=${code_hex}" \
        -generic_top "DATA_HEX=${data_hex}" \
        --timescale 1ns/1ps} result]} {
        puts "XELAB ERR"
        incr FAIL
        lappend FAIL_LIST $test_name
        continue
    }

    # Simulate
    catch {exec xsim tb_cfrv32_core --runall} sim_out

    # Parse xsim.log
    set log_file "${tb_dir}/xsim.log"
    if {[file exists $log_file]} {
        set fh [open $log_file r]
        set log_data [read $fh]
        close $fh

        set tohost_val ""
        set cycles ""
        set insns ""
        set ipc ""
        set tohost_detected 0
        regexp {TOHOST: value = 0x[0-9a-fA-F]+ \((-?\d+)\)} $log_data -> tohost_val
        regexp {Total cycles\s+=\s+(\d+)} $log_data -> cycles
        regexp {Instructions\s+=\s+(\d+)} $log_data -> insns

        if {[regexp {TOHOST: write detected} $log_data]} {
            set tohost_detected 1
        }

        if {$cycles ne "" && $insns ne "" && $cycles > 0} {
            set ipc [format "%.3f" [expr {double($insns) / $cycles}]]
        }

        if {$tohost_val eq "0"} {
            puts [format "PASS  (%s cycles, %s insns, IPC=%s)" $cycles $insns $ipc]
            incr PASS
        } elseif {$tohost_val ne ""} {
            puts [format "FAIL  (code=%s, %s cycles, %s insns, IPC=%s)" $tohost_val $cycles $insns $ipc]
            incr FAIL
            lappend FAIL_LIST "${test_name}(code=${tohost_val})"
        } else {
            if {$tohost_detected} {
                puts [format "PASS  (%s cycles, %s insns, IPC=%s)" $cycles $insns $ipc]
                incr PASS
            } else {
                puts [format "FAIL  (no tohost, %s cycles, %s insns, IPC=%s)" $cycles $insns $ipc]
                incr FAIL
                lappend FAIL_LIST $test_name
            }
        }
    } else {
        puts "FAIL  (no log)"
        incr FAIL
        lappend FAIL_LIST $test_name
    }
}

puts ""
puts "============================================================"
puts " Results: $PASS passed, $FAIL failed"
if {[llength $FAIL_LIST] > 0} {
    puts " Failed: [join $FAIL_LIST {, }]"
}
puts "============================================================"

quit
