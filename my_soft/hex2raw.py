"""
CFRV32 hex2raw — ELF to hex converter

直接从 ELF 文件解析 PT_LOAD 段，按地址自动分配到:
  code.hex — IRAM 区域 (0x00000000 - 0x00003FFF) → ROM 段
  data.hex — DRAM 区域 (0x00004000 - 0x00007FFF) → RAM 段

不再需要 objcopy 中间步骤，输出直接可用于 $readmemh。

用法:
    python hex2raw.py firmware.elf
    python hex2raw.py                 (自动找当前目录下 .elf 文件)
"""

import struct
import sys
import os

# ---- CFRV32 memory map ----
ROM_BASE = 0x00000000
ROM_SIZE = 16 * 1024    # 16 KB IRAM
RAM_BASE = 0x00004000
RAM_SIZE = 16 * 1024    # 16 KB DRAM


def _read_elf_segments(elf_path):
    """解析 32-bit little-endian ELF，返回 (rom_bytes, ram_bytes)"""
    with open(elf_path, 'rb') as f:
        elf = f.read()

    if elf[0:4] != b'\x7fELF':
        raise ValueError(f"{elf_path}: not a valid ELF file")

    if elf[4] != 1:   # 32-bit
        raise ValueError(f"{elf_path}: not a 32-bit ELF")

    # ---- 解析 ELF header ----
    e_phoff     = struct.unpack_from('<I', elf, 28)[0]
    e_phentsize = struct.unpack_from('<H', elf, 42)[0]
    e_phnum     = struct.unpack_from('<H', elf, 44)[0]

    rom = bytearray(ROM_SIZE)
    ram = bytearray(RAM_SIZE)

    # ---- 遍历 program headers ----
    for i in range(e_phnum):
        off = e_phoff + i * e_phentsize
        p_type = struct.unpack_from('<I', elf, off)[0]
        if p_type != 1:    # PT_LOAD only
            continue

        p_offset  = struct.unpack_from('<I', elf, off + 4)[0]
        p_vaddr   = struct.unpack_from('<I', elf, off + 8)[0]
        p_paddr   = struct.unpack_from('<I', elf, off + 12)[0]
        p_filesz  = struct.unpack_from('<I', elf, off + 16)[0]
        p_memsz   = struct.unpack_from('<I', elf, off + 20)[0]

        # 确定目标内存区域
        if ROM_BASE <= p_vaddr < ROM_BASE + ROM_SIZE:
            mem  = rom
            base = ROM_BASE
            name = "ROM"
        elif RAM_BASE <= p_vaddr < RAM_BASE + RAM_SIZE:
            mem  = ram
            base = RAM_BASE
            name = "RAM"
        else:
            print(f"  [skip] segment at 0x{p_vaddr:08X} — outside memory map")
            continue

        # 拷贝文件中的数据到目标地址
        dest = p_vaddr - base
        file_data = elf[p_offset:p_offset + p_filesz]
        for j, b in enumerate(file_data):
            if dest + j < len(mem):
                mem[dest + j] = b

        # .bss 清零 (p_memsz > p_filesz 的部分)
        bss_start = dest + len(file_data)
        bss_end   = min(dest + p_memsz, len(mem))
        for j in range(bss_start, bss_end):
            mem[j] = 0

        size_kb = p_memsz / 1024.0
        print(f"  [{name}] 0x{p_vaddr:08X}  size={p_memsz}B ({size_kb:.1f}KB)")

        # 如果 LMA != VMA，同时填充 LMA 所在区域 (ROM copy of .data)
        if p_paddr != p_vaddr and p_filesz > 0:
            if ROM_BASE <= p_paddr < ROM_BASE + ROM_SIZE:
                lma_dest = p_paddr - ROM_BASE
                for j, b in enumerate(file_data):
                    if lma_dest + j < len(rom):
                        rom[lma_dest + j] = b
                print(f"  [ROM(LMA)] 0x{p_paddr:08X}  size={p_filesz}B ({p_filesz/1024:.1f}KB)")

    return rom, ram


def _bytes_to_hex(mem, hex_path):
    """bytearray → 每行一个 32-bit hex word (little-endian)"""
    words = []
    for i in range(0, len(mem), 4):
        b0 = mem[i]
        b1 = mem[i+1] if i+1 < len(mem) else 0
        b2 = mem[i+2] if i+2 < len(mem) else 0
        b3 = mem[i+3] if i+3 < len(mem) else 0
        words.append(b0 | (b1 << 8) | (b2 << 16) | (b3 << 24))

    with open(hex_path, 'w', encoding='utf-8') as f:
        for w in words:
            f.write(f"{w:08X}\n")

    return len(words)


def convert(elf_path):
    print(f"\n  Parsing: {elf_path}")
    rom, ram = _read_elf_segments(elf_path)

    n_code = _bytes_to_hex(rom, 'code.hex')
    n_data = _bytes_to_hex(ram, 'data.hex')

    print(f"\n  code.hex  — {n_code} words ({n_code*4/1024:.1f}KB) → IRAM @ 0x{ROM_BASE:08X}")
    print(f"  data.hex  — {n_data} words ({n_data*4/1024:.1f}KB) → DRAM @ 0x{RAM_BASE:08X}")


def main():
    print("=" * 50)
    print(" CFRV32 hex2raw — ELF → code.hex + data.hex")
    print("=" * 50)

    if len(sys.argv) >= 2:
        convert(sys.argv[1])
    else:
        # 自动找当前目录 .elf 文件
        elfs = [f for f in os.listdir('.') if f.endswith('.elf')]
        if not elfs:
            print("\n  No .elf file found.")
            print("  Usage: python hex2raw.py firmware.elf")
        else:
            for e in elfs:
                convert(e)

    print("\n" + "=" * 50)


if __name__ == '__main__':
    main()
