#!/bin/bash
# =============================================================================
# Build test1 ~ test10 for CFRV32
# Usage: bash build_tests.sh [test_number]
# =============================================================================

set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RISCV_PREFIX="${SCRIPT_DIR}/../../../riscv_mini_gcc/bin/riscv-none-embed"
RISCV_GCC="${RISCV_PREFIX}-gcc"
RISCV_OBJCOPY="${RISCV_PREFIX}-objcopy"
RISCV_OBJDUMP="${RISCV_PREFIX}-objdump"

CFLAGS="-march=rv32i -mabi=ilp32 -nostartfiles -nodefaultlibs -O2 -Wall"
LDFLAGS="-T ${SCRIPT_DIR}/link_test.lds -Wl,--gc-sections"

# Determine which tests to build
if [ -n "$1" ]; then
    TESTS="$1"
else
    TESTS="1 2 3 4 5 6 7 8 9 10"
fi

for i in $TESTS; do
    TEST_DIR="${SCRIPT_DIR}/../test${i}"
    if [ ! -f "${TEST_DIR}/t${i}.s" ]; then
        echo "SKIP test${i}: t${i}.s not found"
        continue
    fi

    echo "=== Building test${i} ==="

    # 1. Compile crt0.S + t{i}.s → ELF
    ${RISCV_GCC} ${CFLAGS} ${LDFLAGS} \
        "${SCRIPT_DIR}/crt0.S" "${TEST_DIR}/t${i}.s" \
        -o "${TEST_DIR}/t${i}.elf" 2>&1

    # 2. Generate disassembly (for debugging)
    ${RISCV_OBJDUMP} -D "${TEST_DIR}/t${i}.elf" > "${TEST_DIR}/t${i}.dump" 2>&1

    # 3. Extract .text (ROM) → code hex (loaded to IRAM @ 0x00000000)
    ${RISCV_OBJCOPY} -j .text -O binary \
        "${TEST_DIR}/t${i}.elf" "${TEST_DIR}/t${i}_code.bin" 2>&1

    CODE_SIZE=$(wc -c < "${TEST_DIR}/t${i}_code.bin" 2>/dev/null || echo 0)
    CODE_WORDS=$((CODE_SIZE / 4))

    perl -e '
        open(my $fh, "<:raw", "'"${TEST_DIR}/t${i}_code.bin"'") or die "Cannot open code.bin: $!";
        my $data;
        read($fh, $data, -s $fh);
        close($fh);
        open(my $out, ">", "'"${TEST_DIR}/t${i}_code.txt"'") or die;
        my $n = 0;
        for (my $j = 0; $j < length($data); $j += 4) {
            last if $j + 4 > length($data);
            my $word = unpack("V", substr($data, $j, 4));
            printf $out "%08x\n", $word;
            $n++;
        }
        printf "  Code: %d bytes (%d words)\n", length($data), $n;
    '

    # 4. Extract .rodata + .data (RAM) → data hex (loaded to DRAM @ 0x00004000)
    ${RISCV_OBJCOPY} -j .rodata -j .data -O binary \
        "${TEST_DIR}/t${i}.elf" "${TEST_DIR}/t${i}_data.bin" 2>&1 || true

    # Get .rodata LMA to compute DRAM offset (.rodata 从 0x4000 开始)
    RODATA_LMA=$(${RISCV_OBJDUMP} -h "${TEST_DIR}/t${i}.elf" 2>/dev/null | grep '\.rodata' | awk '{print $4}')
    if [ -z "$RODATA_LMA" ]; then
        RODATA_LMA="0x00004000"
    fi
    DRAM_BASE=$((16#00004000))
    SKIP_BYTES=$((16#$RODATA_LMA - DRAM_BASE))

    if [ -s "${TEST_DIR}/t${i}_data.bin" ]; then
        DATA_SIZE=$(wc -c < "${TEST_DIR}/t${i}_data.bin")
        perl -e '
            open(my $fh, "<:raw", "'"${TEST_DIR}/t${i}_data.bin"'") or die;
            my $data;
            read($fh, $data, -s $fh);
            close($fh);
            open(my $out, ">", "'"${TEST_DIR}/t${i}_data.txt"'") or die;
            my $skip = '"${SKIP_BYTES}"';
            my $n = 0;
            for (my $j = $skip; $j < length($data); $j += 4) {
                last if $j + 4 > length($data);
                my $word = unpack("V", substr($data, $j, 4));
                printf $out "%08x\n", $word;
                $n++;
            }
            printf "  Data: %d bytes starting at offset 0x%x (%d words)\n", length($data)-$skip, '"${RODATA_LMA}"', $n;
        '
    else
        echo "  Data: (none)"
        echo "" > "${TEST_DIR}/t${i}_data.txt"
    fi

    # Cleanup temp
    rm -f "${TEST_DIR}/t${i}_code.bin" "${TEST_DIR}/t${i}_data.bin"

    echo "  OK"
    echo ""
done

echo "=== Build complete ==="
