# Full test suite — compile once, run all tests, measure IPC
set src_dir "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/source"
set tb_dir  "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/testbench"
set off_dir "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/official"

cd $tb_dir

# ---------- compile once ----------
file delete -force xsim.dir
puts "=== Compiling all sources (debug-free)... ==="
if {[catch {exec xvlog --sv {*}[glob ${src_dir}/*.v] tb_cfrv32_core.sv} result]} {
    puts "XVLOG ERROR: $result"
    quit
}
puts "=== Compile OK ===\n"

# ---------- test list ----------
set ui_tests {simple add addi and andi auipc beq bge bgeu blt bltu bne \
              jal jalr lb lbu lh lhu lui lw or ori sb sh sll slli \
              slt slti sltiu sltu sra srai srl srli sub sw xor xori}
set mi_tests {csr scall illegal mcsr zicntr}
set custom_tests {csr_test ecall_mini}
set diag_tests {diag_ld diag_swlw diag_jal diag_jr_t0 diag_sep diag_stack diag_sw}

set PASS 0; set FAIL 0; set FAIL_LIST {}
set IPC_LIST {}

# ---------- helper ----------
proc run_one_test {name code data} {
    upvar PASS PASS FAIL FAIL FAIL_LIST FAIL_LIST IPC_LIST IPC_LIST
    puts -nonewline [format "  %-14s ... " $name]; flush stdout

    if {[catch {exec xelab tb_cfrv32_core \
        -generic_top "CODE_HEX=${code}" \
        -generic_top "DATA_HEX=${data}" \
        --timescale 1ns/1ps} result]} {
        puts "XELAB ERR"
        incr FAIL; lappend FAIL_LIST "${name}(elab)"
        return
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
    } else {
        set ipc "N/A"
    }

    if {$tohost_val eq "0"} {
        puts [format "PASS  IPC=%s  (%s cyc, %s insns)" $ipc $cycles $insns]
        incr PASS
        lappend IPC_LIST [format "  %-14s PASS  IPC=%s  (%s cyc, %s insns)" $name $ipc $cycles $insns]
        return
    }

    if {[regexp {TOHOST: write detected} $sim_out]} {
        puts [format "PASS  IPC=%s  (%s cyc, %s insns)" $ipc $cycles $insns]
        incr PASS
        lappend IPC_LIST [format "  %-14s PASS  IPC=%s  (%s cyc, %s insns)" $name $ipc $cycles $insns]
        return
    }

    if {$tohost_val ne ""} {
        puts [format "FAIL  (tohost=%s, %s cyc)" $tohost_val $cycles]
        incr FAIL; lappend FAIL_LIST "${name}(code=${tohost_val})"
        return
    }

    puts [format "NO_TOHOST  (%s cyc)" $cycles]
    incr FAIL; lappend FAIL_LIST "${name}(no_tohost)"
}

set total_start [clock seconds]

# ---------- diag ----------
puts "--- DIAG tests ---"
foreach t $diag_tests {
    set code "${tb_dir}/_${t}_code.txt"
    set data "${tb_dir}/_${t}_data.txt"
    if {![file exists $data] || [file size $data] < 4} {
        set data "${tb_dir}/_empty_data.txt"
    }
    run_one_test $t $code $data
}

# ---------- rv32ui ----------
puts "\n--- RV32UI tests ---"
foreach t $ui_tests {
    set code "${off_dir}/${t}_code.txt"
    set data "${off_dir}/${t}_data.txt"
    run_one_test $t $code $data
}

# ---------- rv32mi ----------
puts "\n--- RV32MI tests ---"
foreach t $mi_tests {
    set code "${off_dir}/${t}_code.txt"
    set data "${off_dir}/${t}_data.txt"
    run_one_test $t $code $data
}

# ---------- custom ----------
puts "\n--- Custom tests ---"
foreach t $custom_tests {
    set code "${off_dir}/${t}_code.txt"
    set data "${off_dir}/${t}_data.txt"
    run_one_test $t $code $data
}

# ---------- test1~10 ----------
puts "\n--- Test1~10 (C programs) ---"
for {set i 1} {$i <= 10} {incr i} {
    set code "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/test${i}/t${i}_code.txt"
    set data "d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests/test${i}/t${i}_data.txt"
    run_one_test "test${i}" $code $data
}

set total_elapsed [expr {[clock seconds] - $total_start}]

# ---------- summary ----------
puts "\n============================================================"
puts " FINAL: $PASS passed, $FAIL failed  (${total_elapsed}s elapsed)"
if {[llength $FAIL_LIST] > 0} {
    puts " FAILED: [join $FAIL_LIST {, }]"
}
puts ""
puts " IPC Summary (sorted by IPC descending):"
puts " [string repeat - 65]"
foreach entry [lsort -decreasing -index 3 $IPC_LIST] {
    puts $entry
}
puts "============================================================"
quit
