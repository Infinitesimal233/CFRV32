set script_dir [file dirname [info script]]
set base_dir   [file normalize "${script_dir}/../.."]
set tb_dir     "${base_dir}/testbench"
set src_dir    "${base_dir}/source"

set tests {simple add sub sll srli srai slt slti sltu andi ori xori lui auipc lw sw lb lh sb sh jal jalr beq bne blt bge bltu bgeu csr scall}

cd $tb_dir

file delete -force xsim.dir
if {[catch {exec xvlog --sv {*}[glob ${src_dir}/*.v] tb_cfrv32_core.sv} result]} {
    puts "XVLOG ERR: $result"
    quit
}

set PASS 0
set FAIL 0
set FAIL_LIST {}

puts "============================================================"
puts " Post-Optimization Test Suite"
puts " [llength $tests] tests"
puts "============================================================"

foreach test_name $tests {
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

    set tohost_val ""
    regexp {TOHOST: value = 0x[0-9a-fA-F]+ \((-?\d+)\)} $sim_out -> tohost_val

    if {$tohost_val eq "0"} {
        puts "PASS"
        incr PASS
    } elseif {$tohost_val ne ""} {
        puts [format "FAIL (code=%s)" $tohost_val]
        incr FAIL
        lappend FAIL_LIST "${test_name}(code=${tohost_val})"
    } else {
        if {[regexp {TEST PASSED} $sim_out]} {
            puts "PASS"
            incr PASS
        } elseif {[regexp {TOHOST: write detected} $sim_out]} {
            puts "PASS"
            incr PASS
        } else {
            puts "FAIL (no tohost)"
            incr FAIL
            lappend FAIL_LIST $test_name
        }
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
