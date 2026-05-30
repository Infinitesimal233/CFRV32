# MTIMECMP write/read diagnostic
# Verifies APB write path reaches mtimecmp register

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

    # Write 0xAB to GPIO as "start" marker
    li t0, GPIO_BASE
    li t1, 0xAB
    sw t1, 0(t0)

    # === Step 1: Write MTIMECMP_LO = 0xDEAD0001 ===
    li t0, MTIMECMP_LO
    li t1, 0xDEAD0001
    sw t1, 0(t0)

    # === Step 2: Write MTIMECMP_HI = 0x00000000 ===
    li t0, MTIMECMP_HI
    sw x0, 0(t0)             # mtimecmp = 0x00000000_DEAD0001

    # Write 0xAC to GPIO as "writes done" marker
    li t0, GPIO_BASE
    li t1, 0xAC
    sw t1, 0(t0)

    # === Step 3: Read back MTIMECMP_LO ===
    li t0, MTIMECMP_LO
    lw t2, 0(t0)

    # === Step 4: Read back MTIMECMP_HI ===
    li t0, MTIMECMP_HI
    lw t3, 0(t0)

    # Store readback values to GPIO
    li t0, GPIO_BASE
    sw t2, 0(t0)             # GPIO = MTIMECMP_LO readback

    # === Step 5: Compare readback against expected ===
    li t4, 0xDEAD0001
    bne t2, t4, fail_mtimecmp_lo

    bnez t3, fail_mtimecmp_hi

    # === Step 6: Read raw mtime to verify counter works ===
    li t0, MTIME_BASE
    lw t2, 0(t0)             # mtime_lo
    lw t3, 4(t0)             # mtime_hi

    # Store mtime_lo to GPIO
    li t0, GPIO_BASE
    sw t2, 0(t0)

    # === Step 7: Write mtimecmp = mtime + 100 (small to test quickly) ===
    li t0, MTIME_BASE
    lw t1, 0(t0)             # mtime_lo
    lw t2, 4(t0)             # mtime_hi
    addi t1, t1, 100
    slti t3, t1, 100
    add t2, t2, t3

    li t4, MTIMECMP_LO
    sw t1, 0(t4)
    li t4, MTIMECMP_HI
    sw t2, 0(t4)

    # Write 0xAD to GPIO as "mtimecmp set" marker
    li t0, GPIO_BASE
    li t1, 0xAD
    sw t1, 0(t0)

    # === Step 8: Poll mip for MTIP (bit 7) with timeout ===
    li t5, 0                  # timeout counter
poll_mtip:
    csrrw t0, mip, x0
    srli t0, t0, 7
    andi t0, t0, 1
    bnez t0, mtip_high

    addi t5, t5, 1
    li t6, 5000
    blt t5, t6, poll_mtip

    # Timeout — MTIP never went high
    li t0, GPIO_BASE
    li t1, 0xBAD
    sw t1, 0(t0)
    j fail_timeout

mtip_high:
    # MTIP is high! Write 0xBB to GPIO
    li t0, GPIO_BASE
    li t1, 0xBB
    sw t1, 0(t0)

    # Clear MTIMECMP
    li t2, MTIMECMP_LO
    sw x0, 0(t2)
    li t2, MTIMECMP_HI
    sw x0, 0(t2)

    # Write 0xCC to GPIO as PASS marker
    li t0, GPIO_BASE
    li t1, 0xCC
    sw t1, 0(t0)

    j pass

fail_mtimecmp_lo:
    li t0, GPIO_BASE
    li t1, 0xBA1
    sw t1, 0(t0)
    j fail

fail_mtimecmp_hi:
    li t0, GPIO_BASE
    li t1, 0xBA2
    sw t1, 0(t0)
    j fail

fail_timeout:
    li t0, GPIO_BASE
    li t1, 0xBA3
    sw t1, 0(t0)
    j fail

fail:
    li t0, TOHOST
    li t1, 1
    sw t1, 0(t0)
    j dead

pass:
    li t0, TOHOST
    sw x0, 0(t0)

dead:
    j dead
