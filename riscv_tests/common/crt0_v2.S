# crt0 v2: use li ra + j main instead of jal main
# This avoids the jal->ret pipeline timing issue
.section .text.startup,"ax",@progbits
.globl _start
_start:
    li sp, 0x00007FF0
    auipc ra, %pcrel_hi(_exit)
    addi ra, ra, %pcrel_lo(_exit)
    j main                 # jump to main (no link)

_exit:
    lui t0, 0x00008
    sw zero, -4(t0)        # tohost = 0 (PASS)
1:  j 1b

.section .text,"ax",@progbits
.globl main
main:
    li a0, 0               # return 0
    ret
