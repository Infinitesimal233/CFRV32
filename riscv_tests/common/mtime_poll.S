# MTIME poll test: no interrupts, just poll mip for MTIP
# Verifies APB write path for MTIMECMP works correctly.
#
# Step 1: Read mtime, set mtimecmp = mtime + 500
# Step 2: Poll mip until MTIP (bit 7) goes high
# Step 3: Clear MTIMECMP (write 0)
# Step 4: Verify MTIP goes low
# Step 5: PASS

.equiv GPIO_BASE,   0x10000000
.equiv MTIME_BASE,  0x10000200
.equiv MTIMECMP_LO, 0x10000208
.equiv MTIMECMP_HI, 0x1000020C
.equiv TOHOST,      0x7FFC

.equiv CSR_MSTATUS,  0x300
.equiv CSR_MIE,      0x304
.equiv CSR_MIP,      0x344

.section .text
.globl _start
.align 2

_start:
    li sp, 0x00007FF0

    # === Step 1: Set mtimecmp = mtime + 500 ===
    li t0, MTIME_BASE
    lw t1, 0(t0)             # mtime_lo
    lw t2, 4(t0)             # mtime_hi
    addi t1, t1, 500
    slti t3, t1, 500
    add t2, t2, t3

    li t4, MTIMECMP_LO
    sw t1, 0(t4)
    li t4, MTIMECMP_HI
    sw t2, 0(t4)

    # Write 0xAA to GPIO as "setup done"
    li t0, GPIO_BASE
    li t1, 0xAA
    sw t1, 0(t0)

    # === Step 2: Poll mip for MTIP (bit 7) ===
    # No interrupts enabled — just poll
poll_mtip:
    csrrw t0, mip, x0         # read mip
    srli t0, t0, 7             # shift MTIP to bit 0
    andi t0, t0, 1
    beqz t0, poll_mtip

    # MTIP is high! Write 0xBB to GPIO as "MTIP detected"
    li t0, GPIO_BASE
    li t1, 0xBB
    sw t1, 0(t0)

    # === Step 3: Clear MTIMECMP ===
    li t2, MTIMECMP_LO
    sw x0, 0(t2)
    li t2, MTIMECMP_HI
    sw x0, 0(t2)

    # Wait a few cycles for the write to take effect
    li t3, 10
1:  addi t3, t3, -1
    bnez t3, 1b

    # === Step 4: Verify MTIP is low ===
    csrrw t0, mip, x0
    srli t0, t0, 7
    andi t0, t0, 1
    bnez t0, fail              # MTIP still high → fail

    # === Step 5: Read back MTIMECMP to verify it was cleared ===
    li t0, MTIMECMP_LO
    lw t1, 0(t0)
    bnez t1, fail              # MTIMECMP_LO should be 0
    li t0, MTIMECMP_HI
    lw t1, 0(t0)
    bnez t1, fail              # MTIMECMP_HI should be 0

    # Write 0xCC to GPIO as PASS marker
    li t0, GPIO_BASE
    li t1, 0xCC
    sw t1, 0(t0)

    j pass

fail:
    li t0, 0x00007FFC
    li t1, 1
    sw t1, 0(t0)
    j dead

pass:
    li t0, 0x00007FFC
    sw x0, 0(t0)

dead:
    j dead
