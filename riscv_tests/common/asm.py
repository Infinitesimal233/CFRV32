#!/usr/bin/env python3
"""Minimal RV32I assembler for SoC peripheral tests. Two-pass with label resolution."""
import sys

REG = {f"x{i}":i for i in range(32)}
REG.update({"zero":0,"ra":1,"sp":2,"gp":3,"tp":4,"t0":5,"t1":6,"t2":7,
            "s0":8,"s1":9,"a0":10,"a1":11,"a2":12,"a3":13,"a4":14,"a5":15,
            "s2":18,"s3":19,"s4":20,"s5":21,"s6":22,"s7":23,
            "s8":24,"s9":25,"s10":26,"s11":27,"t3":28,"t4":29,"t5":30,"t6":31})
CSR = {"mip":0x344,"mie":0x304,"mstatus":0x300,"mcause":0x342,"mepc":0x341,"mtvec":0x305}

def r(reg): return REG[reg]
def i12(v): return v & 0xFFF
def s_imm(imm): return ((imm>>5)<<25) | ((imm&0x1F)<<7)

def b_enc(imm):
    return ((imm>>12)&1)<<31 | ((imm>>5)&0x3F)<<25 | ((imm>>1)&0xF)<<8 | ((imm>>11)&1)<<7

def j_enc(imm):
    return ((imm>>20)&1)<<31 | ((imm>>1)&0x3FF)<<21 | ((imm>>11)&1)<<20 | ((imm>>12)&0xFF)<<12

def parse_int(s):
    """Parse int with auto base detection (dec or hex)."""
    return int(s, 0)

def li_enc(rd, val):
    """Encode li pseudo: if -2048..2047 → addi; else → lui [+ addi]."""
    if -2048 <= val <= 2047:
        return [i12(val)<<20 | rd<<7 | 0x13]
    upper = (val + 0x800) >> 12
    lower = val - (upper << 12)
    if lower < -2048: upper += 1; lower = val - (upper << 12)
    if lower >= 2048: upper -= 1; lower = val - (upper << 12)
    enc = [(upper & 0xFFFFF)<<12 | rd<<7 | 0x37]
    if lower != 0:
        enc.append(i12(lower)<<20 | rd<<15 | 0<<12 | rd<<7 | 0x13)
    return enc

# ── Pass 1: parse lines, collect labels ──────────────────────────
def parse_source(text):
    """Returns list of (type, data). type: 'label','instr','raw'. data: string or int."""
    result = []
    for line in text.strip().split('\n'):
        line = line.strip()
        if not line or line.startswith('#'): continue
        if line.startswith('.'): continue        # skip directives
        if '#' in line: line = line[:line.index('#')].strip()
        if not line: continue

        parts = line.replace(',',' ').split()
        op = parts[0]

        if op.endswith(':'):
            result.append(('label', op.rstrip(':')))
            # If there's more on this line after the label
            if len(parts) > 1:
                result.append(('instr', ' '.join(parts[1:])))
        else:
            result.append(('instr', ' '.join(parts)))
    return result

# ── Pass 2: compute addresses, collect labels ───────────────────
def build_labels(parsed):
    labels = {}
    addr = 0
    for typ, data in parsed:
        if typ == 'label':
            labels[data] = addr
        elif typ == 'instr':
            addr += 4 * len(_expand(data))
    return labels

def _expand(instr_str):
    """Expand a single instruction string to list of raw 32-bit encodings (unresolved labels allowed)."""
    parts = instr_str.split()
    op = parts[0]

    # Pseudo: li  (must check before other I-type)
    if op == 'li':
        rd, val = r(parts[1]), parse_int(parts[2])
        return li_enc(rd, val)

    # Pseudo: mv
    if op == 'mv':
        return [r(parts[2])<<15 | r(parts[1])<<7 | 0x13]

    # Pseudo: bnez rd, label → bne rd, x0, label
    if op == 'bnez':
        rd = r(parts[1])
        try: off = parse_int(parts[2]); return [b_enc(off) | 0<<20 | rd<<15 | 1<<12 | 0x63]
        except ValueError: return [('b_rel', 'bne', 1, parts[1], 'x0', parts[2])]

    # Pseudo: beqz rd, label → beq rd, x0, label
    if op == 'beqz':
        rd = r(parts[1])
        try: off = parse_int(parts[2]); return [b_enc(off) | 0<<20 | rd<<15 | 0<<12 | 0x63]
        except ValueError: return [('b_rel', 'beq', 0, parts[1], 'x0', parts[2])]

    # Pseudo: j
    if op == 'j':
        return [('j_rel', parts[1])]

    # Pseudo: nop
    if op == 'nop':
        return [0x13]

    # Pseudo: ret
    if op == 'ret':
        return [REG['ra']<<15 | 0x67]

    # R-type
    if op in ('add','sub','sll','slt','sltu','xor','srl','sra','or','and'):
        f7 = {'sub':0x20,'sra':0x20}.get(op, 0)
        f3 = {'add':0,'sub':0,'sll':1,'slt':2,'sltu':3,'xor':4,'srl':5,'sra':5,'or':6,'and':7}[op]
        return [f7<<25 | r(parts[3])<<20 | r(parts[2])<<15 | f3<<12 | r(parts[1])<<7 | 0x33]

    # I-type ALU
    if op in ('addi','slli','srli','srai','slti','sltiu','xori','ori','andi'):
        f3 = {'addi':0,'slli':1,'slti':2,'sltiu':3,'xori':4,'srli':5,'srai':5,'ori':6,'andi':7}[op]
        rd, rs1, imm = r(parts[1]), r(parts[2]), parse_int(parts[3])
        if op in ('slli','srli','srai'): imm &= 0x1F
        else: imm = i12(imm)
        f7 = 0x20 if op == 'srai' else 0
        return [f7<<25 | imm<<20 | rs1<<15 | f3<<12 | rd<<7 | 0x13]

    # LUI
    if op == 'lui':
        return [(parse_int(parts[2])&0xFFFFF)<<12 | r(parts[1])<<7 | 0x37]

    # AUIPC
    if op == 'auipc':
        return [(parse_int(parts[2])&0xFFFFF)<<12 | r(parts[1])<<7 | 0x17]

    # JAL (may have label target)
    if op == 'jal':
        try: off = parse_int(parts[2]); return [j_enc(off) | r(parts[1])<<7 | 0x6F]
        except ValueError: return [('jal_rel', parts[1], parts[2])]

    # JALR
    if op == 'jalr':
        rd, rs1, imm = r(parts[1]), r(parts[2]), parse_int(parts[3])
        return [i12(imm)<<20 | rs1<<15 | 0<<12 | rd<<7 | 0x67]

    # Branches (may have label target)
    if op in ('beq','bne','blt','bge','bltu','bgeu'):
        f3 = {'beq':0,'bne':1,'blt':4,'bge':5,'bltu':6,'bgeu':7}[op]
        try: off = parse_int(parts[3]); return [b_enc(off) | r(parts[2])<<20 | r(parts[1])<<15 | f3<<12 | 0x63]
        except ValueError: return [('b_rel', op, f3, parts[1], parts[2], parts[3])]

    # Load (lw rd, imm(rs1) or lw rd, rs1, imm)
    if op in ('lw','lh','lhu','lb','lbu'):
        f3 = {'lb':0,'lh':1,'lw':2,'lbu':4,'lhu':5}[op]
        rd = r(parts[1])
        if '(' in parts[2]:
            imm_str, rs_str = parts[2].split('(')
            imm = parse_int(imm_str) if imm_str else 0
            rs = r(rs_str.rstrip(')'))
        else:
            rs, imm = r(parts[2]), parse_int(parts[3])
        return [i12(imm)<<20 | rs<<15 | f3<<12 | rd<<7 | 0x03]

    # Store (sw rs2, imm(rs1) or sw rs2, rs1, imm)
    if op in ('sw','sh','sb'):
        f3 = {'sb':0,'sh':1,'sw':2}[op]
        rs2 = r(parts[1])
        if '(' in parts[2]:
            imm_str, rs_str = parts[2].split('(')
            imm = parse_int(imm_str) if imm_str else 0
            rs = r(rs_str.rstrip(')'))
        else:
            rs, imm = r(parts[2]), parse_int(parts[3])
        return [s_imm(i12(imm)) | rs2<<20 | rs<<15 | f3<<12 | 0x23]

    # CSR
    if op in ('csrrw','csrrs','csrrc'):
        f3 = {'csrrw':1,'csrrs':2,'csrrc':3}[op]
        rd, csr_name, rs1 = r(parts[1]), parts[2], r(parts[3])
        csr = CSR.get(csr_name) if csr_name in CSR else parse_int(csr_name)
        return [csr<<20 | rs1<<15 | f3<<12 | rd<<7 | 0x73]

    # Privileged
    if op == 'ecall': return [0x73]
    if op == 'ebreak': return [0x00100073]
    if op == 'mret': return [0x30200073]

    raise ValueError(f"Unknown: {instr_str}")

# ── Assemble ─────────────────────────────────────────────────────
def assemble(text):
    parsed = parse_source(text)
    labels = build_labels(parsed)

    words = []
    addr = 0
    for typ, data in parsed:
        if typ == 'label':
            continue  # already collected
        elif typ == 'instr':
            expanded = _expand(data)
            for enc in expanded:
                if isinstance(enc, tuple):
                    # Resolve label reference
                    kind = enc[0]
                    if kind in ('b_rel',):
                        _, op, f3, rs1_str, rs2_str, label = enc
                        target = labels[label]
                        off = target - addr
                        words.append(b_enc(off) | r(rs2_str)<<20 | r(rs1_str)<<15 | f3<<12 | 0x63)
                    elif kind == 'j_rel':
                        target = labels[enc[1]]
                        off = target - addr
                        words.append(j_enc(off) | 0x6F)
                    elif kind == 'jal_rel':
                        target = labels[enc[2]]
                        off = target - addr
                        words.append(j_enc(off) | r(enc[1])<<7 | 0x6F)
                else:
                    words.append(enc)
                addr += 4
    return words

# ═══════════════════════════════════════════════════════════════════
# SoC Peripheral Test
# ═══════════════════════════════════════════════════════════════════
SOC_TEST = """
_start:
    li sp, 0x00007FF0

    # ===== GPIO TEST =====
    lui t0, 0x10000
    li t1, 0xAA
    sw t1, 0(t0)
    lw t2, 0(t0)
    li t3, 0xAA
    bne t2, t3, fail_gpio
    lui t0, 0x10000
    li t1, 0xA1
    sw t1, 0(t0)

    # ===== MTIME TEST =====
    lui t0, 0x10000
    addi t0, t0, 0x200
    lw t1, 0(t0)
    lw t2, 4(t0)
    addi t1, t1, 500
    sltiu t3, t1, 500
    add t2, t2, t3
    addi t4, t0, 8
    sw t1, 0(t4)
    addi t4, t0, 12
    sw t2, 0(t4)
    addi t4, t0, -0x200
    li t1, 0xB1
    sw t1, 0(t4)
    li t5, 0
poll_mtip:
    csrrw t0, mip, x0
    srli t0, t0, 7
    andi t0, t0, 1
    bnez t0, mtip_high
    addi t5, t5, 1
    li t6, 5000
    blt t5, t6, poll_mtip
    j fail_timeout

mtip_high:
    lui t0, 0x10000
    li t1, 0xB2
    sw t1, 0(t0)
    lui t2, 0x10000
    addi t2, t2, 0x208
    sw x0, 0(t2)
    sw x0, 4(t2)
    csrrw t0, mip, x0
    srli t0, t0, 7
    andi t0, t0, 1
    bnez t0, fail_mtip_stuck
    lui t0, 0x10000
    li t1, 0xB3
    sw t1, 0(t0)

    # ===== UART TEST =====
    lui t0, 0x10000
    addi t0, t0, 0x104
    lw t1, 0(t0)
    andi t2, t1, 1
    bnez t2, fail_uart
    addi t0, t0, -4
    li t1, 0x55
    sw t1, 0(t0)
    li t3, 100
uart_wait:
    addi t3, t3, -1
    bnez t3, uart_wait
    addi t0, t0, 4
    lw t1, 0(t0)
    srli t2, t1, 8
    andi t2, t2, 0xFF
    lui t0, 0x10000
    li t1, 0xC1
    sw t1, 0(t0)

    # ===== ALL PASS =====
    li t1, 0xCC
    sw t1, 0(t0)
    j pass

fail_gpio:
    lui t0, 0x10000
    li t1, 0xF1
    sw t1, 0(t0)
    j fail

fail_timeout:
    lui t0, 0x10000
    li t1, 0xF2
    sw t1, 0(t0)
    j fail

fail_mtip_stuck:
    lui t0, 0x10000
    li t1, 0xF3
    sw t1, 0(t0)
    j fail

fail_uart:
    lui t0, 0x10000
    li t1, 0xF4
    sw t1, 0(t0)
    j fail

fail:
    li t0, 0x00007FFC
    li t1, 1
    sw t1, 0(t0)
    j dead

pass:
    li t0, 0x00007FFC
    sw x0, 0(t0)

dead:
    j dead
"""

if __name__ == '__main__':
    words = assemble(SOC_TEST)
    for w in words:
        print(f"{w:08x}")
    print(f"// {len(words)} words assembled, range 0x0000-0x{len(words)*4:04X}", file=sys.stderr)
