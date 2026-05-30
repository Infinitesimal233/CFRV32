set script_dir [file dirname [info script]]
set base_dir   [file normalize "${script_dir}/../.."]
set tb_dir     "${base_dir}/testbench"

set mi_tests {zicntr csr scall mcsr illegal}

cd $tb_dir

set src_dir "${base_dir}/source"

# Compile once
file delete -force xsim.dir
if {[catch {exec xvlog --sv {*}[glob ${src_dir}/*.v] tb_cfrv32_core.sv} result]} {
    puts "XVLOG ERR: $result"
    quit
}

set PASS 0
set FAIL 0

puts "============================================================"
puts " CFRV32 — rv32mi Test Suite"
puts " [llength $mi_tests] tests"
puts "============================================================"
puts ""

foreach test_name $mi_tests {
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
        continue
    }

    catch {exec xsim tb_cfrv32_core --runall} sim_out

    if {[regexp {TOHOST: value = 0x[0-9a-fA-F]+ \((-?\d+)\)} $sim_out -> tohost_val]} {
        if {$tohost_val eq "0"} {
            regexp {Total cycles\s+=\s+(\d+)} $sim_out -> cycles
            regexp {Instructions\s+=\s+(\d+)} $sim_out -> insns
            set ipc ""
            if {$cycles ne "" && $insns ne "" && $cycles > 0} {
                set ipc [format "%.3f" [expr {double($insns) / $cycles}]]
            }
            puts [format "PASS  (%s cyc, IPC=%s)" $cycles $ipc]
            incr PASS
        } else {
            puts [format "FAIL  (code=%s)" $tohost_val]
            incr FAIL
        }
    } elseif {[regexp {TEST PASSED} $sim_out]} {
        regexp {Total cycles\s+=\s+(\d+)} $sim_out -> cycles
        regexp {Instructions\s+=\s+(\d+)} $sim_out -> insns
        set ipc ""
        if {$cycles ne "" && $insns ne "" && $cycles > 0} {
            set ipc [format "%.3f" [expr {double($insns) / $cycles}]]
        }
        puts [format "PASS  (%s cyc, IPC=%s)" $cycles $ipc]
        incr PASS
    } elseif {[regexp {TOHOST: write detected} $sim_out]} {
        regexp {Total cycles\s+=\s+(\d+)} $sim_out -> cycles
        regexp {Instructions\s+=\s+(\d+)} $sim_out -> insns
        set ipc ""
        if {$cycles ne "" && $insns ne "" && $cycles > 0} {
            set ipc [format "%.3f" [expr {double($insns) / $cycles}]]
        }
        puts [format "PASS  (%s cyc, IPC=%s)" $cycles $ipc]
        incr PASS
    } else {
        regexp {Total cycles\s+=\s+(\d+)} $sim_out -> cycles
        regexp {Instructions\s+=\s+(\d+)} $sim_out -> insns
        puts [format "FAIL  (no tohost, %s cyc, %s insns)" $cycles $insns]
        incr FAIL
    }
}

puts ""
puts "============================================================"
puts " Results: $PASS passed, $FAIL failed"
puts "============================================================"

quit
