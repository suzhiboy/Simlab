#include <stdint.h>

#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define USART1_SR REG(0x40013800)
#define USART1_DR REG(0x40013804)
#define PC13 (1u << 13)
#define GPIOC_ODR REG(0x4001100c)

static void reply(const char *s) {
    while (*s) {
        while (!(USART1_SR & (1u << 7))) {}
        USART1_DR = (uint8_t)*s++;
    }
}

__attribute__((noreturn)) void Reset_Handler(void) {
    REG(0x40021018) = (1u << 2) | (1u << 4) | (1u << 14);
    GPIOC_ODR = PC13;
    REG(0x40011004) = 0x44244444;
    REG(0x40010804) = 0x444444b4;
    REG(0x40013808) = 69;
    REG(0x4001380c) = 0x200c;  // UE, TE, RE
    reply("READY\r\n");
    for (;;) {
        while (!(USART1_SR & (1u << 5))) {}
        const uint8_t command = (uint8_t)USART1_DR;
        if (command == '\r' || command == '\n') continue;
        if (command == '1') GPIOC_ODR &= ~PC13;
        else if (command == '0') GPIOC_ODR |= PC13;
        else if (command != '?') {
            reply("ERR\r\n");
            continue;
        }
        reply((GPIOC_ODR & PC13) ? "LED OFF\r\n" : "LED ON\r\n");
    }
}
