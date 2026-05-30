# =============================================================================
# Diagnostic: two back-to-back addi+lbu pairs
# Writes the second lbu value to tohost
# Expected: 0x44 (byte at 0x4002)
# If broken: 0x43 (byte at 0x4001 — stale forwarding)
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
    # verification (not taken if correct)
    li t0, 0x43
    bne a4, t0, fail1

    # === Pair 2 (the one that fails in test 6) ===
    addi a5, a5, 1        # a5 = 0x4002 (needs forwarding!)
    lbu a4, 0(a5)         # load from 0x4002 → should be 0x44

    # Write a4 to tohost for debugging
    lui t0, 0x00008
    sw a4, -4(t0)
    j dead

fail1:
    li t0, 0x43
    sub a4, a4, t0        # a4 = difference from expected
    addi a4, a4, 100      # offset to distinguish from test
    lui t0, 0x00008
    sw a4, -4(t0)
    j dead

dead:
    j dead
