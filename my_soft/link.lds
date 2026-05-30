ENTRY(_start);

/* =============================================================================
 * CFRV32 链接脚本
 *
 * 哈佛架构，IRAM 和 DRAM 独立编址:
 *   ROM (IRAM): 0x00000000 - 0x00003FFF  (16KB) — 存放 .text + .rodata
 *   RAM (DRAM): 0x00004000 - 0x00007FFF  (16KB) — 存放 .data + .bss + 栈
 *
 * .data 段: LMA 在 ROM (初始值), VMA 在 RAM (运行时地址)
 *           crt0.S 在启动时将 .data 从 ROM 拷贝到 RAM
 * ============================================================================= */

MEMORY {
    ROM (rx)  : ORIGIN = 0x00000000, LENGTH = 16K
    RAM (rwx) : ORIGIN = 0x00004000, LENGTH = 16K
}

SECTIONS {
    /* --- 代码段 (IRAM) --- */
    .text : {
        *(.text*)
    } > ROM

    /* --- 只读数据 (DRAM, 使 load 指令可访问; hex2raw 自动放入 data.hex) --- */
    .rodata : {
        *(.rodata*)
        *(.srodata*)
    } > RAM

    /* --- 已初始化数据: LMA 在 ROM, VMA 在 RAM --- */
    .data : {
        _data_start = .;
        *(.data*)
        *(.sdata*)
        _data_end = .;
    } > RAM AT> ROM

    /* --- 未初始化数据 (RAM, 启动时清零) --- */
    .bss : {
        __bss_start = .;
        *(.bss*)
        *(.sbss*)
        *(COMMON)
        __bss_end = .;
    } > RAM

    /* --- .data 段在 ROM 中的加载地址 --- */
    _data_lma = LOADADDR(.data);

    /* --- 栈空间预留 (DRAM 末端 256 字节) --- */
    _stack_top = ORIGIN(RAM) + LENGTH(RAM);
}
