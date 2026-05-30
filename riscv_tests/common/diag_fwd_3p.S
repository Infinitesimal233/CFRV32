# =============================================================================
# Diagnostic: THREE back-to-back addi+lbu pairs
# Writes each loaded value to tohost (last one is the suspect)
# Expected:
#   pair1 (addr 0x4001): 0x43 at cycle ~xx
#   pair2 (addr 0x4002): 0x44 at cycle ~yy
#   pair3 (addr 0x4003): 0x00 at cycle ~zz
# If broken, we'll see a stale value
# =============================================================================
.section .text.startup,"ax",@progbits
.globl _start
_start:
    li sp, 0x00007FF0

    # Setup: write bytes to DRAM[0x4000]
    li t0, 0x00004000
    li t1, 0x42
    sb t1, 0(t0)
    li t1, 0x43
    sb t1, 1(t0)
    li t1, 0x44
    sb t1, 2(t0)
    sb zero, 3(t0)

    # === Pair 1 ===
    li a5, 0x00004000
    addi a5, a5, 1        # a5 = 0x4001
    lbu a4, 0(a5)         # load from 0x4001 → 0x43
    li t0, 0x43
    bne a4, t0, fail1

    # === Pair 2 ===
    addi a5, a5, 1        # a5 = 0x4002
    lbu a4, 0(a5)         # load from 0x4002 → 0x44
    li t0, 0x44
    bne a4, t0, fail2

    # === Pair 3 (tests if forwarding chain is correct) ===
    addi a5, a5, 1        # a5 = 0x4003
    lbu a4, 0(a5)         # load from 0x4003 → 0x00

    # Write a4 to tohost for debugging (expected: 0x00)
    lui t0, 0x00008
    sw a4, -4(t0)
    j dead

fail1:
    li a4, 0x11
    lui t0, 0x00008
    sw a4, -4(t0)
    j dead

fail2:
    li a4, 0x22
    lui t0, 0x00008
    sw a4, -4(t0)
    j dead

dead:
    j dead
