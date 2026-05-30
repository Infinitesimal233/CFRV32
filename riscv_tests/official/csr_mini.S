# Minimal CSRRWI test — isolate the issue
.section .text
.globl _start
.align 2

_start:
    li sp, 0x00007FF0

    # Test: CSRRWI write uimm=31 to mscratch, read back
    li x31, 1
    csrrwi x0, mscratch, 31
    nop
    nop
    csrrw x1, mscratch, x0
    nop
    nop
    li x2, 31
    nop
    nop
    bne x1, x2, fail

    j pass

fail:
    li x2, 0x00007FFC
    sw x31, 0(x2)
    j dead_loop

pass:
    li x1, 0
    li x2, 0x00007FFC
    sw x1, 0(x2)
    j dead_loop

dead_loop:
    j dead_loop

.size _start, .-_start
