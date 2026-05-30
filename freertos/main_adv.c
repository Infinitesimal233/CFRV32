/*
 * CFRV32 FreeRTOS Advanced Test — exercises all kernel features
 *
 * T1. Queue:          producer → consumer (8 items, sequence check)
 * T2. Mutex:          protected shared counter (2 tasks, 5 incr each)
 * T3. Semaphore:      counting semaphore (4 workers, 3 slots)
 * T4. Timer:          one-shot timer callback
 * T5. Notification:   task notification from periodic timer ISR
 * T6. Dynamic task:   create child → child runs → child deletes self
 *
 *
 *   TEST_PART = 1→T1  2→T2  3→T3  4→T4  5→T5  6→T6  7→ALL
 *   Part 1-6: one feature per round.  Part 7: all 6 together.
 *
 * PASS: tohost ← 0 + UART print    FAIL: tohost ← error_bitmask + UART print
 */

#define TEST_PART 7

#include "FreeRTOS.h"
#include "task.h"
#include "queue.h"
#include "semphr.h"
#include "timers.h"

/*-----------------------------------------------------------*/
/* Hardware                                                    */
/*-----------------------------------------------------------*/
#define UART_TX      (*(volatile uint32_t*)0x10000100)
#define TOHOST_ADDR  (*(volatile uint32_t*)0x00007FFC)

static void uart_putc(char c) {
    UART_TX = (uint32_t)(unsigned char)c;
}
static void uart_puts(const char *s) {
    while (*s) uart_putc(*s++);
}
static void uart_putx(uint32_t n) {
    uart_puts("0x");
    for (int i = 28; i >= 0; i -= 4) {
        int d = (n >> i) & 0xF;
        uart_putc(d < 10 ? '0' + d : 'A' + d - 10);
    }
}

/* test state */
static volatile uint32_t g_done   = 0;
static volatile uint32_t g_errors = 0;
#define T_QUEUE     (1u<<0)
#define T_MUTEX     (1u<<1)
#define T_SEM       (1u<<2)
#define T_TIMER     (1u<<3)
#define T_NOTIFY    (1u<<4)
#define T_DYNTASK   (1u<<5)
#if   TEST_PART == 1
#define T_ALL   T_QUEUE
#elif TEST_PART == 2
#define T_ALL   T_MUTEX
#elif TEST_PART == 3
#define T_ALL   T_SEM
#elif TEST_PART == 4
#define T_ALL   T_TIMER
#elif TEST_PART == 5
#define T_ALL   T_NOTIFY
#elif TEST_PART == 6
#define T_ALL   T_DYNTASK
#else
#define T_ALL   (T_QUEUE | T_MUTEX | T_SEM | T_TIMER | T_NOTIFY | T_DYNTASK)
#endif

static QueueHandle_t     g_q;
static SemaphoreHandle_t g_mtx;
static SemaphoreHandle_t g_sem;
static TaskHandle_t      g_notify_tsk;
static volatile uint32_t g_ctr;       /* shared mutex counter */
static volatile uint32_t g_tmr_fired; /* timer callback count */
static volatile uint32_t g_notify_rcv;
static TimerHandle_t     g_t5t;       /* T5 periodic timer (stop after test) */

/*-----------------------------------------------------------*/
/* T1: Queue — producer→consumer                              */
/*-----------------------------------------------------------*/
static void t1_prod(void *pv) {
    (void)pv;
    UART_TX = 'p';  /* diag */
    uint32_t i;
    for (i = 0; i < 8; i++) {
        if (xQueueSend(g_q, &i, pdMS_TO_TICKS(200)) != pdPASS)
            g_errors |= T_QUEUE;
    }
    g_done |= T_QUEUE;
    vTaskDelete(NULL);
}
static void t1_cons(void *pv) {
    (void)pv;
    UART_TX = 'c';  /* diag */
    uint32_t v, exp = 0;
    int i;
    for (i = 0; i < 8; i++) {
        if (xQueueReceive(g_q, &v, pdMS_TO_TICKS(300)) != pdPASS) { g_errors |= T_QUEUE; break; }
        if (v != exp) { g_errors |= T_QUEUE; }
        exp++;
    }
    vTaskDelete(NULL);
}

/*-----------------------------------------------------------*/
/* T2: Mutex — protected counter (2 tasks × 5 = 10 total)     */
/*-----------------------------------------------------------*/
static void t2_worker(void *pv) {
    UART_TX = (char)(uintptr_t)pv;  /* diag: 'a' or 'b' */
    int i;
    for (i = 0; i < 5; i++) {
        if (xSemaphoreTake(g_mtx, pdMS_TO_TICKS(100)) != pdPASS) { g_errors |= T_MUTEX; goto out; }
        g_ctr++;
        xSemaphoreGive(g_mtx);
        vTaskDelay(pdMS_TO_TICKS(10));
    }
out:
    g_done |= T_MUTEX;
    vTaskDelete(NULL);
}

/*-----------------------------------------------------------*/
/* T3: Counting Semaphore — 4 workers, 3 slots                */
/*-----------------------------------------------------------*/
static void t3_worker(void *pv) {
    UART_TX = (char)(uintptr_t)pv;  /* diag: '0','1','2' */
    if (xSemaphoreTake(g_sem, pdMS_TO_TICKS(100)) != pdPASS) { g_errors |= T_SEM; goto out; }
    vTaskDelay(pdMS_TO_TICKS(30));
    xSemaphoreGive(g_sem);
out:
    g_done |= T_SEM;
    vTaskDelete(NULL);
}

/*-----------------------------------------------------------*/
/* T4: One-shot timer                                         */
/*-----------------------------------------------------------*/
static void t4_cb(TimerHandle_t x) { (void)x; g_tmr_fired++; }

static void t4_task(void *pv) {
    (void)pv;
    UART_TX = '4';  /* diag */
    TimerHandle_t t = xTimerCreate("t4", pdMS_TO_TICKS(20), pdFALSE, (void*)0, t4_cb);
    if (!t) { g_errors |= T_TIMER; g_done |= T_TIMER; vTaskDelete(NULL); return; }
    g_tmr_fired = 0;
    xTimerStart(t, pdMS_TO_TICKS(50));
    vTaskDelay(pdMS_TO_TICKS(80));
    if (g_tmr_fired == 0) g_errors |= T_TIMER;
    xTimerDelete(t, pdMS_TO_TICKS(10));
    g_done |= T_TIMER;
    vTaskDelete(NULL);
}

/*-----------------------------------------------------------*/
/* T5: Task notification from periodic timer ISR              */
/*-----------------------------------------------------------*/
static void t5_cb(TimerHandle_t x) {
    (void)x;
    BaseType_t w = pdFALSE;
    vTaskNotifyGiveFromISR(g_notify_tsk, &w);
    portYIELD_FROM_ISR(w);
}
static void t5_task(void *pv) {
    (void)pv;
    UART_TX = '5';  /* diag */
    uint32_t b = ulTaskNotifyTake(pdTRUE, pdMS_TO_TICKS(500));
    if (b == 0) g_errors |= T_NOTIFY;
    else g_notify_rcv = b;
    g_done |= T_NOTIFY;
    vTaskDelete(NULL);
}

/*-----------------------------------------------------------*/
/* T6: Dynamic task create/delete                             */
/*-----------------------------------------------------------*/
static void t6_child(void *pv) {
    *(uint32_t*)pv = 0xDEADBEEF;
    g_done |= T_DYNTASK;
    vTaskDelete(NULL);
}
static void t6_parent(void *pv) {
    (void)pv;
    UART_TX = '6';  /* diag */
    uint32_t f = 0;
    TaskHandle_t c = NULL;
    if (xTaskCreate(t6_child, "ch", configMINIMAL_STACK_SIZE, &f, configMAX_PRIORITIES-1, &c) != pdPASS)
        { g_errors |= T_DYNTASK; g_done |= T_DYNTASK; vTaskDelete(NULL); return; }
    vTaskDelay(pdMS_TO_TICKS(100));
    if (f != 0xDEADBEEF) g_errors |= T_DYNTASK;
    vTaskDelete(NULL);
}

/*-----------------------------------------------------------*/
/* Heartbeat — blink LED fast to confirm scheduler is alive    */
/*-----------------------------------------------------------*/
#define GPIO_REG  (*(volatile uint32_t*)0x10000000)

static void vLEDHeartbeat(void *pv) {
    (void)pv;
    uint32_t led = 0;
    for (;;) {
        led ^= 1;
        GPIO_REG = led;
        vTaskDelay(pdMS_TO_TICKS(200));
    }
}

/*-----------------------------------------------------------*/
/* Monitor — aggregate results, report via UART + tohost       */
/*-----------------------------------------------------------*/
static void t_monitor(void *pv) {
    (void)pv;
    UART_TX = 'M';  /* diag */
    int i;
    for (i = 0; i < 200; i++) {
        if (g_done == T_ALL) break;
        vTaskDelay(pdMS_TO_TICKS(50));
    }
    uint32_t d = g_done, e = g_errors;
    /* Extra checks only for the active part */
 #if TEST_PART == 2 || TEST_PART >= 7
    if (g_ctr != 10)        e |= T_MUTEX;
 #endif
 #if TEST_PART == 4 || TEST_PART >= 7
    if (g_tmr_fired == 0)   e |= T_TIMER;
 #endif
 #if TEST_PART == 5 || TEST_PART >= 7
    if (g_notify_rcv == 0)  e |= T_NOTIFY;
 #endif

#if 0
    /* full report — disabled to avoid APB UART long-string freeze */
    uart_puts("\r\n========================================\r\n");
    uart_puts(" CFRV32 FreeRTOS Advanced Test Results\r\n");
    uart_puts("========================================\r\n");
    uart_puts(" T1 Queue:         "); uart_puts((e & T_QUEUE)   ? "FAIL\r\n" : "PASS\r\n");
    uart_puts(" T2 Mutex:         "); uart_puts((e & T_MUTEX)   ? "FAIL\r\n" : "PASS\r\n");
    uart_puts(" T3 Semaphore:     "); uart_puts((e & T_SEM)     ? "FAIL\r\n" : "PASS\r\n");
    uart_puts(" T4 Timer:         "); uart_puts((e & T_TIMER)   ? "FAIL\r\n" : "PASS\r\n");
    uart_puts(" T5 Notification:  "); uart_puts((e & T_NOTIFY)  ? "FAIL\r\n" : "PASS\r\n");
    uart_puts(" T6 Dynamic Task:  "); uart_puts((e & T_DYNTASK) ? "FAIL\r\n" : "PASS\r\n");
    uart_puts("----------------------------------------\r\n");
    if (e == 0 && d == T_ALL) {
        uart_puts(" ALL TESTS PASSED\r\n");
    } else {
        uart_puts(" ERRORS: "); uart_putx(e);
        uart_puts("  DONE: ");  uart_putx(d);
        uart_puts("\r\n");
    }
#endif

    /* Minimal output: 'P' = all pass, 'F' + hex done bits = failure */
    if (e == 0 && d == T_ALL) {
        UART_TX = 'P';
    } else {
        UART_TX = 'F';
        UART_TX = '0' + (d & 0xF);
    }
    UART_TX = '\r'; UART_TX = '\n';

    /* Stop T5 periodic timer if running, so heartbeat task can run */
    if (g_t5t != NULL) {
        xTimerStop(g_t5t, pdMS_TO_TICKS(10));
        xTimerDelete(g_t5t, pdMS_TO_TICKS(10));
        g_t5t = NULL;
    }

    TOHOST_ADDR = (e == 0 && d == T_ALL) ? 0 : (e ? e : 0xDEAD);
    vTaskDelete(NULL);
}

/*-----------------------------------------------------------*/
/* main                                                        */
/*-----------------------------------------------------------*/
#define RUN_TESTS 1   /* set to 1 to enable test tasks */

int main(void) {
    UART_TX = 'S'; UART_TX = '\r'; UART_TX = '\n';   /* boot marker */

#if RUN_TESTS
 #if TEST_PART == 1
    g_q = xQueueCreate(8, sizeof(uint32_t));
    UART_TX = '0' + (g_q ? 1 : 0); UART_TX = '\r'; UART_TX = '\n';
    xTaskCreate(t1_prod, "p", configMINIMAL_STACK_SIZE, NULL, 3, NULL);
    xTaskCreate(t1_cons, "c", configMINIMAL_STACK_SIZE, NULL, 2, NULL);
 #elif TEST_PART == 2
    g_mtx = xSemaphoreCreateMutex();
    UART_TX = '0' + (g_mtx ? 1 : 0); UART_TX = '\r'; UART_TX = '\n';
    xTaskCreate(t2_worker, "a", configMINIMAL_STACK_SIZE, (void*)'a', 1, NULL);
    xTaskCreate(t2_worker, "b", configMINIMAL_STACK_SIZE, (void*)'b', 1, NULL);
 #elif TEST_PART == 3
    g_sem = xSemaphoreCreateCounting(3, 3);
    UART_TX = '0' + (g_sem ? 1 : 0); UART_TX = '\r'; UART_TX = '\n';
    xTaskCreate(t3_worker, "w0", configMINIMAL_STACK_SIZE, (void*)'0', 1, NULL);
    xTaskCreate(t3_worker, "w1", configMINIMAL_STACK_SIZE, (void*)'1', 1, NULL);
 #elif TEST_PART == 4
    UART_TX = '4'; UART_TX = '\r'; UART_TX = '\n';
    xTaskCreate(t4_task, "t4", configMINIMAL_STACK_SIZE, NULL, 2, NULL);
 #elif TEST_PART == 5
    g_t5t = xTimerCreate("t5", pdMS_TO_TICKS(40), pdTRUE, (void*)0, t5_cb);
    configASSERT(g_t5t);
    UART_TX = '0' + (g_t5t ? 1 : 0); UART_TX = '\r'; UART_TX = '\n';
    xTaskCreate(t5_task, "t5", configMINIMAL_STACK_SIZE, NULL, 2, &g_notify_tsk);
 #elif TEST_PART == 6
    UART_TX = '6'; UART_TX = '\r'; UART_TX = '\n';
    xTaskCreate(t6_parent, "t6", configMINIMAL_STACK_SIZE, NULL, 1, NULL);
 #else /* TEST_PART == 7: all tests */
    g_q   = xQueueCreate(8, sizeof(uint32_t));
    g_mtx = xSemaphoreCreateMutex();
    g_sem = xSemaphoreCreateCounting(3, 3);
    g_t5t = xTimerCreate("t5", pdMS_TO_TICKS(40), pdTRUE, (void*)0, t5_cb);
    configASSERT(g_t5t);
    UART_TX = 'A'; UART_TX = '\r'; UART_TX = '\n';  /* All tests */
    xTaskCreate(t1_prod,   "p",  configMINIMAL_STACK_SIZE, NULL, 3, NULL);
    xTaskCreate(t1_cons,   "c",  configMINIMAL_STACK_SIZE, NULL, 2, NULL);
    xTaskCreate(t2_worker, "a",  configMINIMAL_STACK_SIZE, (void*)'a', 1, NULL);
    xTaskCreate(t2_worker, "b",  configMINIMAL_STACK_SIZE, (void*)'b', 1, NULL);
    xTaskCreate(t3_worker, "w0", configMINIMAL_STACK_SIZE, (void*)'0', 1, NULL);
    xTaskCreate(t3_worker, "w1", configMINIMAL_STACK_SIZE, (void*)'1', 1, NULL);
    xTaskCreate(t4_task,   "t4", configMINIMAL_STACK_SIZE, NULL, 2, NULL);
    xTaskCreate(t5_task,   "t5", configMINIMAL_STACK_SIZE, NULL, 2, &g_notify_tsk);
    xTaskCreate(t6_parent, "t6", configMINIMAL_STACK_SIZE, NULL, 1, NULL);
 #endif
#endif /* RUN_TESTS */

    xTaskCreate(t_monitor, "M",  configMINIMAL_STACK_SIZE, NULL, configMAX_PRIORITIES-1, NULL);

    /* heartbeat: blip LED every 200ms to confirm scheduler is alive */
    xTaskCreate(vLEDHeartbeat, "H", configMINIMAL_STACK_SIZE, NULL, configMAX_PRIORITIES-2, NULL);

    UART_TX = 'K'; UART_TX = '\r'; UART_TX = '\n';
#if RUN_TESTS && (TEST_PART == 5 || TEST_PART >= 7)
    xTimerStart(g_t5t, pdMS_TO_TICKS(10));
#endif
    UART_TX = 'T'; UART_TX = '\r'; UART_TX = '\n';
    vTaskStartScheduler();

    TOHOST_ADDR = 0xFFFF;
    for (;;);
    return 0;
}
