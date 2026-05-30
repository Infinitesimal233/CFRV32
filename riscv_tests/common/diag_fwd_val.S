# =============================================================================
# Diagnostic: read the loaded value from test6 pattern and write to tohost
#
# Tests the sequence: addi a5,a5,1 + lbu a4,0(a5)
# Writes the loaded value directly to tohost for debugging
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

    # === Test A: addi a5,a5,1 + lbu a4,0(a5) — single pair ===
    li a5, 0x00004000
    addi a5, a5, 1        # a5 = 0x4001 (rs1=rd!)
    lbu a4, 0(a5)         # should load from 0x4001 = 0x43

    # Write a4 to tohost — expect 0x43
    lui t0, 0x00008
    sw a4, -4(t0)         # tohost = a4 (debug)
    j dead

dead:
    j dead
