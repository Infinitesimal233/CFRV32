#!/bin/bash
# =============================================================================
# Build rv32mi (machine-mode privileged) tests for CFRV32
# =============================================================================
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RISCV_TESTS="$(cd "$SCRIPT_DIR/../../riscv-tests" && pwd)"
RISCV_GCC="${SCRIPT_DIR}/../../riscv_mini_gcc/bin/riscv-none-embed-gcc"
RISCV_OBJCOPY="${SCRIPT_DIR}/../../riscv_mini_gcc/bin/riscv-none-embed-objcopy"

INC_CFRV32="-I${SCRIPT_DIR}"
INC_TEST_MACROS="-I${RISCV_TESTS}/isa/macros/scalar"
INC_ENV="-I${RISCV_TESTS}/env"

CFLAGS="-march=rv32i -mabi=ilp32 -nostartfiles -nodefaultlibs -O2 -Wall"
LDFLAGS="-T ${SCRIPT_DIR}/link.lds -Wl,--gc-sections"

TESTS="csr scall illegal breakpoint mcsr zicntr"

echo "=== Building rv32mi privileged tests for CFRV32 ==="
echo "CFRV32 include:  ${INC_CFRV32}"
echo "Test macros:     ${INC_TEST_MACROS}"
echo ""

PASS=0
FAIL=0

for t in $TESTS; do
    # rv32mi sources redirect to rv64si or rv64mi
    src="${RISCV_TESTS}/isa/rv32mi/${t}.S"
    if [ ! -f "$src" ]; then
        echo "[SKIP] ${t} — source not found"
        continue
    fi

    printf "  %-12s ... " "${t}"

    if ${RISCV_GCC} ${CFLAGS} ${INC_CFRV32} ${INC_TEST_MACROS} ${INC_ENV} ${LDFLAGS} \
        "${src}" -o "${SCRIPT_DIR}/${t}.elf" 2>&1; then

        # Extract .text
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

        # Extract .data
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

        rm -f "${SCRIPT_DIR}/${t}_text.bin" "${SCRIPT_DIR}/${t}_data.bin"
        echo "OK"
        PASS=$((PASS + 1))
    else
        echo "BUILD FAILED"
        FAIL=$((FAIL + 1))
    fi
done

echo ""
echo "=== Build complete: ${PASS} passed, ${FAIL} failed ==="
