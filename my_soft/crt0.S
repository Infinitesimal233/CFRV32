.section .text
.global _start

# =============================================================================
# CFRV32 启动代码 (crt0.S)
#
# 内存布局:
#   IRAM (ROM): 0x00000000 - 0x00003FFF  (16KB) — 代码 + 只读数据
#   DRAM (RAM): 0x00004000 - 0x00007FFF  (16KB) — 读写数据 + 栈
#
# 职责:
#   1. 设置栈指针 sp = DRAM 末端
#   2. 将 .data 段从 ROM 拷贝到 RAM (LMA → VMA)
#   3. 清零 .bss 段
#   4. 调用 main()
#   5. main() 返回后写入 tohost 并死循环
# =============================================================================

_start:
    # 1. 设置栈指针 (DRAM: 0x4000 + 16KB = 0x7FF0, 对齐 16 字节)
    li sp, 0x00007FF0

    # 2. 拷贝 .data 段 (LMA in ROM → VMA in RAM)
    #    _data_lma  = ROM 中 .data 初始值的起始地址
    #    _data_start = RAM 中 .data 的 VMA 起始地址
    #    _data_end   = RAM 中 .data 的 VMA 结束地址
    la t0, _data_lma
    la t1, _data_start
    la t2, _data_end
    beq t1, t2, 2f          # 如果 .data 为空则跳过
1:
    lw  t3, 0(t0)            # 从 ROM 读
    sw  t3, 0(t1)            # 写到 RAM
    addi t0, t0, 4
    addi t1, t1, 4
    blt t1, t2, 1b
2:

    # 3. 清零 .bss 段
    la t0, __bss_start
    la t1, __bss_end
    beq t0, t1, 2f           # 如果 .bss 为空则跳过
1:
    sw  x0, 0(t0)
    addi t0, t0, 4
    blt t0, t1, 1b
2:

    # 4. 跳转到 main()
    call main

    # 5. main() 返回 → 写入 tohost (0x7FFC) 并死循环
    #    testbench 检测此地址写入: 0=PASS, 非0=FAIL
_exit:
    lui t0, 0x00008          # t0 = 0x8000
    sw  a0, -4(t0)           # *(0x7FFC) = main() 返回值
1:  j   1b                   # 死循环 (halt)
