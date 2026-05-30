# Minimal LH test: load halfword from 0x4000, verify result
.section .text
.globl _start
_start:
    # Test 1: LH from 0x4000 (data[0] = 0xff0000ff, halfword = 0x00ff = +255)
    lui sp, 0x8
    addi sp, sp, -16           # sp = 0x7FF0
    lui t0, 0x4                # t0 = 0x4000
    lh t1, 0(t0)               # t1 = sign-extend(0x00ff) = 0x000000ff = 255
    li t2, 255
    bne t1, t2, fail

    # Test 2: LHU from 0x4000 (data[0] = 0xff0000ff, halfword = 0x00ff = +255)
    lhu t1, 0(t0)
    li t2, 255
    bne t1, t2, fail

    # Test 3: LH from 0x4002 (data[0] = 0xff0000ff, bits[31:16] = 0xff00 = -256)
    lh t1, 2(t0)
    li t2, -256
    bne t1, t2, fail

    # Test 4: LHU from 0x4002 (data[0] = 0xff0000ff, bits[31:16] = 0xff00 → zero-extended)
    lhu t1, 2(t0)
    li t2, 0xff00
    bne t1, t2, fail

    # Test 5: LW from 0x4000
    lw t1, 0(t0)
    li t2, 0xff0000ff
    bne t1, t2, fail

pass:
    lui t0, 0x8
    sw zero, -4(t0)            # tohost = 0 → PASS
    j .

fail:
    li t3, 1
    lui t0, 0x8
    sw t3, -4(t0)              # tohost = 1 → FAIL
    j .
