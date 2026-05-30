# Diagnostic: test lw ra with NOP separation before ret
.section .text.startup,"ax",@progbits
.globl _start
_start:
    li sp, 0x00007FF0
    addi ra, x0, 0x10
    j main

_exit:
    lui t0, 0x00008
    sw zero, -4(t0)
1:  j 1b

.section .text,"ax",@progbits
.globl main
main:
    addi sp, sp, -16
    sw ra, 12(sp)
    li a0, 42
    li a0, 0
    lw ra, 12(sp)
    nop
    nop
    nop
    nop
    addi sp, sp, 16
    ret
