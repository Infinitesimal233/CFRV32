# CSR-vs-MTIMECMP diagnostic v2 — exact reproduction of mtime_irq_diag2
# Key: set mtimecmp = mtime + 500 (small value → timer_irq should fire)
# Then poll MIP.MTIP with csrrw (same as mtime_irq_diag2)
# Then read back mtimecmp to see if it was corrupted
#
# GPIO codes:
#   0x01 = start
#   0x02 = mtimecmp written (mtime+500)
#   0x03 = about to poll
#   0xCC = poll detected MTIP=1 → PASS
#   0x33 = poll timeout — about to check mtimecmp
#   0x44 = mtimecmp_lo readback displayed
#   0x55 = mtimecmp_hi readback displayed
#   0x66 = mtimecmp ok but no irq (corruption check: values correct?)
#   0xBA = LO corrupted
#   0xBB = HI corrupted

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
    lw t1, 0(t0)             # mtime_lo
    lw t2, 4(t0)             # mtime_hi

    # === Set mtimecmp = mtime + 500 ===
    addi t1, t1, 500
    slti t3, t1, 500
    add t2, t2, t3

    li t4, MTIMECMP_LO
    sw t1, 0(t4)
    li t4, MTIMECMP_HI
    sw t2, 0(t4)

    li t0, GPIO_BASE
    li t1, 0x02
    sw t1, 0(t0)

    # === Poll MTIP (bit 7 of mip) with csrrw t0 ===
    li t5, 0                  # timeout counter
    li t0, GPIO_BASE
    li t1, 0x03
    sw t1, 0(t0)

poll_mtip:
    csrrw t0, mip, x0
    srli t0, t0, 7
    andi t0, t0, 1
    bnez t0, mtip_high

    addi t5, t5, 1
    li t6, 5000
    blt t5, t6, poll_mtip

    # === TIMEOUT: read back mtimecmp ===
    li t0, GPIO_BASE
    li t1, 0x33
    sw t1, 0(t0)

    # Read back MTIMECMP_LO
    li t0, MTIMECMP_LO
    lw t3, 0(t0)

    # Show mtimecmp_lo
    li t0, GPIO_BASE
    li t1, 0x44
    sw t1, 0(t0)
    li t0, GPIO_BASE
    sw t3, 0(t0)

    # Read back MTIMECMP_HI
    li t0, MTIMECMP_HI
    lw t4, 0(t0)

    # Show mtimecmp_hi
    li t0, GPIO_BASE
    li t1, 0x55
    sw t1, 0(t0)
    li t0, GPIO_BASE
    sw t4, 0(t0)

    # === Verify the written values are still correct ===
    # We can't know the exact mtimecmp value (depends on when mtime was read)
    # But mtimecmp_hi must be 0 (mtime_lo+500 doesn't overflow)
    # and mtimecmp_lo must be non-zero

    # Check: mtimecmp_lo != 0 (if it's 0, something wrote 0 to it)
    beqz t3, corrupt_lo

    # Check: mtimecmp_hi == 0 (mtime < 500 at test start)
    bnez t4, corrupt_hi

    # mtimecmp looks intact but irq never fired
    li t0, GPIO_BASE
    li t1, 0x66
    sw t1, 0(t0)
    j fail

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

mtip_high:
    # MTIP detected!
    li t0, GPIO_BASE
    li t1, 0xCC
    sw t1, 0(t0)

    # Also read back mtimecmp to verify it's intact
    li t0, MTIMECMP_LO
    lw t3, 0(t0)
    li t0, MTIMECMP_HI
    lw t4, 0(t0)

    # Store for debugging
    li t0, GPIO_BASE
    sw t3, 0(t0)

    j pass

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
