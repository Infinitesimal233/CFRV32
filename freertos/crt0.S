.section .text
.global _start

# =============================================================================
# CFRV32 FreeRTOS 启动代码
#
# 职责:
#   1. 设置栈指针 sp = _stack_top
#   2. .data 段拷贝 (LMA → VMA)
#   3. .bss 段清零
#   4. 设置 mtvec → freertos_risc_v_trap_handler
#   5. 使能定时器中断 (MTIE) + 外部中断 (MEIE)
#   6. 开启全局中断 (MIE)
#   7. 调用 main() → 启动 FreeRTOS 调度器
# =============================================================================

_start:
    li sp, 0x00007FF0

    # .data already initialized in DRAM by $readmemh (sim) / BRAM INIT (FPGA)
    # Skip ROM-to-RAM copy — Harvard architecture prohibits data loads from IRAM

    # --- .bss 段清零 ---
    la t0, __bss_start
    la t1, __bss_end
    beq t0, t1, 2f
1:
    sw  x0, 0(t0)
    addi t0, t0, 4
    blt t0, t1, 1b
2:

    # --- 设置 mtvec → FreeRTOS trap handler ---
    la t0, freertos_risc_v_trap_handler
    csrw mtvec, t0

    # IMPORTANT: Do NOT enable interrupts here.
    # FreeRTOS enables interrupts in xPortStartScheduler() via csrs mie, 0x880
    # and starts the first task with MIE=1 (via mret restoring mstatus).
    # If interrupts fire during FreeRTOS initialization (before scheduler starts),
    # the ISR may access partially-initialized data structures → corruption.

    # --- 进入 C 世界 ---
    call main

    # main() 不应返回 (调度器永不退出)
_exit:
    lui t0, 0x00008
    sw  a0, -4(t0)           # *(0x7FFC) = main() 返回值
1:  j   1b
