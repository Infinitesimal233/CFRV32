# =============================================================================
# Clean forwarding stress test — reinit data before EVERY test
# =============================================================================
.section .text.startup,"ax",@progbits
.globl _start
_start:
    li sp, 0x00007FF0

init_data:
    li t0, 0x00004000
    li t1, 0x42;  sb t1, 0(t0)
    li t1, 0x43;  sb t1, 1(t0)
    li t1, 0x44;  sb t1, 2(t0)
    sb zero, 3(t0)

    # === TEST: 6 back-to-back addi+lbu pairs ===
    li a5, 0x00004000

    addi a5, a5, 1;  lbu a4, 0(a5)    # pair 1: expect 0x43
    li t0, 0x43;  bne a4, t0, fail

    addi a5, a5, 1;  lbu a4, 0(a5)    # pair 2: expect 0x44
    li t0, 0x44;  bne a4, t0, fail

    addi a5, a5, 1;  lbu a4, 0(a5)    # pair 3: expect 0x00
    bnez a4, fail

    addi a5, a5, 1;  lbu a4, 0(a5)    # pair 4: beyond data, random
    # no check — just test it doesn't hang
    addi a5, a5, 1;  lbu a4, 0(a5)    # pair 5

pass:
    lui t0, 0x00008
    sw zero, -4(t0)
    j dead

fail:
    li t0, 0xFF
    lui t1, 0x00008
    sw t0, -4(t1)
    j dead

dead:
    j dead
