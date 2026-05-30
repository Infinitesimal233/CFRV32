# Back-to-back APB write diagnostic
# Tests if putting NOPs between MTIMECMP_LO and MTIMECMP_HI writes fixes the X issue

.equiv GPIO_BASE,   0x10000000
.equiv MTIME_BASE,  0x10000200
.equiv MTIMECMP_LO, 0x10000208
.equiv MTIMECMP_HI, 0x1000020C
.equiv TOHOST,      0x7FFC

.section .text
.globl _start
.align 2

_start:
    li sp, 0x00007FF0

    li t0, GPIO_BASE
    li t1, 0x01
    sw t1, 0(t0)

    # === Read mtime ===
    li t0, MTIME_BASE
    lw t1, 0(t0)
    lw t2, 4(t0)

    # === Set mtimecmp = mtime + 500 ===
    addi t1, t1, 500
    slti t3, t1, 500
    add t2, t2, t3

    # Write MTIMECMP_LO
    li t4, MTIMECMP_LO
    sw t1, 0(t4)

    # INSERT NOPs between the two APB writes
    nop
    nop
    nop
    nop
    nop

    # Write MTIMECMP_HI
    li t4, MTIMECMP_HI
    sw t2, 0(t4)

    li t0, GPIO_BASE
    li t1, 0x02
    sw t1, 0(t0)

    # === Read back and verify ===
    li t0, MTIMECMP_LO
    lw t3, 0(t0)
    li t0, MTIMECMP_HI
    lw t4, 0(t0)

    # Check: LO should be non-zero (mtime+500)
    beqz t3, corrupt_lo

    # Check: HI should be 0 (mtime < 500 at start)
    bnez t4, corrupt_hi

    # PASS
    li t0, GPIO_BASE
    li t1, 0xCC
    sw t1, 0(t0)
    j pass

corrupt_lo:
    li t0, GPIO_BASE
    li t1, 0xBA
    sw t1, 0(t0)
    j fail

corrupt_hi:
    li t0, GPIO_BASE
    li t1, 0xBB
    sw t1, 0(t0)
    j fail

pass:
    li t0, TOHOST
    sw x0, 0(t0)
    j dead

fail:
    li t0, TOHOST
    li t1, 1
    sw t1, 0(t0)

dead:
    j dead
