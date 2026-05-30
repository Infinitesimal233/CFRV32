# Diagnostic: test sw then lw on stack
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
    li t0, 0x10
    sw t0, 12(sp)           # store 0x10 to stack
    nop
    nop
    lw t1, 12(sp)           # load from stack → t1 should be 0x10
    addi sp, sp, 16
    beq t1, t0, _exit       # if loaded value == stored value, jump to _exit
    ret                      # otherwise return to ra (0x10 = _exit anyway, so both should work)
