/*
 * CFRV32 — chip-specific extensions for FreeRTOS RISC-V port
 *
 * CFRV32 has:
 *   - Machine-mode timer (mtime/mtimecmp) via APB at 0x10000200
 *   - No SiFive CLINT (custom APB mtime module)
 *   - No chip-specific registers beyond the base RV32I set
 *
 * Assembler include path must list this directory BEFORE the
 * FreeRTOS-Kernel chip_specific_extensions directories so this
 * header is found first.
 */

#ifndef __FREERTOS_RISC_V_EXTENSIONS_H__
#define __FREERTOS_RISC_V_EXTENSIONS_H__

#define portasmHAS_SIFIVE_CLINT         0
#define portasmHAS_MTIME                1
#define portasmADDITIONAL_CONTEXT_SIZE  0

.macro portasmSAVE_ADDITIONAL_REGISTERS
    /* No additional registers to save. */
    .endm

.macro portasmRESTORE_ADDITIONAL_REGISTERS
    /* No additional registers to restore. */
    .endm

#endif /* __FREERTOS_RISC_V_EXTENSIONS_H__ */
