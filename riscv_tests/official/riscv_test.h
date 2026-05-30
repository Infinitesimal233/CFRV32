// See LICENSE for license details.
// CFRV32 minimal test environment — replaces env/p/riscv_test.h
// Uses direct memory write to tohost (no ECALL / CSR needed)

#ifndef _CFRV32_RISCV_TEST_H
#define _CFRV32_RISCV_TEST_H

//-----------------------------------------------------------------------
// XLEN / ISA family selectors (all map to same empty init macro)
//-----------------------------------------------------------------------

#define RVTEST_RV64U   .macro init; .endm
#define RVTEST_RV64UF  .macro init; .endm
#define RVTEST_RV64UV  .macro init; .endm
#define RVTEST_RV64UVX .macro init; .endm
#define RVTEST_RV32U   .macro init; .endm
#define RVTEST_RV32UF  .macro init; .endm
#define RVTEST_RV32UV  .macro init; .endm
#define RVTEST_RV32UVX .macro init; .endm
#define RVTEST_RV64M   .macro init; .endm
#define RVTEST_RV64S   .macro init; .endm
#define RVTEST_RV32M   .macro init; .endm
#define RVTEST_RV32S   .macro init; .endm

//-----------------------------------------------------------------------
// Test number register (must not conflict with test macros: x1,x2,x4-
//   x7,x11,x12,x13,x14,x15)
//-----------------------------------------------------------------------

#define TESTNUM x31

//-----------------------------------------------------------------------
// Code begin / end
//   _start sets mtvec → default_handler
//   default_handler dispatches to mtvec_handler if defined (rv32mi),
//     otherwise writes mcause to tohost and loops (rv32ui safety net)
//-----------------------------------------------------------------------

#define RVTEST_CODE_BEGIN                                               \
        .section .text;                                                 \
        .weak mtvec_handler;          /* allow rv32mi tests to override */ \
        .globl _start;                                                  \
_start:                                                                 \
        la t0, default_trap_handler;                                    \
        csrw mtvec, t0;                                                 \
        li sp, 0x00007FF0;                                             \
        li TESTNUM, 0;                                                  \
        j 1f;                                                           \
default_trap_handler:                                                   \
        la t0, mtvec_handler;         /* weak: 0 if not defined */      \
        beqz t0, 2f;                                                    \
        jr t0;                        /* jump to test's handler */      \
2:      csrr t0, mcause;                                                \
        lui t1, 0x00008;                                                \
        sw t0, -4(t1);                /* write mcause to tohost */      \
3:      j 3b;                         /* dead loop */                   \
1:

#define RVTEST_CODE_END

//-----------------------------------------------------------------------
// Pass / Fail — direct tohost write at 0x00007FFC
//-----------------------------------------------------------------------

#define RVTEST_PASS                                                     \
        lui t0, 0x00008;                                                \
        sw  x0, -4(t0);     /* tohost ← 0  (PASS) */                  \
1:      j 1b;

#define RVTEST_FAIL                                                     \
1:      beqz TESTNUM, 1b;        /* infinite loop if no test num */     \
        lui  t0, 0x00008;                                               \
        sw   TESTNUM, -4(t0);    /* tohost ← TESTNUM (FAIL) */         \
2:      j 2b;

//-----------------------------------------------------------------------
// Include standard RISC-V encoding constants
//-----------------------------------------------------------------------

#include "encoding.h"

//-----------------------------------------------------------------------
// Data section
//-----------------------------------------------------------------------

#define RVTEST_DATA_BEGIN       .data; .align 4;
#define RVTEST_DATA_END

#endif
