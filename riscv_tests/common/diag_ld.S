# Diagnostic: load from DRAM (addr 0x4000) then jr to loaded value
.section .text.startup,"ax",@progbits
.globl _start
_start:
    li sp, 0x00007FF0
    # write _exit address to DRAM[0] so main can load it
    lui t0, 0x00004
    la t1, _exit
    sw t1, 0(t0)
    j main

_exit:
    lui t0, 0x00008
    sw zero, -4(t0)
1:  j 1b

.section .text,"ax",@progbits
.globl main
main:
    lui t0, 0x00004            # t0 = 0x4000
    lw t0, 0(t0)               # load from 0x4000 → verify sw from _start
    jr t0                       # jump to loaded value (_exit address)
