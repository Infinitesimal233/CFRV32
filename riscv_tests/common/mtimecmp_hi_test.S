# Minimal MTIMECMP HI write verification
# Writes known values to MTIMECMP, reads them back via APB, shows on GPIO

.equiv GPIO_BASE,   0x10000000
.equiv MTIMECMP_LO, 0x10000208
.equiv MTIMECMP_HI, 0x1000020C
.equiv TOHOST,      0x7FFC

.section .text
.globl _start
.align 2

_start:
    li sp, 0x00007FF0

    # Write 0x01 to GPIO as start
    li t0, GPIO_BASE
    li t1, 0x01
    sw t1, 0(t0)

    # === Write MTIMECMP_LO = 0xABCD0001 ===
    li t0, MTIMECMP_LO
    li t1, 0xABCD0001
    sw t1, 0(t0)

    # === Write MTIMECMP_HI = 0xBEEF0002 ===
    li t0, MTIMECMP_HI
    li t1, 0xBEEF0002
    sw t1, 0(t0)

    # === Read back MTIMECMP_LO via APB ===
    li t0, MTIMECMP_LO
    lw t2, 0(t0)

    # Store MTIMECMP_LO readback to GPIO (masked to 6 bits: bits[5:0])
    li t0, GPIO_BASE
    sw t2, 0(t0)

    # === Read back MTIMECMP_HI via APB ===
    li t0, MTIMECMP_HI
    lw t3, 0(t0)

    # Store MTIMECMP_HI readback to GPIO
    li t0, GPIO_BASE
    sw t3, 0(t0)

    # === Verify: MTIMECMP_LO should be 0xABCD0001 ===
    li t4, 0xABCD0001
    bne t2, t4, fail_lo

    # === Verify: MTIMECMP_HI should be 0xBEEF0002 ===
    li t4, 0xBEEF0002
    bne t3, t4, fail_hi

    # PASS
    li t0, GPIO_BASE
    li t1, 0xCC
    sw t1, 0(t0)
    li t0, TOHOST
    sw x0, 0(t0)
    j dead

fail_lo:
    # GPIO already has t2 (MTIMECMP_LO readback), write 0xBA to indicate LO fail
    li t0, GPIO_BASE
    li t1, 0xBA
    sw t1, 0(t0)
    j fail

fail_hi:
    # GPIO already has t3 (MTIMECMP_HI readback), write 0xBB to indicate HI fail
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
