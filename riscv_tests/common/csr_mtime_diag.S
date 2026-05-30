# CSR-vs-MTIMECMP corruption diagnostic
# Phases:
#   1. Write mtimecmp = {0xBEEF0002, 0xABCD0001}, verify
#   2. Delay 2000 NOPs (no CSR), verify mtimecmp still OK
#   3. One csrrw x0, mip, x0, verify mtimecmp still OK
#   4. 100 x csrrw x0, mip, x0 loop, verify mtimecmp still OK
#
# GPIO codes (6-bit visible):
#   0x01 = start
#   0x02 = phase 1 pass (write+verify)
#   0x03 = phase 2 pass (NOP delay)
#   0x04 = phase 3 pass (1x csrrw)
#   0x05 = phase 4 pass (100x csrrw)
#   0xCC = all phases pass
#   0xE1..0xE4 = fail at phase N
#   0xBA = LO mismatch
#   0xBB = HI mismatch

.equiv GPIO_BASE,   0x10000000
.equiv MTIMECMP_LO, 0x10000208
.equiv MTIMECMP_HI, 0x1000020C
.equiv TOHOST,      0x7FFC

.section .text
.globl _start
.align 2

_start:
    li sp, 0x00007FF0

    # Write 0x01 to GPIO = start
    li t0, GPIO_BASE
    li t1, 0x01
    sw t1, 0(t0)

# ============================================================
# Phase 1: Write mtimecmp, verify
# ============================================================
    li t0, MTIMECMP_LO
    li t1, 0xABCD0001
    sw t1, 0(t0)

    li t0, MTIMECMP_HI
    li t1, 0xBEEF0002
    sw t1, 0(t0)

    # Read back LO
    li t0, MTIMECMP_LO
    lw t2, 0(t0)
    li t0, MTIMECMP_HI
    lw t3, 0(t0)

    # Verify LO
    li t4, 0xABCD0001
    bne t2, t4, fail_lo

    # Verify HI
    li t4, 0xBEEF0002
    bne t3, t4, fail_hi

    # Phase 1 pass
    li t0, GPIO_BASE
    li t1, 0x02
    sw t1, 0(t0)

# ============================================================
# Phase 2: NOP delay loop (no CSR), then verify
# ============================================================
    li t5, 1000
1:
    addi t5, t5, -1
    bnez t5, 1b

    # Read back and verify
    li t0, MTIMECMP_LO
    lw t2, 0(t0)
    li t0, MTIMECMP_HI
    lw t3, 0(t0)

    li t4, 0xABCD0001
    bne t2, t4, fail_lo
    li t4, 0xBEEF0002
    bne t3, t4, fail_hi

    # Phase 2 pass
    li t0, GPIO_BASE
    li t1, 0x03
    sw t1, 0(t0)

# ============================================================
# Phase 3: One csrrw, then verify
# ============================================================
    csrrw x0, mip, x0

    li t0, MTIMECMP_LO
    lw t2, 0(t0)
    li t0, MTIMECMP_HI
    lw t3, 0(t0)

    li t4, 0xABCD0001
    bne t2, t4, fail_lo
    li t4, 0xBEEF0002
    bne t3, t4, fail_hi

    # Phase 3 pass
    li t0, GPIO_BASE
    li t1, 0x04
    sw t1, 0(t0)

# ============================================================
# Phase 4: 100 x csrrw loop, then verify
# ============================================================
    li t5, 100
1:
    csrrw x0, mip, x0
    addi t5, t5, -1
    bnez t5, 1b

    li t0, MTIMECMP_LO
    lw t2, 0(t0)
    li t0, MTIMECMP_HI
    lw t3, 0(t0)

    li t4, 0xABCD0001
    bne t2, t4, fail_lo
    li t4, 0xBEEF0002
    bne t3, t4, fail_hi

    # Phase 4 pass
    li t0, GPIO_BASE
    li t1, 0x05
    sw t1, 0(t0)

# ============================================================
# All phases passed
# ============================================================
    li t0, GPIO_BASE
    li t1, 0xCC
    sw t1, 0(t0)
    li t0, TOHOST
    sw x0, 0(t0)
    j dead

fail_lo:
    li t0, GPIO_BASE
    li t1, 0xBA
    sw t1, 0(t0)
    j fail

fail_hi:
    li t0, GPIO_BASE
    li t1, 0xBB
    sw t1, 0(t0)
    j fail

fail:
    li t0, TOHOST
    li t1, 1
    sw t1, 0(t0)

dead:
    j dead
