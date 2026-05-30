ENTRY(_start);

/* =============================================================================
 * CFRV32 FreeRTOS 链接脚本
 *
 * 哈佛架构:
 *   ROM (IRAM): 0x00000000 - 0x00003FFF  (16KB) — .text + .rodata
 *   RAM (DRAM): 0x00004000 - 0x00007FFF  (16KB) — .data + .bss + heap + stacks
 *
 * __freertos_irq_stack_top = DRAM 末端
 *   FreeRTOS 启动后将复用 main() 的栈作为 ISR 栈
 * ============================================================================= */

MEMORY {
    ROM (rx)  : ORIGIN = 0x00000000, LENGTH = 16K
    RAM (rwx) : ORIGIN = 0x00004000, LENGTH = 16K
}

SECTIONS {
    .text : {
        *(.text*)
    } > ROM

    .rodata : {
        *(.rodata*)
        *(.srodata*)
    } > RAM

    .data : {
        _data_start = .;
        *(.data*)
        *(.sdata*)
        _data_end = .;
    } > RAM

    .bss : {
        __bss_start = .;
        *(.bss*)
        *(.sbss*)
        *(COMMON)
        __bss_end = .;
    } > RAM

    _data_lma = LOADADDR(.data);
    _stack_top = ORIGIN(RAM) + LENGTH(RAM);

    /* FreeRTOS ISR stack — occupies top of main stack area.
     * After scheduler starts, this is used as the interrupt stack.
     * Must be inside DRAM (not at the very edge). */
    __freertos_irq_stack_top = ORIGIN(RAM) + LENGTH(RAM) - 64;
}
