# Diagnostic: test lw t0 from stack + jr t0 (instead of ret=jr ra)
.section .text.startup,"ax",@progbits
.globl _start
_start:
    li sp, 0x00007FF0
    addi t0, x0, 0x10      # t0 = _exit address
    j main

_exit:
    lui t0, 0x00008
    sw zero, -4(t0)
1:  j 1b

.section .text,"ax",@progbits
.globl main
main:
    addi sp, sp, -16
    sw t0, 12(sp)           # save _exit addr to stack
    li a0, 42
    li a0, 0
    lw t0, 12(sp)           # restore from stack
    addi sp, sp, 16
    jr t0                    # jump to t0 (_exit)
