#!/bin/bash
# =============================================================================
# Build sanity test for CFRV32
# =============================================================================

set -e

RISCV_PREFIX="../../riscv_mini_gcc/bin/riscv-none-embed"
RISCV_GCC="${RISCV_PREFIX}-gcc"
RISCV_OBJCOPY="${RISCV_PREFIX}-objcopy"
RISCV_OBJDUMP="${RISCV_PREFIX}-objdump"

CFLAGS="-march=rv32i -mabi=ilp32 -nostartfiles -nodefaultlibs -O2 -Wall"
LDFLAGS="-T link.lds -Wl,--gc-sections"

echo "=== Building CFRV32 Sanity Test ==="

# 1. Compile and link
echo "[1/4] Compiling rv32i_sanity.S..."
${RISCV_GCC} ${CFLAGS} ${LDFLAGS} rv32i_sanity.S -o sanity.elf

# 2. Generate disassembly
echo "[2/4] Generating disassembly..."
${RISCV_OBJDUMP} -D sanity.elf > sanity.dump

# 3. Extract .text section → hex text
echo "[3/4] Extracting code hex..."
${RISCV_OBJCOPY} -j .text -O binary sanity.elf sanity_text.bin
perl -e '
open(my $fh, "<:raw", "sanity_text.bin") or die;
my $data; read($fh, $data, -s $fh);
close($fh);
open(my $out, ">", "sanity_code.txt") or die;
my $n = 0;
for (my $i = 0; $i < length($data); $i += 4) {
    my $word = unpack("V", substr($data, $i, 4));
    printf $out "%08x\n", $word;
    $n++;
}
printf "  Code: %d bytes (%d words)\n", length($data), $n;
'

# 4. Extract .data section → hex text
echo "[4/4] Extracting data hex..."
${RISCV_OBJCOPY} -j .data -O binary sanity.elf sanity_data.bin 2>/dev/null || touch sanity_data.bin
if [ -s sanity_data.bin ]; then
    perl -e '
open(my $fh, "<:raw", "sanity_data.bin") or die;
my $data; read($fh, $data, -s $fh);
close($fh);
open(my $out, ">", "sanity_data.txt") or die;
my $n = 0;
for (my $i = 0; $i < length($data); $i += 4) {
    my $word = unpack("V", substr($data, $i, 4));
    printf $out "%08x\n", $word;
    $n++;
}
printf "  Data: %d bytes (%d words)\n", length($data), $n;
'
else
    echo "  Data: (none)"
    echo "" > sanity_data.txt
fi

# Clean up temp
rm -f sanity_text.bin sanity_data.bin

echo ""
echo "=== Build complete ==="
echo "  sanity.elf     — ELF executable"
echo "  sanity.dump    — Disassembly (for debug)"
echo "  sanity_code.txt — Code hex (load to IRAM)"
echo "  sanity_data.txt — Data hex (load to DRAM)"
