#!/bin/bash
set -e
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TOOLS="/d/max_riscv/max_riscv_master/max_riscv_master/riscv_mini_gcc/bin/riscv-none-embed"
GCC="${TOOLS}-gcc"
OBJCOPY="${TOOLS}-objcopy"
OBJDUMP="${TOOLS}-objdump"
CFLAGS="-march=rv32i -mabi=ilp32 -nostartfiles -nodefaultlibs -O2 -Wall"
LDFLAGS="-T ${SCRIPT_DIR}/link_test.lds"

for i in 1 2 3 4 5 6 7 8 9 10; do
    TEST_DIR="${SCRIPT_DIR}/../test${i}"
    echo "=== Building test${i} ==="

    # Compile crt0.S + t{i}.c → ELF
    ${GCC} ${CFLAGS} ${LDFLAGS} \
        "${SCRIPT_DIR}/crt0.S" "${TEST_DIR}/t${i}.c" \
        -o "${TEST_DIR}/t${i}.elf"

    # Dump for debugging
    ${OBJDUMP} -D "${TEST_DIR}/t${i}.elf" > "${TEST_DIR}/t${i}.dump" 2>&1

    # Extract .text → code hex
    ${OBJCOPY} -j .text -O binary "${TEST_DIR}/t${i}.elf" "${TEST_DIR}/t${i}_code.bin"
    perl -e '
        open(my $fh, "<:raw", $ARGV[0]) or die;
        my $data; read($fh, $data, -s $fh); close($fh);
        open(my $out, ">", $ARGV[1]) or die;
        for (my $j=0; $j<length($data); $j+=4) {
            last if $j+4 > length($data);
            printf $out "%08x\n", unpack("V", substr($data,$j,4));
        }
        printf "  Code: %d words\n", length($data)/4;
    ' "${TEST_DIR}/t${i}_code.bin" "${TEST_DIR}/t${i}_code.txt"

    # Extract .rodata + .data → data hex
    ${OBJCOPY} -j .rodata -j .data -O binary "${TEST_DIR}/t${i}.elf" "${TEST_DIR}/t${i}_data.bin" 2>/dev/null || true

    if [ -s "${TEST_DIR}/t${i}_data.bin" ]; then
        RODATA_LMA=$(${OBJDUMP} -h "${TEST_DIR}/t${i}.elf" 2>/dev/null | grep '\.rodata' | awk '{print $4}')
        if [ -z "$RODATA_LMA" ]; then RODATA_LMA="0x00004000"; fi
        DRAM_BASE=$((16#00004000))
        SKIP=$((16#$RODATA_LMA - DRAM_BASE))

        perl -e '
            open(my $fh, "<:raw", $ARGV[0]) or die;
            my $data; read($fh, $data, -s $fh); close($fh);
            open(my $out, ">", $ARGV[1]) or die;
            my $skip = $ARGV[2];
            for (my $j=$skip; $j<length($data); $j+=4) {
                last if $j+4 > length($data);
                printf $out "%08x\n", unpack("V", substr($data,$j,4));
            }
            printf "  Data: %d words (skip=%d)\n", (length($data)-$skip)/4, $skip;
        ' "${TEST_DIR}/t${i}_data.bin" "${TEST_DIR}/t${i}_data.txt" "${SKIP}"
    else
        echo "" > "${TEST_DIR}/t${i}_data.txt"
        echo "  Data: (none)"
    fi

    rm -f "${TEST_DIR}/t${i}_code.bin" "${TEST_DIR}/t${i}_data.bin"
    echo "  OK"
    echo ""
done

echo "=== All 10 tests rebuilt ==="
