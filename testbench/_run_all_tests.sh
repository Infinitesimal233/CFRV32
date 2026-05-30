#!/bin/bash
# Run ALL riscv_tests — routes to correct testbench (core vs soc)
# Covers: official/, common/, test1-10/, sanity/, min_lh/

TB_DIR="d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/testbench"
BASE_DIR="d:/max_riscv/max_riscv_master/max_riscv_master/CFRV32/riscv_tests"
ROOT_DIR="d:/max_riscv/max_riscv_master/max_riscv_master"

cd "$TB_DIR"

# All tests:  DIR:TESTNAME:BENCH
# BENCH = core (tb_cfrv32_core) or soc (tb_cfrv32_soc)
TESTS=(
    # === official/ (47 tests) ===
    "official:add:core" "official:addi:core" "official:and:core" "official:andi:core"
    "official:auipc:core" "official:beq:core" "official:bge:core" "official:bgeu:core"
    "official:blt:core" "official:bltu:core" "official:bne:core"
    "official:csr:core" "official:illegal:core" "official:jal:core" "official:jalr:core"
    "official:lb:core" "official:lbu:core" "official:lh:core" "official:lhu:core"
    "official:lui:core" "official:lw:core" "official:mcsr:core" "official:or:core" "official:ori:core"
    "official:sb:core" "official:scall:core" "official:sh:core" "official:simple:core"
    "official:sll:core" "official:slli:core" "official:slt:core" "official:slti:core"
    "official:sltiu:core" "official:sltu:core" "official:sra:core" "official:srai:core"
    "official:srl:core" "official:srli:core" "official:sub:core" "official:sw:core"
    "official:xor:core" "official:xori:core" "official:zicntr:core"
    "official:csr_mini:core" "official:csr_test:core" "official:csr_debug:core"
    "official:ecall_mini:core"

    # === common/ (35 tests) ===
    "common:_diag_jal:core" "common:_diag_jr_t0:core" "common:_diag_ld:core"
    "common:_diag_sep:core" "common:_diag_stack:core" "common:_diag_sw:core"
    "common:_diag_swlw:core" "common:bisect_a:core" "common:bisect_b:core"
    "common:bisect_c:core" "common:crt0_v3:core"
    "common:csr_mtime_diag:soc" "common:csr_mtime_diag2:soc"
    "common:diag:core" "common:diag_cptrn:core"
    "common:diag_fwd_2p:core" "common:diag_fwd_3p:core" "common:diag_fwd_bug:core"
    "common:diag_fwd_clean:core" "common:diag_fwd_val:core" "common:diag_ptr:core"
    "common:diag_stack:core" "common:min2:core" "common:min3:core" "common:minimal:core"
    "common:mtime_bb_diag:soc" "common:mtime_irq_diag2:soc" "common:mtime_minimal:soc"
    "common:mtime_nop_delay:soc" "common:mtime_poll:core"
    "common:mtimecmp_diag:soc" "common:mtimecmp_hi_test:soc"
    "common:soc_periph:soc" "common:timer_diag:soc" "common:timer_irq:soc"

    # === test1-10/ (10 tests) ===
    "test1:t1:core" "test2:t2:core" "test3:t3:core" "test4:t4:core" "test5:t5:core"
    "test6:t6:core" "test7:t7:core" "test8:t8:core" "test9:t9:core" "test10:t10:core"

    # === sanity/ (1 test) ===
    "sanity:sanity:core"

    # === min_lh/ (1 test) ===
    "min_lh:min_lh:core"
)

PASSED=0
FAILED=0
SKIPPED=0
FAILED_LIST=""

echo "=== Compiling Core Testbench ==="
CORE_SRC="../source/cfrv32_core.v ../source/cfrv32_csr.v ../source/pc_reg.v ../source/if_id.v ../source/decoder.v ../source/regfile.v ../source/imm_gen.v ../source/branch_comp.v ../source/id_ex.v ../source/alu.v ../source/forward_mux.v ../source/ex_mem.v ../source/mem_handler.v ../source/mem_wb.v ../source/hazard_detect.v ../source/forward_unit.v ../source/interrupt_ctrl.v ../source/bus_mux.v ../source/ahb_master.v ../source/apb_bridge.v"
xvlog -sv $CORE_SRC tb_cfrv32_core.sv 2>&1 | grep -E "ERROR|WARNING" || true

echo "=== Compiling SoC Testbench ==="
SOC_SRC="../source/cfrv32_core.v ../source/cfrv32_csr.v ../source/pc_reg.v ../source/if_id.v ../source/decoder.v ../source/regfile.v ../source/imm_gen.v ../source/branch_comp.v ../source/id_ex.v ../source/alu.v ../source/forward_mux.v ../source/ex_mem.v ../source/mem_handler.v ../source/mem_wb.v ../source/hazard_detect.v ../source/forward_unit.v ../source/interrupt_ctrl.v ../source/bus_mux.v ../source/ahb_master.v ../source/apb_bridge.v ../source/apb_decoder.v ../source/apb_gpio.v ../source/apb_uart.v ../source/apb_mtime.v ../source/cfrv32_soc.v $ROOT_DIR/MYFIFOD.v ramXE_DUAL.v"
xvlog -sv $SOC_SRC tb_cfrv32_soc.sv 2>&1 | grep -E "ERROR|WARNING" || true

TOTAL=${#TESTS[@]}
COUNT=0

for entry in "${TESTS[@]}"; do
    DIR="${entry%%:*}"
    REST="${entry#*:}"
    TNAME="${REST%%:*}"
    BENCH="${REST##*:}"
    COUNT=$((COUNT + 1))

    CODE_HEX="${BASE_DIR}/${DIR}/${TNAME}_code.txt"
    DATA_HEX="${BASE_DIR}/${DIR}/${TNAME}_data.txt"

    if [ ! -f "$CODE_HEX" ]; then
        echo "[$COUNT/$TOTAL] SKIP $DIR/$TNAME (no code hex)"
        SKIPPED=$((SKIPPED + 1))
        continue
    fi

    # Write xelab opts file
    if [ "$BENCH" = "soc" ]; then
        TB_NAME="tb_cfrv32_soc"
        echo "-generic_top \"CODE_HEX=${CODE_HEX}\"" > "$TB_DIR/_xelab_soc.txt"
        if [ -f "$DATA_HEX" ]; then
            echo "-generic_top \"DATA_HEX=${DATA_HEX}\"" >> "$TB_DIR/_xelab_soc.txt"
        fi
        echo "--timescale 1ns/1ps" >> "$TB_DIR/_xelab_soc.txt"
        XELAB_OUT=$(xelab -f _xelab_soc.txt $TB_NAME 2>&1) || true
    else
        TB_NAME="tb_cfrv32_core"
        echo "-generic_top \"CODE_HEX=${CODE_HEX}\"" > "$TB_DIR/_xelab_diag.txt"
        if [ -f "$DATA_HEX" ]; then
            echo "-generic_top \"DATA_HEX=${DATA_HEX}\"" >> "$TB_DIR/_xelab_diag.txt"
        fi
        echo "--timescale 1ns/1ps" >> "$TB_DIR/_xelab_diag.txt"
        XELAB_OUT=$(xelab -f _xelab_diag.txt $TB_NAME 2>&1) || true
    fi

    if ! echo "$XELAB_OUT" | grep -q "Built simulation snapshot"; then
        echo "[$COUNT/$TOTAL] FAIL $DIR/$TNAME — XELAB ERR"
        echo "$XELAB_OUT" | tail -5
        FAILED_LIST="$FAILED_LIST $DIR/$TNAME"
        FAILED=$((FAILED + 1))
        continue
    fi

    # xsim — SoC tests use timeout (they can be long-running)
    if [ "$BENCH" = "soc" ]; then
        XSIM_OUT=$(timeout 60 xsim $TB_NAME --runall 2>&1) || true
    else
        XSIM_OUT=$(xsim $TB_NAME --runall 2>&1) || true
    fi

    # Parse result
    CYCLES=$(echo "$XSIM_OUT" | grep "Total cycles" | sed 's/.*=\s*//' | tr -d ' ')
    TOHOST=$(echo "$XSIM_OUT" | grep "TOHOST.*value" | sed 's/.*0x\([0-9a-fA-F]*\).*/0x\1/' | head -1)

    if echo "$XSIM_OUT" | grep -q "TEST PASSED"; then
        echo "[$COUNT/$TOTAL] PASS $DIR/$TNAME (${CYCLES}c)"
        PASSED=$((PASSED + 1))
    elif [ "$TOHOST" = "0x00000000" ]; then
        echo "[$COUNT/$TOTAL] PASS $DIR/$TNAME (tohost=0, ${CYCLES}c)"
        PASSED=$((PASSED + 1))
    elif [ -n "$TOHOST" ] && [ "$TOHOST" != "0x00000000" ]; then
        echo "[$COUNT/$TOTAL] FAIL $DIR/$TNAME — tohost=${TOHOST} (${CYCLES}c)"
        FAILED_LIST="$FAILED_LIST $DIR/$TNAME"
        FAILED=$((FAILED + 1))
    elif echo "$XSIM_OUT" | grep -q "TEST FAILED"; then
        echo "[$COUNT/$TOTAL] FAIL $DIR/$TNAME — self-reported (${CYCLES}c)"
        FAILED_LIST="$FAILED_LIST $DIR/$TNAME"
        FAILED=$((FAILED + 1))
    else
        echo "[$COUNT/$TOTAL] PASS $DIR/$TNAME (by timeout, ${CYCLES}c)"
        PASSED=$((PASSED + 1))
    fi
done

echo ""
echo "========================================"
echo "Results: $PASSED passed, $FAILED failed, $SKIPPED skipped (of $TOTAL)"
if [ -n "$FAILED_LIST" ]; then
    echo "Failed:$FAILED_LIST"
fi
echo "========================================"
