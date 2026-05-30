# crt0 v3: everything in one section, _exit right at start for known address
.section .text.startup,"ax",@progbits
.globl _start
_start:
    li sp, 0x00007FF0
    addi ra, x0, 0x10     # ra = _exit address (0x10 = _start + 16 bytes)
    j main                 # jump to main, main will ret to ra

_exit:                     # PC = 0x10
    lui t0, 0x00008
    sw zero, -4(t0)        # tohost = 0 (PASS)
1:  j 1b

.section .text,"ax",@progbits
.globl main
main:
    li a0, 0
    ret
