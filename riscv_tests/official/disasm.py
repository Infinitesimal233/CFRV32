import sys

XREGS = ['x0','ra','sp','gp','tp','t0','t1','t2','s0','s1',
         'a0','a1','a2','a3','a4','a5','a6','a7',
         's2','s3','s4','s5','s6','s7','s8','s9','s10','s11',
         't3','t4','t5','t6']

CSRS = {0x300:'mstatus',0x301:'misa',0x304:'mie',0x305:'mtvec',
        0x306:'mcounteren',0x106:'scounteren',
        0x340:'mscratch',0x341:'mepc',0x342:'mcause',0x343:'mtval',
        0x344:'mip',0xb00:'cycle',0xb02:'instret',0xb80:'cycleh',
        0xb82:'instreth',0xf11:'mvendorid',0xf12:'marchid',0xf13:'mimpid',0xf14:'mhartid'}

def sext(v, bits):
    if v & (1 << (bits-1)):
        v |= (~0) << bits
    return v & 0xffffffff

def disasm(insn, addr):
    if insn == 0:
        return f'{addr:08x}:\t00000000\t.illegal'
    opcode = insn & 0x7f
    rd = (insn >> 7) & 0x1f
    funct3 = (insn >> 12) & 0x7
    rs1 = (insn >> 15) & 0x1f
    rs2 = (insn >> 20) & 0x1f
    funct7 = (insn >> 25) & 0x7f
    csr_addr = insn >> 20
    csr = CSRS.get(csr_addr, f'0x{csr_addr:03x}')

    if opcode == 0x37:  # LUI
        imm = insn & 0xfffff000
        return f'{addr:08x}:\t{insn:08x}\tlui\t{XREGS[rd]}, 0x{imm>>12:05x}'
    elif opcode == 0x17:  # AUIPC
        imm = insn & 0xfffff000
        return f'{addr:08x}:\t{insn:08x}\tauipc\t{XREGS[rd]}, 0x{imm>>12:05x}'
    elif opcode == 0x6f:  # JAL
        imm = ((insn >> 31) << 20) | (((insn >> 12) & 0xff) << 12) | (((insn >> 20) & 1) << 11) | (((insn >> 21) & 0x3ff) << 1)
        imm = sext(imm, 21)
        target = (addr + imm) & 0xffffffff
        return f'{addr:08x}:\t{insn:08x}\tjal\t{XREGS[rd]}, 0x{target:08x}'
    elif opcode == 0x67:  # JALR
        imm = sext(insn >> 20, 12)
        return f'{addr:08x}:\t{insn:08x}\tjalr\t{XREGS[rd]}, {XREGS[rs1]}, {imm}'
    elif opcode == 0x63:  # Branches
        names = {0:'beq',1:'bne',4:'blt',5:'bge',6:'bltu',7:'bgeu'}
        imm = ((insn >> 31) << 12) | (((insn >> 7) & 1) << 11) | (((insn >> 25) & 0x3f) << 5) | (((insn >> 8) & 0xf) << 1)
        imm = sext(imm, 13)
        target = (addr + imm) & 0xffffffff
        return f'{addr:08x}:\t{insn:08x}\t{names[funct3]}\t{XREGS[rs1]}, {XREGS[rs2]}, 0x{target:08x}'
    elif opcode == 0x03:  # Loads
        names = {0:'lb',1:'lh',2:'lw',4:'lbu',5:'lhu'}
        imm = sext(insn >> 20, 12)
        return f'{addr:08x}:\t{insn:08x}\t{names[funct3]}\t{XREGS[rd]}, {imm}({XREGS[rs1]})'
    elif opcode == 0x23:  # Stores
        names = {0:'sb',1:'sh',2:'sw'}
        imm = ((insn >> 25) << 5) | ((insn >> 7) & 0x1f)
        imm = sext(imm, 12)
        return f'{addr:08x}:\t{insn:08x}\t{names[funct3]}\t{XREGS[rs2]}, {imm}({XREGS[rs1]})'
    elif opcode == 0x13:  # ALU imm
        imm = sext(insn >> 20, 12)
        if funct3 == 1:
            return f'{addr:08x}:\t{insn:08x}\tslli\t{XREGS[rd]}, {XREGS[rs1]}, {rs2}'
        elif funct3 == 5:
            if funct7 == 0:
                return f'{addr:08x}:\t{insn:08x}\tsrli\t{XREGS[rd]}, {XREGS[rs1]}, {rs2}'
            else:
                return f'{addr:08x}:\t{insn:08x}\tsrai\t{XREGS[rd]}, {XREGS[rs1]}, {rs2}'
        names = {0:'addi',2:'slti',3:'sltiu',4:'xori',6:'ori',7:'andi'}
        return f'{addr:08x}:\t{insn:08x}\t{names[funct3]}\t{XREGS[rd]}, {XREGS[rs1]}, {imm}'
    elif opcode == 0x33:  # ALU reg
        if funct7 == 0x20 and funct3 in (0,5):
            names = {0:'sub',5:'sra'}
            return f'{addr:08x}:\t{insn:08x}\t{names[funct3]}\t{XREGS[rd]}, {XREGS[rs1]}, {XREGS[rs2]}'
        names = {0:'add',1:'sll',2:'slt',3:'sltu',4:'xor',5:'srl',6:'or',7:'and'}
        return f'{addr:08x}:\t{insn:08x}\t{names[funct3]}\t{XREGS[rd]}, {XREGS[rs1]}, {XREGS[rs2]}'
    elif opcode == 0x73:  # SYSTEM
        if funct3 == 0:
            if rd == 0 and rs1 == 0 and funct7 == 0:
                return f'{addr:08x}:\t{insn:08x}\tecail'
            elif rd == 0 and rs1 == 0 and funct7 == 1:
                return f'{addr:08x}:\t{insn:08x}\tebreak'
            elif rd == 0 and rs1 == 2 and funct7 == 0x18:
                return f'{addr:08x}:\t{insn:08x}\tmret'
            else:
                return f'{addr:08x}:\t{insn:08x}\t??? sys(rd={rd},rs1={rs1},f7=0x{funct7:x})'
        elif funct3 == 1:
            return f'{addr:08x}:\t{insn:08x}\tcsrrw\t{XREGS[rd]}, {csr}, {XREGS[rs1]}'
        elif funct3 == 2:
            return f'{addr:08x}:\t{insn:08x}\tcsrrs\t{XREGS[rd]}, {csr}, {XREGS[rs1]}'
        elif funct3 == 3:
            return f'{addr:08x}:\t{insn:08x}\tcsrrc\t{XREGS[rd]}, {csr}, {XREGS[rs1]}'
        elif funct3 == 5:
            return f'{addr:08x}:\t{insn:08x}\tcsrrwi\t{XREGS[rd]}, {csr}, {rs1}'
        elif funct3 == 6:
            return f'{addr:08x}:\t{insn:08x}\tcsrrsi\t{XREGS[rd]}, {csr}, {rs1}'
        elif funct3 == 7:
            return f'{addr:08x}:\t{insn:08x}\tcsrrci\t{XREGS[rd]}, {csr}, {rs1}'
        return f'{addr:08x}:\t{insn:08x}\t??? sys(f3={funct3})'
    elif opcode == 0x0f:  # FENCE
        return f'{addr:08x}:\t{insn:08x}\tfence'
    else:
        return f'{addr:08x}:\t{insn:08x}\t??? opcode=0x{opcode:02x}'

if __name__ == '__main__':
    if len(sys.argv) < 2:
        print("Usage: python disasm.py <hex_file>")
        sys.exit(1)
    with open(sys.argv[1], 'r') as f:
        lines = f.readlines()
    addr = 0
    for line in lines:
        line = line.strip()
        if len(line) >= 8:
            insn = int(line, 16)
            print(disasm(insn, addr))
            addr += 4
