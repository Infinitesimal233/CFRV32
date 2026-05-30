# Bisect A: minimal + addi sp
.section .text.startup,"ax",@progbits
.globl _start
_start:
    li sp, 0x00007FF0
    addi sp, sp, -16
    lui t0, 0x00008
    sw zero, -4(t0)
1:  j 1b
