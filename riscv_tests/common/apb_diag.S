# Minimal APB GPIO write/read test
# Writes to GPIO_OUT, reads back, copies value to tohost for diagnosis

.equiv GPIO_BASE,   0x10000000
.equiv TOHOST_ADDR, 0x00007FFC

.section .text.startup,"ax",@progbits
.globl _start
_start:
    li sp, 0x00007FF0

    # Write 0xDEADBEEF to GPIO_OUT
    li t0, GPIO_BASE
    li t1, 0xDEADBEEF
    sw t1, 0(t0)

    # Read back GPIO_OUT
    lw t2, 0(t0)

    # Store readback value to tohost (DRAM 0x7FFC)
    # Expected: tohost=0xDEADBEEF
    lui t3, 0x00008
    sw t2, -4(t3)

1:  j 1b
