#!/bin/bash
set -e
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
RISCV_PREFIX="${SCRIPT_DIR}/../../../riscv_mini_gcc/bin/riscv-none-embed"
RISCV_GCC="${RISCV_PREFIX}-gcc"
RISCV_OBJCOPY="${RISCV_PREFIX}-objcopy"
RISCV_OBJDUMP="${RISCV_PREFIX}-objdump"
CFLAGS="-march=rv32i -mabi=ilp32 -nostartfiles -nodefaultlibs -O2 -Wall"
LDFLAGS="-T ${SCRIPT_DIR}/link_test.lds -Wl,--gc-sections"
TEST_DIR="${SCRIPT_DIR}/../min_lh"

mkdir -p "${TEST_DIR}"

echo "=== Building min_lh ==="
${RISCV_GCC} ${CFLAGS} ${LDFLAGS} "${SCRIPT_DIR}/min_lh_test.s" -o "${TEST_DIR}/min_lh.elf"
${RISCV_OBJDUMP} -D "${TEST_DIR}/min_lh.elf" > "${TEST_DIR}/min_lh.dump"
${RISCV_OBJCOPY} -j .text -O binary "${TEST_DIR}/min_lh.elf" "${TEST_DIR}/min_lh_code.bin"
${RISCV_OBJCOPY} -j .rodata -j .data -O binary "${TEST_DIR}/min_lh.elf" "${TEST_DIR}/min_lh_data.bin" || true

# Code hex
perl -e '
    open(my $fh, "<:raw", "'"${TEST_DIR}/min_lh_code.bin"'") or die;
    my $data; read($fh, $data, -s $fh); close($fh);
    open(my $out, ">", "'"${TEST_DIR}/min_lh_code.txt"'") or die;
    for (my $j = 0; $j < length($data); $j += 4) {
        last if $j + 4 > length($data);
        printf $out "%08x\n", unpack("V", substr($data, $j, 4));
    }
    printf "  Code: %d bytes (%d words)\n", length($data), length($data)/4;
'

# Data hex (if any)
if [ -s "${TEST_DIR}/min_lh_data.bin" ]; then
    perl -e '
        open(my $fh, "<:raw", "'"${TEST_DIR}/min_lh_data.bin"'") or die;
        my $data; read($fh, $data, -s $fh); close($fh);
        open(my $out, ">", "'"${TEST_DIR}/min_lh_data.txt"'") or die;
        for (my $j = 0; $j < length($data); $j += 4) {
            last if $j + 4 > length($data);
            printf $out "%08x\n", unpack("V", substr($data, $j, 4));
        }
        printf "  Data: %d bytes (%d words)\n", length($data), length($data)/4;
    '
else
    echo "  Data: (none)"
    echo "" > "${TEST_DIR}/min_lh_data.txt"
fi

# But we need test data at 0x4000: 0xff0000ff (same as official lh test)
echo "ff0000ff" > "${TEST_DIR}/min_lh_data.txt"
echo "  Data override: ff0000ff at DRAM[0]"

rm -f "${TEST_DIR}/min_lh_code.bin" "${TEST_DIR}/min_lh_data.bin"
echo "OK"
