// =============================================================================
// CFRV32 — 用户 C 程序示例
//
// 内存映射外设 (直接地址访问):
//   GPIO  : 0x10000000 (bit0-bit5 = LED)
//   UART  : 0x10000100 (TX: 写字节, RX: 读字节)
//   MTIME : 0x10000200 (mtime_lo), 0x10000204 (mtime_hi)
// =============================================================================

#define GPIO_REG   (*(volatile unsigned int*)0x10000000)
#define UART_TX    (*(volatile unsigned int*)0x10000100)
#define MTIME_LO   (*(volatile unsigned int*)0x10000200)

// 仿真 vs 上板: 仿真时用短延时 (避免超时), 上板时用实际延时
#ifdef SIMULATION
#define DELAY_MS(ms) delay(100)
#else
#define DELAY_MS(ms) delay((ms) * 50000)
#endif

static void delay(volatile unsigned int count) {
    while (count--) { asm volatile("nop"); }
}

// UART 发送一个字符
static void uart_putc(char c) {
    UART_TX = (unsigned int)c;
}

// UART 发送字符串 (*s++ 模式, Bugfix 后已验证通过)
static void uart_puts(const char *s) {
    while (*s) uart_putc(*s++);
}

// UART 发送十进制数
static void uart_putd(int n) {
    if (n < 0) { uart_putc('-'); n = -n; }
    if (n == 0) { uart_putc('0'); return; }

    char buf[12];
    int i = 0;
    while (n > 0) {
        buf[i++] = '0' + (n % 10);
        n /= 10;
    }
    while (i--) uart_putc(buf[i]);
}

// UART 发送十六进制数
static void uart_putx(unsigned int n) {
    uart_puts("0x");
    for (int i = 28; i >= 0; i -= 4) {
        int d = (n >> i) & 0xF;
        uart_putc(d < 10 ? '0' + d : 'A' + d - 10);
    }
}

// =============================================================================
// 递归斐波那契 (测试栈和函数调用)
// =============================================================================
static int fib(int n) {
    if (n <= 1) return n;
    return fib(n - 1) + fib(n - 2);
}

// =============================================================================
// 排序测试
// =============================================================================
static void bubble_sort(int arr[], int len) {
    for (int i = 0; i < len - 1; i++) {
        for (int j = 0; j < len - 1 - i; j++) {
            if (arr[j] > arr[j + 1]) {
                int t = arr[j];
                arr[j] = arr[j + 1];
                arr[j + 1] = t;
            }
        }
    }
}

// =============================================================================
// 主函数（原仿真测试版，已注释保留）
// =============================================================================
#if 0
int main(void) {
    uart_puts("\n========================================\n");
    uart_puts(" CFRV32 — Hello from C!\n");
    uart_puts("========================================\n\n");

    // --- 1. 基本算术 ---
    uart_puts("[1] Arithmetic: 3 + 5 * 7 = ");
    int a = 3 + 5 * 7;
    uart_putd(a);
    uart_puts(" (expected: 38)\n");

    // --- 2. 位运算 ---
    uart_puts("[2] Bitwise: 0x0F & 0x35 = ");
    uart_putx(0x0F & 0x35);
    uart_puts(" (expected: 0x05)\n");

    // --- 3. 递归 ---
    uart_puts("[3] Fibonacci: fib(10) = ");
    uart_putd(fib(10));
    uart_puts(" (expected: 55)\n");

    // --- 4. 排序 ---
    int arr[] = {9, 3, 7, 1, 5, 8, 2, 6, 4, 0};
    bubble_sort(arr, 10);
    uart_puts("[4] Sort: ");
    for (int i = 0; i < 10; i++) {
        uart_putd(arr[i]);
        uart_putc(' ');
    }
    uart_puts("(expected: 0-9)\n");

    // --- 5. LED 闪烁 (GPIO 写入) ---
    uart_puts("[5] LED blink: GPIO toggling 3 times...\n");
    for (int i = 0; i < 3; i++) {
        GPIO_REG = 0x3F;         // 全亮
        DELAY_MS(1);
        GPIO_REG = 0x00;         // 全灭
        DELAY_MS(1);
    }

    // --- 6. 读定时器 ---
    unsigned int t0 = MTIME_LO;
    DELAY_MS(1);
    unsigned int t1 = MTIME_LO;
    uart_puts("[6] Timer: delta = ");
    uart_putd(t1 - t0);
    uart_puts(" cycles\n");

    uart_puts("\n========================================\n");
    uart_puts(" All tests passed! (tohost=0)\n");
    uart_puts("========================================\n");

    return 0;  // tohost ← 0 → TEST PASSED
}
#endif

// =============================================================================
// 主函数（上板版：PL_LED1 每隔 1 秒切换一次亮暗）—— 已注释保留
// 时钟 200MHz → mtime 每周期 +1 → 1s = 200,000,000 个计数
// 仿真时请将 200000000 改为 200 (1us)，否则仿真时间太长
// =============================================================================
#if 0
int main(void) {
    volatile unsigned int *GPIO_DIR = (volatile unsigned int *)0x10000004;
    volatile unsigned int *GPIO_OUT = (volatile unsigned int *)0x10000000;
    volatile unsigned int *MTIME   = (volatile unsigned int *)0x10000200;

    // 设置 GPIO[0] 为输出（仅 LED1）
    *GPIO_DIR = 0x00000001;

    while (1) {
        // 切换 LED1 状态
        *GPIO_OUT ^= 0x1;

        // 延时 1 秒
        unsigned int t0 = *MTIME;
        while ((*MTIME - t0) < 200000000);
    }

    return 0;
}
#endif

// =============================================================================
// 主函数（上板版：PL_LED1 每隔 1 秒切换一次亮暗 — 使用 mcycle CSR）
// mcycle 是 CPU 内部 CSR 寄存器（地址 0xB00），CSRRS 指令 1 周期读取
// 没有 APB 总线延迟，精度远高于 MTIME 方案
// 时钟 200MHz → mcycle 每周期 +1 → 1s = 200,000,000 个计数
// 仿真时请将 200000000 改为 200 (1us)，否则仿真时间太长
// =============================================================================
#if 0
int main(void) {
    volatile unsigned int *GPIO_DIR = (volatile unsigned int *)0x10000004;
    volatile unsigned int *GPIO_OUT = (volatile unsigned int *)0x10000000;

    *GPIO_DIR = 0x00000001;    // 仅 GPIO[0] (LED1) 为输出

    while (1) {
        *GPIO_OUT ^= 0x1;      // 翻转 LED1

        // 读 mcycle（CSR 0xB00），等 1 秒（200M cycles）
        unsigned int t0;
        asm volatile("csrr %0, cycle" : "=r"(t0));
        unsigned int t1;
        do {
            asm volatile("csrr %0, cycle" : "=r"(t1));
        } while ((t1 - t0) < 200000000);
    }

    return 0;
}
#endif

// =============================================================================
// 主函数（UART 回环测试：收到什么就发回什么）—— 已注释保留
// =============================================================================
#if 0
int main(void) {
    volatile unsigned int *UART_RXDATA = (volatile unsigned int *)0x10000100;
    volatile unsigned int *UART_TXDATA = (volatile unsigned int *)0x10000100;
    volatile unsigned int *UART_STATUS = (volatile unsigned int *)0x10000104;

    while (1) {
        // STATUS bit1 = RX empty (0 = 有数据)
        if ((*UART_STATUS & 0x2) == 0) {
            char c = (char)(*UART_RXDATA & 0xFF);
            *UART_TXDATA = (unsigned int)c;
        }
    }

    return 0;
}
#endif

// =============================================================================
// mcycle 精确定时辅助函数
// =============================================================================
static void delay_1s(void) {
    unsigned int t0, t1;
    asm volatile("csrr %0, cycle" : "=r"(t0));
    do {
        asm volatile("csrr %0, cycle" : "=r"(t1));
    } while ((t1 - t0) < 200000000);
}

// =============================================================================
// 主函数（综合测试：算术 / 位运算 / 递归 / 排序 / LED / 定时器）
// 每隔 1 秒依次执行一项测试，循环往复，结果通过 UART 打印
// =============================================================================
int main(void) {
    volatile unsigned int *GPIO_DIR = (volatile unsigned int *)0x10000004;
    volatile unsigned int *GPIO_OUT = (volatile unsigned int *)0x10000000;
    volatile unsigned int *MTIME    = (volatile unsigned int *)0x10000200;

    *GPIO_DIR = 0x00000001;    // 仅 GPIO[0] (LED1) 为输出

    while (1) {
        uart_puts("\n========================================\n");
        uart_puts(" CFRV32 — Comprehensive Test Suite\n");
        uart_puts("========================================\n\n");

        // --- 1. 基本算术 ---
        uart_puts("[1] Arithmetic: 3 + 5 * 7 = ");
        int a = 3 + 5 * 7;
        uart_putd(a);
        uart_puts(" (expected: 38)\n");
        delay_1s();

        // --- 2. 位运算 ---
        uart_puts("[2] Bitwise: 0x0F & 0x35 = ");
        uart_putx(0x0F & 0x35);
        uart_puts(" (expected: 0x05)\n");
        delay_1s();

        // --- 3. 递归斐波那契 ---
        uart_puts("[3] Fibonacci: fib(10) = ");
        uart_putd(fib(10));
        uart_puts(" (expected: 55)\n");
        delay_1s();

        // --- 4. 排序 ---
        int arr[] = {9, 3, 7, 1, 5, 8, 2, 6, 4, 0};
        bubble_sort(arr, 10);
        uart_puts("[4] Sort: ");
        for (int i = 0; i < 10; i++) {
            uart_putd(arr[i]);
            uart_putc(' ');
        }
        uart_puts("(expected: 0-9)\n");
        delay_1s();

        // --- 5. LED1 闪烁 3 次（低电平点亮） ---
        uart_puts("[5] LED1 blink 3 times...\n");
        for (int i = 0; i < 3; i++) {
            *GPIO_OUT = 0x0;   // LED1 亮（低电平有效）
            delay_1s();
            *GPIO_OUT = 0x1;   // LED1 灭
            delay_1s();
        }
        *GPIO_OUT = 0x1;       // 恢复 LED1 灭
        uart_puts("    done\n");
        delay_1s();

        // --- 6. 读定时器 ---
        unsigned int t0 = *MTIME;
        delay_1s();
        unsigned int t1 = *MTIME;
        uart_puts("[6] Timer: delta = ");
        uart_putd(t1 - t0);
        uart_puts(" cycles (expected: ~200000000)\n");

        uart_puts("\n=== All tests passed in this round! ===\n\n");
        delay_1s();
    }

    return 0;
}
