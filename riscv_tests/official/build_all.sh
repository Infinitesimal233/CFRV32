#!/bin/bash
# =============================================================================
# Build official riscv-tests for CFRV32
# Usage: ./build_all.sh           # build all tests
#        ./build_all.sh add sub   # build specific tests
# =============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RISCV_TESTS="$(cd "$SCRIPT_DIR/../../riscv-tests" && pwd)"
RISCV_GCC="${SCRIPT_DIR}/../../riscv_mini_gcc/bin/riscv-none-embed-gcc"
RISCV_OBJCOPY="${SCRIPT_DIR}/../../riscv_mini_gcc/bin/riscv-none-embed-objcopy"

# Include paths
INC_CFRV32="-I${SCRIPT_DIR}"
INC_TEST_MACROS="-I${RISCV_TESTS}/isa/macros/scalar"
INC_ENV="-I${RISCV_TESTS}/env"

CFLAGS="-march=rv32i -mabi=ilp32 -nostartfiles -nodefaultlibs -O2 -Wall"
LDFLAGS="-T ${SCRIPT_DIR}/link.lds -Wl,--gc-sections"

# Test list — all rv32ui individual instruction tests
ALL_TESTS="simple add addi and andi auipc beq bge bgeu blt bltu bne \
           jal jalr lb lbu lh lhu lui lw or ori sb sh sll slli \
           slt slti sltiu sltu sra srai srl srli sub sw xor xori"

# Combined tests (need ld_st / st_ld for bypass tests)
# ld_st st_ld ma_data fence_i — excluded for now

if [ $# -gt 0 ]; then
    TESTS="$@"
else
    TESTS="$ALL_TESTS"
fi

echo "=== Building official riscv-tests for CFRV32 ==="
echo "CFRV32 include:  ${INC_CFRV32}"
echo "Test macros:     ${INC_TEST_MACROS}"
echo ""

PASS=0
FAIL=0

for t in $TESTS; do
    src="${RISCV_TESTS}/isa/rv32ui/${t}.S"
    if [ ! -f "$src" ]; then
        echo "[SKIP] ${t} — source not found at ${src}"
        continue
    fi

    printf "  %-10s ... " "${t}"

    # Compile
    if ${RISCV_GCC} ${CFLAGS} ${INC_CFRV32} ${INC_TEST_MACROS} ${INC_ENV} ${LDFLAGS} \
        "${src}" -o "${SCRIPT_DIR}/${t}.elf" 2>&1; then

        # Extract .text → code hex
        ${RISCV_OBJCOPY} -j .text -O binary "${SCRIPT_DIR}/${t}.elf" \
            "${SCRIPT_DIR}/${t}_text.bin" 2>/dev/null
        perl -e '
            open(my $fh, "<:raw", "'"${SCRIPT_DIR}/${t}_text.bin"'") or die;
            my $data; read($fh, $data, -s $fh);
            close($fh);
            open(my $out, ">", "'"${SCRIPT_DIR}/${t}_code.txt"'") or die;
            for (my $i = 0; $i < length($data); $i += 4) {
                my $word = unpack("V", substr($data, $i, 4));
                printf $out "%08x\n", $word;
            }
        '

        # Extract .data → data hex
        ${RISCV_OBJCOPY} -j .data -O binary "${SCRIPT_DIR}/${t}.elf" \
            "${SCRIPT_DIR}/${t}_data.bin" 2>/dev/null || touch "${SCRIPT_DIR}/${t}_data.bin"
        if [ -s "${SCRIPT_DIR}/${t}_data.bin" ]; then
            perl -e '
                open(my $fh, "<:raw", "'"${SCRIPT_DIR}/${t}_data.bin"'") or die;
                my $data; read($fh, $data, -s $fh);
                close($fh);
                open(my $out, ">", "'"${SCRIPT_DIR}/${t}_data.txt"'") or die;
                for (my $i = 0; $i < length($data); $i += 4) {
                    my $word = unpack("V", substr($data, $i, 4));
                    printf $out "%08x\n", $word;
                }
            '
        else
            echo "" > "${SCRIPT_DIR}/${t}_data.txt"
        fi

        # Cleanup
        rm -f "${SCRIPT_DIR}/${t}_text.bin" "${SCRIPT_DIR}/${t}_data.bin"

        # Count test cases (each TEST_* macro becomes a test_NNN label)
        cases=$(grep -c 'TEST_RR_OP\|TEST_IMM_OP\|TEST_LD_OP\|TEST_ST_OP\|TEST_BR2_OP\|TEST_JR_SRC1\|TEST_JALR_SRC1\|#test_' \
                "${SCRIPT_DIR}/${t}.elf" 2>/dev/null || echo 0)
        echo "OK"
        PASS=$((PASS + 1))
    else
        echo "BUILD FAILED"
        FAIL=$((FAIL + 1))
    fi
done

echo ""
echo "=== Build complete: ${PASS} passed, ${FAIL} failed ==="
