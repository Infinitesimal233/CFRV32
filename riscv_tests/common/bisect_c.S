# Bisect C: minimal + addi sp + sw + nop×2 + lw
.section .text.startup,"ax",@progbits
.globl _start
_start:
    li sp, 0x00007FF0
    addi sp, sp, -16
    li t0, 0x10
    sw t0, 12(sp)
    nop
    nop
    lw t1, 12(sp)
    lui t0, 0x00008
    sw zero, -4(t0)
1:  j 1b
