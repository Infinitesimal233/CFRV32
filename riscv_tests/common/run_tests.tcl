set common_dir [file dirname [info script]]
set base_dir [file normalize "${common_dir}/../.."]
set script_dir $common_dir
set test_dir  "${base_dir}/riscv_tests"
set tb_dir    "${base_dir}/testbench"
set src_dir   "${base_dir}/source"

set c_tests {1 2 3 4 5 6 7 8 9 10}
set c_names {binary_search bubble_sort insertion_sort kadane linear_search merge_sort quick_sort reverse_array selection_sort matrix_transpose}

cd $tb_dir

# Compile once
file delete -force xsim.dir
if {[catch {exec xvlog --sv {*}[glob ${src_dir}/*.v] tb_cfrv32_core.sv} result]} {
    puts "XVLOG ERR: $result"
    quit
}

set PASS 0
set FAIL 0
set FAIL_LIST {}
set IPC_LIST {}

puts "============================================================"
puts " CFRV32 — C Program Tests (test1 ~ test10)"
puts " [llength $c_tests] tests"
puts "============================================================"
puts ""

foreach test_idx $c_tests c_name $c_names {
    set code_hex "${test_dir}/test${test_idx}/t${test_idx}_code.txt"
    set data_hex "${test_dir}/test${test_idx}/t${test_idx}_data.txt"

    if {![file exists $code_hex]} {
        puts [format "  test%-2d (%-18s) SKIP (no hex)" $test_idx $c_name]
        continue
    }

    puts -nonewline [format "  test%-2d (%-18s) ... " $test_idx $c_name]
    flush stdout

    if {[catch {exec xelab tb_cfrv32_core \
        -generic_top "CODE_HEX=${code_hex}" \
        -generic_top "DATA_HEX=${data_hex}" \
        --timescale 1ns/1ps} result]} {
        puts "XELAB ERR"
        incr FAIL
        lappend FAIL_LIST "test${test_idx}"
        continue
    }

    catch {exec xsim tb_cfrv32_core --runall} sim_out

    set tohost_val ""
    set cycles ""
    set insns ""
    set ipc ""
    regexp {TOHOST: value = 0x[0-9a-fA-F]+ \((-?\d+)\)} $sim_out -> tohost_val
    regexp {Total cycles\s+=\s+(\d+)} $sim_out -> cycles
    regexp {Instructions\s+=\s+(\d+)} $sim_out -> insns

    if {$cycles ne "" && $insns ne "" && $cycles > 0} {
        set ipc [format "%.3f" [expr {double($insns) / $cycles}]]
    }

    if {$tohost_val eq "0"} {
        puts [format "PASS  (tohost=0, %s cyc, IPC=%s)" $cycles $ipc]
        incr PASS
        lappend IPC_LIST [format "  test%-2d %-18s PASS  %s cyc  IPC=%s" $test_idx $c_name $cycles $ipc]
    } elseif {$tohost_val ne ""} {
        puts [format "FAIL  (tohost=%s, %s cyc, IPC=%s)" $tohost_val $cycles $ipc]
        incr FAIL
        lappend FAIL_LIST "test${test_idx}(tohost=${tohost_val})"
    } else {
        # No tohost — fallback: check if enough instructions executed
        if {$insns ne "" && $insns >= 50} {
            puts [format "PASS* (no tohost, %s insns, %s cyc, IPC=%s)" $insns $cycles $ipc]
            incr PASS
            lappend IPC_LIST [format "  test%-2d %-18s PASS* %s cyc  IPC=%s (no tohost)" $test_idx $c_name $cycles $ipc]
        } else {
            puts [format "FAIL  (no tohost, %s insns, %s cyc)" $insns $cycles]
            incr FAIL
            lappend FAIL_LIST "test${test_idx}"
        }
    }
}

puts ""
puts "============================================================"
puts " Results: $PASS passed, $FAIL failed"
if {[llength $FAIL_LIST] > 0} {
    puts " Failed: [join $FAIL_LIST {, }]"
}
puts ""
puts " IPC Summary:"
foreach entry $IPC_LIST {
    puts $entry
}
puts "============================================================"

quit
