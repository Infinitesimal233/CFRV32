# Minimal test: just write tohost and loop
.section .text
.globl _start
_start:
    li sp, 0x00007FF0
    lui t0, 0x00008
    sw zero, -4(t0)         # tohost = 0
    j .

# The binary search test function
.globl main
main:
    li a0, 0                # return 0
    ret
