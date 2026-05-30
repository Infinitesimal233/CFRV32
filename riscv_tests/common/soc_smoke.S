# SoC peripheral smoke test: GPIO + UART loopback + MTIME timer
# Build:
#   riscv-none-embed-gcc -march=rv32im -mabi=ilp32 -nostartfiles -nostdlib \
#       -T link.lds -o soc_smoke.elf soc_smoke.S
#   riscv-none-embed-objcopy -O binary soc_smoke.elf soc_smoke.bin
#   python ../../disasm_csr.py soc_smoke.bin soc_smoke_code.txt soc_smoke_data.txt

.equiv GPIO_BASE,   0x10000000
.equiv UART_BASE,   0x10000100
.equiv MTIME_BASE,  0x10000200
.equiv TOHOST,      0x7FFC

.equiv TEST_FAIL,   1
.equiv TEST_PASS,   0

.section .text.startup,"ax",@progbits
.globl _start
_start:
    li sp, 0x00007FF0

    # ---- Test 1: GPIO write/read ----
    li t0, GPIO_BASE
    li t1, 0xDEADBEEF
    sw t1, 0(t0)           # write GPIO_OUT
    lw t2, 0(t0)           # read back
    bne t1, t2, fail

    # GPIO_DIR default = 0x3F, check it
    lw t2, 4(t0)
    li t3, 0x3F
    bne t2, t3, fail

    # ---- Test 2: UART loopback (TX → RX) ----
    # With loopback enabled in testbench, TX data appears on RX.
    li t0, UART_BASE

    # Write byte to TXDATA
    li t1, 0x55             # 'U'
    sw t1, 0(t0)

    # Poll RX status: wait for RX not empty (bit1=0)
1:  lw t2, 4(t0)           # STATUS
    andi t2, t2, 2          # bit1 = RX empty
    bnez t2, 1b             # loop until RX not empty

    # Read RXDATA
    lw t2, 0(t0)
    andi t2, t2, 0xFF
    bne t2, t1, fail

    # Send second byte
    li t1, 0xA5
    sw t1, 0(t0)

1:  lw t2, 4(t0)
    andi t2, t2, 2
    bnez t2, 1b

    lw t2, 0(t0)
    andi t2, t2, 0xFF
    bne t2, t1, fail

    # ---- Test 3: MTIME counter advances ----
    li t0, MTIME_BASE

    lw t1, 0(t0)           # MTIME_LO snapshot 1
    lw t4, 4(t0)           # MTIME_HI snapshot 1

    # Wait a few cycles (nop loop)
    li t3, 50
1:  addi t3, t3, -1
    bnez t3, 1b

    lw t2, 0(t0)           # MTIME_LO snapshot 2
    lw t5, 4(t0)           # MTIME_HI snapshot 2

    # mtime must have advanced
    # Check: (HI2 > HI1) || (HI2 == HI1 && LO2 > LO1)
    bgtu t5, t4, 2f
    bne t5, t4, fail       # HI2 < HI1? wraparound in 50 cycles impossible
    bgtu t2, t1, 2f
    j fail
2:

    # ---- All tests passed ----
    li t0, 0x00008000       # tohost base
    sw zero, -4(t0)         # tohost = 0
1:  j 1b

fail:
    li t0, 0x00008000
    li t1, TEST_FAIL
    sw t1, -4(t0)           # tohost = 1
1:  j 1b
