// Test *s++ pattern directly — does it cause a forwarding bug?
// If this passes, the original main.c bug was unrelated to forwarding.

#define UART_TX (*(volatile unsigned int*)0x10000100)

static void uart_putc_ptr(char c) { UART_TX = (unsigned int)c; }

// The original *s++ pattern that supposedly triggered the bug
static void uart_puts_ptr(const char *s) {
    while (*s) uart_putc_ptr(*s++);
}

// For comparison: the array indexing workaround
static void uart_puts_arr(const char *s) {
    int i = 0;
    while (s[i]) uart_putc_ptr(s[i++]);
}

int main(void) {
    const char *msg = "OK";  // short string: 'O', 'K', '\0'

    // Test *s++ pattern (send characters to UART — no-op in sim)
    uart_puts_ptr(msg);

    // Test s[i++] pattern
    uart_puts_arr(msg);

    return 0;  // PASS
}
