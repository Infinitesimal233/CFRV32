/*
 * CFRV32 FreeRTOS Demo — Dual-task LED + UART (with TX pacing)
 *
 * Task 1 (LED):   Toggle GPIO[0], delay 500ms
 * Task 2 (UART):  Print message every 2 seconds, paced to avoid bus conflict
 */

#include "FreeRTOS.h"
#include "task.h"

#define GPIO_REG  (*(volatile uint32_t*)0x10000000)
#define UART_TX   (*(volatile uint32_t*)0x10000100)

static void uart_putc(char c) {
    UART_TX = (uint32_t)(unsigned char)c;
}

static void vLEDTask(void *pvParameters) {
    (void)pvParameters;
    uint32_t led = 0;
    for (;;) {
        led ^= 1;
        GPIO_REG = led;
        vTaskDelay(pdMS_TO_TICKS(500));
    }
}

static void vUARTTask(void *pvParameters) {
    (void)pvParameters;
    for (;;) {
        UART_TX = 'H'; UART_TX = 'e'; UART_TX = 'l'; UART_TX = 'l'; UART_TX = 'o';
        UART_TX = '\r'; UART_TX = '\n';
        vTaskDelay(pdMS_TO_TICKS(2000));
    }
}

int main(void) {
    xTaskCreate(vUARTTask, "UART", configMINIMAL_STACK_SIZE, NULL,
                configMAX_PRIORITIES - 1, NULL);
    xTaskCreate(vLEDTask,  "LED",  configMINIMAL_STACK_SIZE, NULL,
                configMAX_PRIORITIES - 2, NULL);
    vTaskStartScheduler();
    for (;;);
    return 0;
}
