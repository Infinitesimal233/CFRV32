set common_dir [file dirname [info script]]
set base_dir [file normalize "${common_dir}/../.."]
set tb_dir   "${base_dir}/testbench"
set src_dir  "${base_dir}/source"
set tests_dir "${base_dir}/riscv_tests"
set empty_data "${tests_dir}/common/minimal_data.txt"

# Compile once
cd ${tb_dir}
file delete -force xsim.dir
puts "========================================="
puts "  CFRV32 — Full Test Suite"
puts "========================================="
puts ""
puts "Compiling..."
if {[catch {exec xvlog --sv {*}[glob ${src_dir}/*.v] tb_cfrv32_core.sv} result]} {
    puts "xvlog: $result"
    quit
}
puts "  Compile OK"
puts ""

set PASS 0
set FAIL 0
set TOTAL 0

# ---Helper: run one test---
proc run_test {name code_hex data_hex} {
    global PASS FAIL TOTAL tb_dir
    incr TOTAL

    puts -nonewline [format "  %-30s ... " $name]
    flush stdout

    if {[catch {exec xelab tb_cfrv32_core -generic_top "CODE_HEX=${code_hex}" -generic_top "DATA_HEX=${data_hex}" --timescale 1ns/1ps} result]} {
        puts "XELAB ERR"
        incr FAIL
        return
    }

    catch {exec xsim tb_cfrv32_core --runall} sim_out

    set logfile "${tb_dir}/xsim.log"
    if {![file exists $logfile]} {
        puts "NO LOG"
        incr FAIL
        return
    }

    set f [open $logfile r]
    set log [read $f]
    close $f

    if {[string match "*TEST PASSED*" $log]} {
        puts "PASS"
        incr PASS
    } elseif {[string match "*TEST FAILED*" $log]} {
        if {[regexp {TOHOST: value = 0x[0-9a-fA-F]+ \((-?\d+)\)} $log -> code]} {
            puts "FAIL (code=$code)"
        } else {
            puts "FAIL"
        }
        incr FAIL
    } else {
        puts "UNKNOWN"
        incr FAIL
    }
}

# ================================================================
# Group 1: Official riscv-tests (44)
# ================================================================
puts "--- Official riscv-tests (44) ---"

set official_names {
    add addi and andi auipc
    beq bge bgeu blt bltu bne
    csr csr_mini csr_test
    illegal
    jal jalr
    lb lbu lh lhu lw lui
    mcsr
    or ori
    sb scall sh simple sll slli slt slti sltiu sltu
    sra srai srl srli sub sw
    xor xori
    zicntr
}

foreach test $official_names {
    set code_hex "${tests_dir}/official/${test}_code.txt"
    set data_hex "${tests_dir}/official/${test}_data.txt"
    if {![file exists $code_hex]} { puts "  ${test} -- SKIP (no code hex)"; continue }
    if {![file exists $data_hex]} { set data_hex $empty_data }
    run_test "official/${test}" $code_hex $data_hex
}

# ================================================================
# Group 2: test1-test10 C programs
# ================================================================
puts ""
puts "--- C Programs test1-test10 ---"

for {set i 1} {$i <= 10} {incr i} {
    set code_hex "${tests_dir}/test${i}/t${i}_code.txt"
    set data_hex "${tests_dir}/test${i}/t${i}_data.txt"
    if {![file exists $code_hex]} { puts "  test${i} -- SKIP (no code hex)"; continue }
    if {![file exists $data_hex]} { set data_hex $empty_data }
    run_test "test${i}" $code_hex $data_hex
}

# ================================================================
# Group 3: min_lh
# ================================================================
puts ""
puts "--- Minimal LH ---"

set code_hex "${tests_dir}/min_lh/min_lh_code.txt"
set data_hex "${tests_dir}/min_lh/min_lh_data.txt"
if {[file exists $code_hex]} {
    run_test "min_lh" $code_hex $data_hex
}

# ================================================================
# Group 4: sanity
# ================================================================
puts ""
puts "--- Sanity ---"

set code_hex "${tests_dir}/sanity/sanity_code.txt"
set data_hex "${tests_dir}/sanity/sanity_data.txt"
if {[file exists $code_hex]} {
    run_test "sanity" $code_hex $data_hex
}

# ================================================================
# Group 5: common/ diagnostic tests
#   (code files only, no data needed — use empty_data)
# ================================================================
puts ""
puts "--- common/ diagnostics ---"

# Common tests with dedicated data files
if {[file exists "${tests_dir}/common/diag_code.txt"]} {
    run_test "common/diag" \
        "${tests_dir}/common/diag_code.txt" \
        "${tests_dir}/common/diag_data.txt"
}
if {[file exists "${tests_dir}/common/minimal_code.txt"]} {
    run_test "common/minimal" \
        "${tests_dir}/common/minimal_code.txt" \
        "${tests_dir}/common/minimal_data.txt"
}

# Common tests: code only
foreach {label code_file} {
    _diag_jal      _diag_jal_code.txt
    _diag_jr_t0    _diag_jr_t0_code.txt
    _diag_ld       _diag_ld_code.txt
    _diag_sep      _diag_sep_code.txt
    _diag_stack    _diag_stack_code.txt
    _diag_sw       _diag_sw_code.txt
    _diag_swlw     _diag_swlw_code.txt
    bisect_a       bisect_a_code.txt
    bisect_b       bisect_b_code.txt
    bisect_c       bisect_c_code.txt
    crt0_v3        crt0_v3_code.txt
    diag_stack     diag_stack_code.txt
    min2           min2_code.txt
    min3           min3_code.txt
} {
    set code_hex "${tests_dir}/common/${code_file}"
    if {[file exists $code_hex]} {
        run_test "common/${label}" $code_hex $empty_data
    }
}

# ================================================================
# Final Report
# ================================================================
puts ""
puts "========================================="
puts "  RESULTS: ${PASS}/${TOTAL} passed"
if {$FAIL > 0} {
    puts "           ${FAIL} FAILED"
}
puts "========================================="
quit
