# CFRV32 — Timer Interrupt End-to-End Test
#
# 验证完整的机器定时器中断路径:
#   MTIME → timer_irq → interrupt_ctrl → hazard_detect → mtvec handler → MRET
#
# 流程:
#   1. 设 mtvec 指向 trap_handler
#   2. 设 mtimecmp = 200 (约 200 周期后触发中断)
#   3. 使能 mie.MTIE + mstatus.MIE
#   4. 自旋等待中断 (wsie 等待 mscratch 标志被 handler 设置)
#   5. Handler: 验证 mcause=0x80000007, 设 mscratch=0xCAFE, 清除中断, MRET
#   6. 主程序: 检查 mscratch == 0xCAFE → PASS
#
# 构建 (SoC testbench):
#   riscv-none-embed-gcc -march=rv32im -mabi=ilp32 -nostartfiles -nostdlib \
#       -T link.lds -o timer_irq.elf timer_irq.S
#   riscv-none-embed-objcopy -O binary timer_irq.elf timer_irq.bin
#   python bin2hex.py timer_irq.bin timer_irq_code.txt timer_irq_data.txt

.equiv MTIME_BASE,   0x10000200
.equiv MTIMECMP_LO,  0x10000208
.equiv MTIMECMP_HI,  0x1000020C
.equiv TOHOST,       0x7FFC

.equiv CSR_MSTATUS,  0x300
.equiv CSR_MIE,      0x304
.equiv CSR_MTVEC,    0x305
.equiv CSR_MSCRATCH, 0x340
.equiv CSR_MEPC,     0x341
.equiv CSR_MCAUSE,   0x342

.section .text
.globl _start
.align 2

_start:
    li sp, 0x00007FF0

    # ---- Step 1: 设 mtvec 指向 trap_handler ----
    la t0, trap_handler
    csrrw x0, mtvec, t0

    # ---- Step 2: 读当前 mtime, 设 mtimecmp ----
    # 先清除 mscratch (用作中断标志)
    csrrwi x0, mscratch, 0

    # 设 mtimecmp = mtime + 200
    li t0, MTIME_BASE
    lw t1, 0(t0)             # mtime_lo
    lw t2, 4(t0)             # mtime_hi
    addi t1, t1, 200          # mtimecmp_lo = mtime + 200
    slti t3, t1, 200          # carry? (if t1 < 200, wraparound)
    add t2, t2, t3            # mtimecmp_hi += carry

    # 写 mtimecmp (lo 先写 -1 防竞争, 但 timer_irq test 简化: 直接写)
    li t4, MTIMECMP_LO
    sw t1, 0(t4)             # mtimecmp_lo
    li t4, MTIMECMP_HI
    sw t2, 0(t4)             # mtimecmp_hi

    # ---- Step 3: 使能中断 ----
    li t0, 0x80              # MTIE (bit 7)
    csrrw x0, mie, t0        # mie |= MTIE
    li t0, 0x8               # MIE (bit 3)
    csrrs x0, mstatus, t0    # mstatus.MIE = 1

    # mret 陷阱需要 mstatus.MPP = M-mode, 确保已在 M-mode
    # (reset 后 mstatus.MPP = 3, 已满足)

    # ---- Step 4: 自旋等中断 ----
    # wsie (wait for interrupt): 中断来之前自旋
    # handler 会将 mscratch 设为 0xCAFE
spin:
    csrrw t0, mscratch, x0
    bne t0, x0, check_result
    j spin

check_result:
    li t1, 0xCAFE
    bne t0, t1, fail

    # 关中断
    li t0, 0x8
    csrc mstatus, t0         # mstatus.MIE = 0

    j pass

# =============================================================================
# Trap Handler
# =============================================================================
trap_handler:
    # 保存临时寄存器
    csrrw t0, mscratch, x0    # t0 = mscratch 旧值 (存起来)

    # 读 mcause, 验证是机器定时器中断
    csrrw t1, mcause, x0      # t1 = mcause
    # mcause 应为 0x80000007 (bit31=1 表示中断, code=7=MTI)
    lui t2, 0x80000
    addi t2, t2, 7
    bne t1, t2, fail_handler

    # 设 mscratch = 0xCAFE (告知主程序中断已处理)
    li t2, 0xCAFE
    csrrw x0, mscratch, t2

    # 清除定时器中断: 设 mtimecmp 为一个极大值 (永远小于 mtime)
    li t2, MTIMECMP_LO
    sw x0, 0(t2)             # mtimecmp_lo = 0
    li t2, MTIMECMP_HI
    sw x0, 0(t2)             # mtimecmp_hi = 0

    # MRET
    mret

fail_handler:
    # mcause 不匹配, 存到 mscratch 供主程序查
    csrrw x0, mscratch, t1
    mret

# =============================================================================
# Pass / Fail
# =============================================================================
fail:
    li t1, 0x00007FFC         # tohost = DRAM end - 4
    li t2, 1
    sw t2, 0(t1)              # tohost = 1 (FAIL)
    j dead

pass:
    li t1, 0x00007FFC
    sw x0, 0(t1)              # tohost = 0 (PASS)

dead:
    j dead
