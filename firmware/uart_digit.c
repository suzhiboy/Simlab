#include <stdint.h>

#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define USART1_SR REG(0x40013800)
#define USART1_DR REG(0x40013804)
#define GPIOA_ODR REG(0x4001080c)

// PA0..PA6 drive segments a..g on a common-cathode display.
static const uint8_t digits[] = {0x3f,0x06,0x5b,0x4f,0x66,0x6d,0x7d,0x07,0x7f,0x6f};

static void put(uint8_t byte) {
    while (!(USART1_SR & (1u << 7))) {}
    USART1_DR = byte;
}

__attribute__((noreturn)) void Reset_Handler(void) {
    REG(0x40021018) = (1u << 2) | (1u << 14);
    REG(0x40010800) = 0x42222222;
    REG(0x40010804) = 0x444444b4;
    GPIOA_ODR = digits[0];
    REG(0x40013808) = 69;
    REG(0x4001380c) = 0x200c;
    for (const char *s = "DIGIT 0\r\n"; *s; ++s) put(*s);
    for (;;) {
        while (!(USART1_SR & (1u << 5))) {}
        const uint8_t input = (uint8_t)USART1_DR;
        if (input == '\n' || input == '\r') continue;
        if (input >= '0' && input <= '9') {
            GPIOA_ODR = digits[input - '0'];
            put(input);
        } else {
            put('?');
        }
        put('\r');
        put('\n');
    }
}
