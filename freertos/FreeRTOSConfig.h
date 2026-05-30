/*
 * FreeRTOS Kernel V10.6.2 — CFRV32 Configuration
 *
 * Hardware:
 *   CPU:       CFRV32 (RV32I, 5-stage pipeline, M-mode only)
 *   Clock:     200 MHz
 *   MTIME:     APB @ 0x10000200 (mtime), 0x10000208 (mtimecmp)
 *   IRAM:      16KB @ 0x00000000
 *   DRAM:      16KB @ 0x00004000
 *
 * Notes:
 *   configMTIME_BASE_ADDRESS and configMTIMECMP_BASE_ADDRESS are required
 *   by the official FreeRTOS RISC-V port (portmacro.h / port.c).
 */

#ifndef FREERTOS_CONFIG_H
#define FREERTOS_CONFIG_H

#include <stdint.h>

/*-----------------------------------------------------------
 * Scheduler configuration
 *----------------------------------------------------------*/
#define configUSE_PREEMPTION                    1
#define configUSE_TIME_SLICING                  1
#define configUSE_PORT_OPTIMISED_TASK_SELECTION 1
#define configUSE_TICKLESS_IDLE                 0
#ifndef configCPU_CLOCK_HZ
    #define configCPU_CLOCK_HZ                  ( 200000000UL )
#endif
#define configTICK_RATE_HZ                      ( ( TickType_t ) 1000 )
#define configMAX_PRIORITIES                    5
#define configMINIMAL_STACK_SIZE                ( ( uint16_t ) 128 )
#define configTOTAL_HEAP_SIZE                   ( ( size_t ) 12288 )
#define configMAX_TASK_NAME_LEN                 16
#define configUSE_16_BIT_TICKS                  0
#define configIDLE_SHOULD_YIELD                 1
#define configTASK_NOTIFICATION_ARRAY_ENTRIES   3

/*-----------------------------------------------------------
 * Timer addresses — required by portable/GCC/RISC-V/portmacro.h
 *----------------------------------------------------------*/
#define configMTIME_BASE_ADDRESS                ( 0x10000200UL )
#define configMTIMECMP_BASE_ADDRESS             ( 0x10000208UL )

/*-----------------------------------------------------------
 * Hook functions
 *----------------------------------------------------------*/
#define configUSE_IDLE_HOOK                     0
#define configUSE_TICK_HOOK                     0
#define configUSE_MALLOC_FAILED_HOOK            0
#define configCHECK_FOR_STACK_OVERFLOW          0

/*-----------------------------------------------------------
 * Optional features
 *----------------------------------------------------------*/
#define configUSE_MUTEXES                       1
#define configUSE_RECURSIVE_MUTEXES             1
#define configUSE_COUNTING_SEMAPHORES           1
#define configUSE_QUEUE_SETS                    0
#define configUSE_TASK_NOTIFICATIONS            1
#define configUSE_TRACE_FACILITY                0
#define configUSE_STATS_FORMATTING_FUNCTIONS    0

/*-----------------------------------------------------------
 * Software timer
 *----------------------------------------------------------*/
#define configUSE_TIMERS                        1
#define configTIMER_TASK_PRIORITY               ( configMAX_PRIORITIES - 1 )
#define configTIMER_QUEUE_LENGTH                10
#define configTIMER_TASK_STACK_DEPTH            ( configMINIMAL_STACK_SIZE )

/*-----------------------------------------------------------
 * Assert / Debug
 *----------------------------------------------------------*/
#define configASSERT_DEFINED                    1
#define configASSERT( x )                       do { (void)(x); } while( 0 )

/*-----------------------------------------------------------
 * Optional functions — set to 0 to reduce code size
 *----------------------------------------------------------*/
#define INCLUDE_vTaskPrioritySet                1
#define INCLUDE_uxTaskPriorityGet               1
#define INCLUDE_vTaskDelete                     1
#define INCLUDE_vTaskSuspend                    1
#define INCLUDE_vTaskDelayUntil                 1
#define INCLUDE_vTaskDelay                      1
#define INCLUDE_xTaskGetSchedulerState          0
#define INCLUDE_xTaskGetCurrentTaskHandle       0
#define INCLUDE_uxTaskGetStackHighWaterMark     0
#define INCLUDE_xTaskGetIdleTaskHandle          0
#define INCLUDE_eTaskGetState                   0
#define INCLUDE_xTimerPendFunctionCall          0
#define INCLUDE_xTaskAbortDelay                 0
#define INCLUDE_xTaskGetHandle                  0

/*-----------------------------------------------------------
 * Task return address — if a task function accidentally
 * returns, jump to the application exception handler
 * (which spins forever) instead of the reset vector.
 *----------------------------------------------------------*/
extern void freertos_risc_v_application_exception_handler( void );
#define configTASK_RETURN_ADDRESS    ( ( uint32_t ) freertos_risc_v_application_exception_handler )

#endif /* FREERTOS_CONFIG_H */
