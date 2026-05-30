# =============================================================================
# Diagnostic: C compiler loop patterns (post-fix verification)
# Tests both *s++ and s[i++] patterns with UART writes
# =============================================================================
.section .text.startup,"ax",@progbits
.globl _start
_start:
    li sp, 0x00007FF0

    # Setup: write "OK\0" to DRAM[0x4000]
    li t0, 0x00004000
    li t1, 0x4F                  # 'O'
    sb t1, 0(t0)
    li t1, 0x4B                  # 'K'
    sb t1, 1(t0)
    sb zero, 2(t0)
    sb zero, 3(t0)

    # --- First loop: *s++ pattern ---
    li a5, 0x00004000
    li a4, 79                    # 'O'
    li a3, 0x10000000
    mv a5, a5                    # no-op

loop1:
    addi a5, a5, 1               # s++
    sw a4, 256(a3)               # UART_TX = previous char
    lbu a4, 0(a5)                # a4 = *s
    bnez a4, loop1

    # Verify first loop: a5 should be 0x4002 (processed 'O' and 'K')
    li t0, 0x4002
    bne a5, t0, fail1

    # --- Second loop: s[i++] pattern ---
    li a5, 0x00004000
    addi a5, a5, 1               # a5 = 0x4001
    li a4, 79
    li a3, 0x10000000

loop2:
    sw a4, 256(a3)               # UART_TX = a4
    addi a5, a5, 1               # a5++
    lbu a4, -1(a5)               # a4 = *(a5-1)
    bnez a4, loop2

    # Verify second loop: a5 should be 0x4003
    li t0, 0x4003
    bne a5, t0, fail2

    # --- PASS ---
    li a0, 0
    lui t0, 0x00008
    sw a0, -4(t0)                # tohost = 0
    j dead

fail1:
    li a0, 1
    lui t0, 0x00008
    sw a0, -4(t0)
    j dead

fail2:
    li a0, 2
    lui t0, 0x00008
    sw a0, -4(t0)
    j dead

dead:
    j dead
