# Timer diagnostic: verify MTIMECMP write/read and GPIO debug
# If MTIMECMP write works, we read back the written value.
# If timer interrupt works, handler writes 0xBB to GPIO_OUT.

.equiv GPIO_BASE,   0x10000000
.equiv MTIME_BASE,  0x10000200
.equiv MTIMECMP_LO, 0x10000208
.equiv MTIMECMP_HI, 0x1000020C
.equiv TOHOST,      0x7FFC

.equiv CSR_MSTATUS,  0x300
.equiv CSR_MIE,      0x304
.equiv CSR_MTVEC,    0x305
.equiv CSR_MSCRATCH, 0x340
.equiv CSR_MEPC,     0x341
.equiv CSR_MCAUSE,   0x342

.section .text
.globl _start
.align 2

_start:
    li sp, 0x00007FF0

    # === Step 1: Verify MTIMECMP write/read ===
    # Write 0xDEAD0001 to MTIMECMP_LO → mtimecmp_lo_buf
    li t0, MTIMECMP_LO
    li t1, 0xDEAD0001
    sw t1, 0(t0)
    # Write 0x00000000 to MTIMECMP_HI → mtimecmp = {0, 0xDEAD0001}
    li t0, MTIMECMP_HI
    sw x0, 0(t0)
    # Read back MTIMECMP_LO
    li t0, MTIMECMP_LO
    lw t2, 0(t0)
    li t3, 0xDEAD0001
    bne t2, t3, fail_mtimecmp

    # === Step 2: Set up timer interrupt ===
    # Write 0xAA to GPIO as "setup done" marker
    li t0, GPIO_BASE
    li t1, 0xAA
    sw t1, 0(t0)

    # Set mtvec = trap_handler
    la t0, trap_handler
    csrrw x0, mtvec, t0

    # Clear mscratch
    csrrwi x0, mscratch, 0

    # Set mtimecmp = mtime + 500
    li t0, MTIME_BASE
    lw t1, 0(t0)             # mtime_lo
    lw t2, 4(t0)             # mtime_hi
    addi t1, t1, 500
    slti t3, t1, 500
    add t2, t2, t3

    li t4, MTIMECMP_LO
    sw t1, 0(t4)
    li t4, MTIMECMP_HI
    sw t2, 0(t4)

    # Enable MTIE (bit 7) + MIE (bit 3)
    li t0, 0x80              # MTIE
    csrrw x0, mie, t0
    li t0, 0x8               # MIE
    csrrs x0, mstatus, t0

    # === Step 3: Spin waiting for handler to write GPIO ===
    # Handler writes 0xBB to GPIO_OUT
spin:
    li t0, GPIO_BASE
    lw t1, 0(t0)
    li t2, 0xBB
    beq t1, t2, pass
    j spin

# =============================================================================
# Trap Handler - writes 0xBB to GPIO_OUT to signal it executed
# =============================================================================
trap_handler:
    # Save temp regs to mscratch area... simplified: just write GPIO
    li t0, GPIO_BASE
    li t1, 0xBB
    sw t1, 0(t0)             # GPIO_OUT = 0xBB (signal handler ran)

    # Clear timer interrupt
    li t2, MTIMECMP_LO
    sw x0, 0(t2)
    li t2, MTIMECMP_HI
    sw x0, 0(t2)

    mret

# =============================================================================
# Fail / Pass
# =============================================================================
fail_mtimecmp:
    li t0, 0x00007FFC
    li t1, 2
    sw t1, 0(t0)
    j dead

fail:
    li t0, 0x00007FFC
    li t1, 1
    sw t1, 0(t0)
    j dead

pass:
    li t0, GPIO_BASE
    li t1, 0xCC
    sw t1, 0(t0)             # GPIO = 0xCC = SUCCESS marker
    li t0, 0x00007FFC
    sw x0, 0(t0)             # tohost = 0

dead:
    j dead
