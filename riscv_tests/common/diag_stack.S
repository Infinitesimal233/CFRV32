# Diagnostic: test stack save/restore ra (no jal)
.section .text.startup,"ax",@progbits
.globl _start
_start:
    li sp, 0x00007FF0
    addi ra, x0, 0x10       # ra = _exit address
    j main

_exit:
    lui t0, 0x00008
    sw zero, -4(t0)         # tohost = 0 (PASS)
1:  j 1b

.section .text,"ax",@progbits
.globl main
main:
    addi sp, sp, -16
    sw ra, 12(sp)           # save ra to stack
    li a0, 42               # dummy work
    li a0, 0
    lw ra, 12(sp)           # restore ra from stack
    addi sp, sp, 16
    ret
