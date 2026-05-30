set script_dir [file dirname [info script]]
set tb_dir     [file normalize "${script_dir}/../../testbench"]

set ui_tests {simple add addi and andi auipc beq bge bgeu blt bltu bne \
              jal jalr lb lbu lh lhu lui lw or ori sb sh sll slli \
              slt slti sltiu sltu sra srai srl srli sub sw xor xori}

set mi_tests {csr scall illegal mcsr zicntr}
set custom_tests {csr_test}

set all_tests [concat $ui_tests $mi_tests $custom_tests]

cd $tb_dir

set PASS 0
set FAIL 0
set FAIL_LIST {}

puts "============================================================"
puts " CFRV32 — Full Test Suite (rv32ui + rv32mi + custom)"
puts " [llength $all_tests] tests"
puts "============================================================"
puts ""

foreach test_name $all_tests {
    set code_hex "${script_dir}/${test_name}_code.txt"
    set data_hex "${script_dir}/${test_name}_data.txt"

    if {![file exists $code_hex]} {
        puts [format "  %-10s  SKIP (no hex)" $test_name]
        continue
    }

    puts -nonewline [format "  %-10s ... " $test_name]
    flush stdout

    if {[catch {exec xelab tb_cfrv32_core \
        -generic_top "CODE_HEX=${code_hex}" \
        -generic_top "DATA_HEX=${data_hex}" \
        --timescale 1ns/1ps} result]} {
        puts "XELAB ERR"
        incr FAIL
        lappend FAIL_LIST $test_name
        continue
    }

    catch {exec xsim tb_cfrv32_core --runall} sim_out

    set log_file "${tb_dir}/xsim.log"
    if {[file exists $log_file]} {
        set fh [open $log_file r]
        set log_data [read $fh]
        close $fh

        set tohost_val ""
        set cycles ""
        set insns ""
        set ipc ""
        regexp {TOHOST: value = 0x[0-9a-fA-F]+ \((-?\d+)\)} $log_data -> tohost_val
        regexp {Total cycles\s+=\s+(\d+)} $log_data -> cycles
        regexp {Instructions\s+=\s+(\d+)} $log_data -> insns

        if {$cycles ne "" && $insns ne "" && $cycles > 0} {
            set ipc [format "%.3f" [expr {double($insns) / $cycles}]]
        }

        if {$tohost_val eq "0"} {
            puts [format "PASS  (%s cyc, IPC=%s)" $cycles $ipc]
            incr PASS
        } elseif {$tohost_val ne ""} {
            puts [format "FAIL  (code=%s, %s cyc, IPC=%s)" $tohost_val $cycles $ipc]
            incr FAIL
            lappend FAIL_LIST "${test_name}(code=${tohost_val})"
        } else {
            if {[regexp {TOHOST: write detected} $log_data]} {
                puts [format "PASS  (%s cyc, IPC=%s)" $cycles $ipc]
                incr PASS
            } else {
                puts [format "FAIL  (no tohost, %s cyc, IPC=%s)" $cycles $ipc]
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
