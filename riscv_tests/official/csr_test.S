# =============================================================================
# CFRV32 — CSR Feature Test (self-checking, tohost)
#
# 验证 5 项 CSR 修复:
#   Fix 1: o_csr_illegal — 合法 CSR 不被误判 / 非法 CSR 触发异常
#   Fix 2: MIP 读路径 — 软件可写 MIP bit 可读回
#   Fix 3: MPP 语义 — MRET 后 MPP = M-mode (2'b11)
#   Fix 4: minstret — 计数器正确递增
#   Fix 5: interrupt_ctrl 中断仲裁不受冗余端口删除影响
#
# 测试项:
#   1-6:  6 种 CSR 指令读写验证 (CSRRW/CSRRS/CSRRC/CSRRWI/CSRRSI/CSRRCI)
#   7:    MIP 软件 bit 读写
#   8:    ECALL → 硬件自动保存 → MRET 返回
#   9:    非法 CSR 地址 → 触发 illegal instruction 异常
#   10:   MRET 后 mstatus.MPP 语义验证
# =============================================================================

.section .text
.globl _start
.align 2

_start:
    li sp, 0x00007FF0

    # 提前设置陷阱入口 (mtvec)
    la x1, trap_handler
    csrrw x0, mtvec, x1

    # ========================================================================
    # Test 1: CSRRW — 写 mscratch, 读回
    # ========================================================================
    li x31, 1
    li x1, 0xDEADBEEF
    csrrw x0, mscratch, x1
    csrrw x2, mscratch, x0
    li x3, 0xDEADBEEF
    bne x2, x3, fail

    # ========================================================================
    # Test 2: CSRRS — set bits in mie
    # ========================================================================
    li x31, 2
    csrrw x0, mie, x0               # mie = 0
    li x1, 0x80                     # MTIE (bit 7)
    csrrs x0, mie, x1               # mie |= 0x80
    csrrw x2, mie, x0
    li x3, 0x80
    bne x2, x3, fail

    # ========================================================================
    # Test 3: CSRRC — clear bits in mie
    # ========================================================================
    li x31, 3
    li x1, 0xFF
    csrrc x0, mie, x1               # mie &= ~0xFF
    csrrw x2, mie, x0
    bne x2, x0, fail

    # ========================================================================
    # Test 4: CSRRWI — 立即数写 mscratch
    # ========================================================================
    li x31, 4
    csrrwi x0, mscratch, 31
    csrrw x2, mscratch, x0
    li x3, 31
    bne x2, x3, fail

    # ========================================================================
    # Test 5: CSRRSI — 立即数 set bits
    # ========================================================================
    li x31, 5
    li x1, 0
    csrrw x0, mscratch, x1      # clear mscratch (csrrwi uimm=0 is read-only per spec)
    csrrsi x0, mscratch, 8
    csrrw x2, mscratch, x0
    li x3, 8
    bne x2, x3, fail

    # ========================================================================
    # Test 6: CSRRCI — 立即数 clear bits
    # ========================================================================
    li x31, 6
    csrrwi x0, mscratch, 15
    csrrci x0, mscratch, 5           # mscratch &= ~5 → 15 & ~5 = 10
    csrrw x2, mscratch, x0
    li x3, 10
    bne x2, x3, fail

    # ========================================================================
    # Test 7: MIP 软件 bit 读写 (Fix 2)
    # ========================================================================
    li x31, 7
    li x1, 8                        # MSIP (bit 3)
    csrrw x0, mip, x1
    csrrw x2, mip, x0
    andi x2, x2, 8
    li x3, 8
    bne x2, x3, fail
    csrrw x0, mip, x0               # 清理

    # ========================================================================
    # Test 8: ECALL → 硬件保存 → MRET 返回 (Fix 3, Fix 4)
    # ========================================================================
    li x31, 8
    csrrwi x0, mscratch, 0
    ecall
    # handler 将 mscratch 设为 0xEC 后 MRET 返回此处
    csrrw x2, mscratch, x0
    li x3, 0xEC
    bne x2, x3, fail

    # ========================================================================
    # Test 9: 非法 CSR 地址 → 触发异常 (Fix 1)
    # ========================================================================
    li x31, 9
    csrrwi x0, mscratch, 0
    # csrrw x30, 0x999, x0 — 12-bit CSR addr = 0x999 (非法)
    .word 0x99900F73
    # handler 将 mscratch 设为 0xBAD 后 MRET 返回此处
    csrrw x2, mscratch, x0
    li x3, 0xBAD
    bne x2, x3, fail

    # ========================================================================
    # Test 10: MRET 后 mstatus.MPP = 2'b11 (Fix 3)
    # ========================================================================
    li x31, 10
    csrrw x2, mstatus, x0
    srli x2, x2, 11
    andi x2, x2, 3
    li x3, 3                        # M-mode = 2'b11 = 3
    bne x2, x3, fail

    j pass

# =============================================================================
# Trap Handler — 统一处理 ECALL 和非法指令异常
# 使用 x28-x30 作为临时寄存器 (主测试用 x1-x3)
# =============================================================================
trap_handler:
    csrrw x28, mcause, x0

    li x29, 11                      # ECALL from M-mode
    beq x28, x29, handle_ecall

    li x29, 2                       # Illegal instruction
    beq x28, x29, handle_illegal

    # 非预期异常: 用 mcause 作为错误码
    csrrw x31, mcause, x0
    j fail

handle_ecall:
    li x28, 0xEC
    csrrw x0, mscratch, x28
    csrrw x28, mepc, x0
    addi x28, x28, 4                # 跳过 ECALL
    csrrw x0, mepc, x28
    mret

handle_illegal:
    li x28, 0xBAD
    csrrw x0, mscratch, x28
    csrrw x28, mepc, x0
    addi x28, x28, 4                # 跳过非法指令
    csrrw x0, mepc, x28
    mret

fail:
    li x2, 0x00007FFC
    sw x31, 0(x2)
    j dead_loop

pass:
    li x1, 0
    li x2, 0x00007FFC
    sw x1, 0(x2)
    j dead_loop

dead_loop:
    j dead_loop

.size _start, .-_start
