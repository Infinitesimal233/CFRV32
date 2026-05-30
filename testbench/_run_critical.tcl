# Run all previously-failing tests to verify fixes
set src_dir "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/source"
set tb_dir  "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/testbench"
set off_dir "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official"
set test4_code "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/test4/t4_code.txt"
set test4_data "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/test4/t4_data.txt"

cd $tb_dir
file delete -force xsim.dir

puts "=== Compiling (one-time)... ==="
if {[catch {exec xvlog --sv {*}[glob ${src_dir}/*.v] tb_cfrv32_core.sv} result]} {
    puts "XVLOG ERR: $result"
    quit
}

set PASS 0
set FAIL 0
set FAIL_LIST {}

# Test definitions: {name code_hex data_hex}
set TESTS {
    {diag_ld     "_diag_ld_code.txt"     "_diag_ld_data.txt"}
    {diag_swlw   "_diag_swlw_code.txt"   "_diag_swlw_data.txt"}
    {diag_jal    "_diag_jal_code.txt"    "_empty_data.txt"}
    {diag_jr_t0  "_diag_jr_t0_code.txt"  "_empty_data.txt"}
    {diag_sep    "_diag_sep_code.txt"    "_empty_data.txt"}
    {diag_stack  "_diag_stack_code.txt"  "_empty_data.txt"}
    {diag_sw     "_diag_sw_code.txt"     "_empty_data.txt"}
    {csr_test    "${off_dir}/csr_test_code.txt"  "${off_dir}/csr_test_data.txt"}
    {illegal     "${off_dir}/illegal_code.txt"   "${off_dir}/illegal_data.txt"}
    {scall       "${off_dir}/scall_code.txt"     "${off_dir}/scall_data.txt"}
    {ecall_mini  "${off_dir}/ecall_mini_code.txt" "${off_dir}/ecall_mini_data.txt"}
    {test4       $test4_code             $test4_data}
}

puts "=== Running [llength $TESTS] tests... ===\n"

foreach {name code data} $TESTS {
    puts -nonewline [format "  %-12s ... " $name]
    flush stdout

    if {[catch {exec xelab tb_cfrv32_core \
        -generic_top "CODE_HEX=${code}" \
        -generic_top "DATA_HEX=${data}" \
        --timescale 1ns/1ps} result]} {
        puts "XELAB ERR"
        incr FAIL
        lappend FAIL_LIST "${name}(elab)"
        continue
    }

    catch {exec xsim tb_cfrv32_core --runall} sim_out

    set tohost_val ""
    set cycles ""
    set insns ""
    regexp {TOHOST: value = 0x[0-9a-fA-F]+ \((-?\d+)\)} $sim_out -> tohost_val
    regexp {Total cycles\s+=\s+(\d+)} $sim_out -> cycles
    regexp {Instructions\s+=\s+(\d+)} $sim_out -> insns

    if {$tohost_val eq "0"} {
        puts [format "PASS  (%s cyc, %s insns)" $cycles $insns]
        incr PASS
    } elseif {$tohost_val ne ""} {
        puts [format "FAIL  (tohost=%s, %s cyc)" $tohost_val $cycles]
        incr FAIL
        lappend FAIL_LIST "${name}(code=${tohost_val})"
    } else {
        if {[regexp {TOHOST: write detected} $sim_out]} {
            puts [format "PASS  (%s cyc, %s insns)" $cycles $insns]
            incr PASS
        } else {
            puts [format "TIMEOUT/FAIL  (no tohost, %s cyc)" $cycles]
            incr FAIL
            lappend FAIL_LIST "${name}(timeout)"
        }
    }
}

puts "\n============================================================"
puts " Results: $PASS passed, $FAIL failed"
if {[llength $FAIL_LIST] > 0} {
    puts " Failed: [join $FAIL_LIST {, }]"
}
puts "============================================================"
quit
