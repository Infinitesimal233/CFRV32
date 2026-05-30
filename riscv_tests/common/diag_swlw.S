# Diagnostic: store then load, compare loaded value against expected
# tohost convention: 0 = PASS, non-zero = FAIL
.section .text.startup,"ax",@progbits
.globl _start
_start:
    li sp, 0x00007FF0
    addi sp, sp, -16
    li t0, 0x10               # t0 = 0x10 (expected value)
    sw t0, 12(sp)             # store 0x10 to stack
    nop
    nop
    lw t1, 12(sp)             # load from stack to t1
    beq t1, t0, pass          # if loaded == expected, jump to PASS
    lui t0, 0x00008           # t0 = 0x8000
    sw t1, -4(t0)             # FAIL: tohost = loaded value
    j done
pass:
    lui t0, 0x00008           # t0 = 0x8000
    sw zero, -4(t0)           # PASS: tohost = 0
done:
1:  j 1b
