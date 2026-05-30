# CFRV32 crt0: startup stub for test1-test10
# Sets sp, hardcodes ra=_exit address, jumps to main
.section .text.startup,"ax",@progbits
.globl _start
_start:
    li sp, 0x00007FF0
    addi ra, x0, 0x10       # ra = _exit address (4 instructions = 16 bytes)
    j main

_exit:
    lui t0, 0x00008
    sw a0, -4(t0)           # tohost = main() return value (0 = PASS)
1:  j 1b
