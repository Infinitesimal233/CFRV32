# Minimal test: _start calls main, main returns, crt0 writes tohost
.section .text.startup,"ax",@progbits
.globl _start
_start:
    li sp, 0x00007FF0
    jal ra, main           # call main
    # after main returns
    lui t0, 0x00008
    sw zero, -4(t0)        # tohost = 0 (PASS)
1:  j 1b

.section .text,"ax",@progbits
.globl main
main:
    li a0, 0               # return 0
    ret
