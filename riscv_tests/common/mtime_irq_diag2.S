# MTIME IRQ diag v2 — verify 2nd MTIMECMP write and irq
#
# Simplifies: does ONE mtimecmp write (mtime+500), polls MTIP,
# then reads back mtimecmp to verify the write value stuck.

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

    # Write 0x11 to GPIO as "start"
    li t0, GPIO_BASE
    li t1, 0x11
    sw t1, 0(t0)

    # === Step 1: Read mtime ===
    li t0, MTIME_BASE
    lw t1, 0(t0)             # mtime_lo
    lw t2, 4(t0)             # mtime_hi

    # === Step 2: Set mtimecmp = mtime + 500 ===
    addi t1, t1, 500
    slti t3, t1, 500
    add t2, t2, t3

    li t4, MTIMECMP_LO
    sw t1, 0(t4)             # write MTIMECMP_LO
    li t4, MTIMECMP_HI
    sw t2, 0(t4)             # write MTIMECMP_HI → atomic update

    # Write 0x22 to GPIO as "mtimecmp set"
    li t0, GPIO_BASE
    li t1, 0x22
    sw t1, 0(t0)

    # === Step 3: Poll MTIP (bit 7 of mip) ===
    li t5, 0                  # timeout counter
poll_mtip:
    csrrw t0, mip, x0
    srli t0, t0, 7
    andi t0, t0, 1
    bnez t0, mtip_high

    addi t5, t5, 1
    li t6, 5000
    blt t5, t6, poll_mtip

    # === TIMEOUT PATH: read back mtimecmp to see what value stuck ===
    # Write 0x33 to GPIO as "timeout hit"
    li t0, GPIO_BASE
    li t1, 0x33
    sw t1, 0(t0)

    # Read current mtime for comparison
    li t0, MTIME_BASE
    lw t1, 0(t0)             # mtime_lo
    lw t2, 4(t0)             # mtime_hi

    # Store mtime_lo[5:0] to GPIO (6 bits visible)
    li t0, GPIO_BASE
    sw t1, 0(t0)

    # Read back MTIMECMP_LO — what value did the write leave?
    li t0, MTIMECMP_LO
    lw t3, 0(t0)

    # Write 0x44 to GPIO as "about to show mtimecmp_lo"
    li t0, GPIO_BASE
    li t1, 0x44
    sw t1, 0(t0)

    # Store MTIMECMP_LO to GPIO (lower 6 bits visible)
    li t0, GPIO_BASE
    sw t3, 0(t0)

    # Read back MTIMECMP_HI
    li t0, MTIMECMP_HI
    lw t4, 0(t0)

    # Write 0x55 to GPIO as "about to show mtimecmp_hi"
    li t0, GPIO_BASE
    li t1, 0x55
    sw t1, 0(t0)

    # Store MTIMECMP_HI to GPIO
    li t0, GPIO_BASE
    sw t4, 0(t0)

    # Now check: if mtimecmp_lo == 0xDEAD0001, write 0x61
    # (indicating 1st write stuck, 2nd write didn't happen)
    li t5, 0xDEAD0001
    beq t3, t5, first_write_stuck

    # If we get here, mtimecmp was updated but irq didn't fire
    # Write 0x66 to GPIO as "mtimecmp updated but no irq"
    li t0, GPIO_BASE
    li t1, 0x66
    sw t1, 0(t0)
    j fail_timeout

first_write_stuck:
    li t0, GPIO_BASE
    li t1, 0x61
    sw t1, 0(t0)
    j fail_timeout

mtip_high:
    # MTIP detected! Write 0xBB to GPIO
    li t0, GPIO_BASE
    li t1, 0xBB
    sw t1, 0(t0)

    # Clear MTIMECMP
    li t2, MTIMECMP_LO
    sw x0, 0(t2)
    li t2, MTIMECMP_HI
    sw x0, 0(t2)

    # Verify MTIP goes low (RTL handles write-to-read race via post_apb_csr_hazard)
    csrrw t0, mip, x0
    srli t0, t0, 7
    andi t0, t0, 1
    bnez t0, fail_mtip_stuck

    # PASS
    li t0, GPIO_BASE
    li t1, 0xCC
    sw t1, 0(t0)
    j pass

fail_mtip_stuck:
    li t0, GPIO_BASE
    li t1, 0x71
    sw t1, 0(t0)
    j fail

fail_timeout:
    li t0, TOHOST
    li t1, 1
    sw t1, 0(t0)
    j dead

fail:
    li t0, TOHOST
    li t1, 2
    sw t1, 0(t0)
    j dead

pass:
    li t0, TOHOST
    sw x0, 0(t0)

dead:
    j dead
