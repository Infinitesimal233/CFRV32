# Batch run 6 failing tests in one Vivado session
set src_dir "../source"
set tb_dir  "."

# ---- Step 1: Compile once ----
file delete -force xsim.dir
puts "=== Compiling all sources (xvlog)... ==="
if {[catch {exec xvlog -sv \
    ${src_dir}/cfrv32_core.v \
    ${src_dir}/cfrv32_csr.v \
    ${src_dir}/id_ex.v \
    ${src_dir}/if_id.v \
    ${src_dir}/ex_mem.v \
    ${src_dir}/mem_wb.v \
    ${src_dir}/decoder.v \
    ${src_dir}/regfile.v \
    ${src_dir}/imm_gen.v \
    ${src_dir}/alu.v \
    ${src_dir}/branch_comp.v \
    ${src_dir}/forward_mux.v \
    ${src_dir}/forward_unit.v \
    ${src_dir}/hazard_detect.v \
    ${src_dir}/interrupt_ctrl.v \
    ${src_dir}/mem_handler.v \
    ${src_dir}/pc_reg.v \
    ${src_dir}/bus_mux.v \
    ${src_dir}/ahb_master.v \
    tb_cfrv32_core.sv} err]} {
    puts "XVLOG ERROR: $err"
    quit
}
puts "=== Compilation OK ==="

# ---- Test definitions: {code_path data_path test_name} ----
set tests [list \
    [list "../riscv_tests/test4/T4code.txt"           "../riscv_tests/test4/T4data.txt"           "test4"] \
    [list "_diag_ld_code.txt"                         "_diag_ld_data.txt"                         "diag_ld"] \
    [list "_diag_swlw_code.txt"                       "_empty_data.txt"                           "diag_swlw"] \
    [list "../riscv_tests/official/illegal_code.txt"  "../riscv_tests/official/illegal_data.txt"  "illegal"] \
    [list "../riscv_tests/official/scall_code.txt"    "../riscv_tests/official/scall_data.txt"    "scall"] \
    [list "../riscv_tests/official/csr_test_code.txt" "../riscv_tests/official/csr_test_data.txt" "csr_test"] \
]

set total [llength $tests]
set pass_count 0
set fail_count 0

for {set i 0} {$i < $total} {incr i} {
    set test_entry [lindex $tests $i]
    set code_hex  [lindex $test_entry 0]
    set data_hex  [lindex $test_entry 1]
    set tname     [lindex $test_entry 2]

    puts ""
    puts "============================================================"
    puts "  TEST \[[expr {$i+1}]/$total\]: $tname"
    puts "  CODE: $code_hex"
    puts "  DATA: $data_hex"
    puts "============================================================"

    # Elaborate
    if {[catch {exec xelab tb_cfrv32_core \
        -generic_top "CODE_HEX=${code_hex}" \
        -generic_top "DATA_HEX=${data_hex}" \
        --timescale 1ns/1ps} err]} {
        puts "XELAB ERROR for $tname: $err"
        incr fail_count
        continue
    }

    # Simulate
    set sim_start [clock seconds]
    catch {exec xsim tb_cfrv32_core --runall} sim_out
    set sim_elapsed [expr {[clock seconds] - $sim_start}]

    # Parse result
    set tohost_val -1
    set tohost_line ""
    set deadlock 0
    set timeout 0
    set insn_count 0
    set final_pc ""
    set pc_stuck 0

    foreach line [split $sim_out "\n"] {
        if {[regexp {TOHOST:.*value\s*=\s*(0x[0-9a-fA-F]+)} $line -> val]} {
            set tohost_val $val
            set tohost_line $line
        }
        if {[regexp {TOHOST:.*TEST (PASSED|FAILED)} $line]} {
            # captured
        }
        if {[regexp {DEADLOCK detected} $line]} {
            set deadlock 1
        }
        if {[regexp {TIMEOUT reached} $line]} {
            set timeout 1
        }
        if {[regexp {Instructions\s*=\s*(\d+)} $line -> n]} {
            set insn_count $n
        }
        if {[regexp {Final PC\s*=\s*(0x[0-9a-fA-F]+)} $line -> pc]} {
            set final_pc $pc
        }
        if {[regexp {stuck for (\d+) cycles} $line -> n]} {
            set pc_stuck $n
        }
        # Show key events
        if {[regexp {INT_CTRL|CSR_EXC|MRET_STALL|TOHOST|PC_X|DEADLOCK|PASSED|FAILED|ECALL|ILLEGAL} $line]} {
            puts "  $line"
        }
    }

    puts ""
    puts "  [clock format [clock seconds] -format "%H:%M:%S"] sim_time=${sim_elapsed}s"

    # Verdict
    if {$tohost_val == "0x00000000"} then {
        puts "  *** PASS *** (tohost=0, insns=$insn_count)"
        incr pass_count
    } elseif {$tohost_val != -1} then {
        puts "  *** FAIL *** (tohost=$tohost_val, insns=$insn_count)"
        incr fail_count
    } elseif {$deadlock} then {
        puts "  *** FAIL *** (DEADLOCK at $final_pc, stuck=$pc_stuck cycles, insns=$insn_count)"
        incr fail_count
    } elseif {$timeout} then {
        puts "  *** WARN *** (TIMEOUT, insns=$insn_count, final_pc=$final_pc)"
        incr fail_count
    } else {
        puts "  *** WARN *** (no tohost, no deadlock, insns=$insn_count)"
        incr fail_count
    }
}

puts ""
puts "============================================================"
puts "  SUMMARY: $pass_count PASS, $fail_count FAIL (of $total)"
puts "============================================================"
quit
