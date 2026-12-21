// Negative and recovery cases. Each variant ends in a bounded-observation idle loop.
// No host timers: all transitions below are guest writes executed by Unicorn.
#include <stdint.h>
#define REG(addr) (*(volatile uint32_t *)(uintptr_t)(addr))
#define RCC_CR REG(0x40021000)
#define RCC_CFGR REG(0x40021004)
#define FLASH_ACR REG(0x40022000)
#define ENR REG(0x40021018)
#define RSTR REG(0x4002100c)
#define PC_H REG(0x40011004)
#define PC_ODR REG(0x4001100c)
#define PC_SET REG(0x40011010)
#define PC_CLEAR REG(0x40011014)
#define PA_H REG(0x40010804)
#define PB_L REG(0x40010c00)
#define MAPR REG(0x40010004)
#define CR1 REG(0x4001380c)
#define DR REG(0x40013804)
#define LED (1u << 13)
#define SERIAL (1u << 14)
#define GPIOC (1u << 4)
#define CONFIG (SERIAL | GPIOC | 0xdu)
#define OUTPUT 0x44244444u
#define TX_ON 0x2008u

__attribute__((noreturn)) void Reset_Handler(void) {
#if defined(STARTUP)
    // Request HSE before enabling it. SWS and the read-only ready bits must not lie.
    RCC_CFGR = 0xdu;
    RCC_CR |= (1u << 17) | (1u << 25);
    if ((RCC_CFGR & 12u) || (RCC_CR & 0x2020000u)) for (;;) {}
    RCC_CR |= 1u << 16;
    while (!(RCC_CR & (1u << 17)) || (RCC_CFGR & 12) != 4) {}
    FLASH_ACR = 0x12;
    if ((FLASH_ACR & 7) != 2) for (;;) {}
    RCC_CFGR = (7u << 18) | (1u << 16) | 1u;
    RCC_CR |= 1u << 24;
    while (!(RCC_CR & (1u << 25))) {}
    RCC_CFGR = (RCC_CFGR & ~3u) | 2u;
    while ((RCC_CFGR & 12u) != 8) {}
    RCC_CR &= ~((1u << 16) | (1u << 24));
    if ((RCC_CR & 0x3030000u) != 0x3030000u) for (;;) {}
#endif
#if defined(UART_POLL)
    // A status read without a clock cannot progress to a DR write.
    while (!(REG(0x40013800) & 0x80u)) {}
#elif defined(UART_RESET)
    ENR = CONFIG;
    RSTR = SERIAL;
    *(volatile uint8_t *)0x40013804 = 'x';
    RSTR = 0;
#endif
    ENR = CONFIG;
#if defined(NO_CLOCK)
    ENR = 0;
#elif defined(NO_GPIO_CLOCK)
    ENR &= ~GPIOC;
#elif defined(NO_UART_CLOCK)
    ENR &= ~SERIAL;
#endif

#if defined(INPUT_OD)
    PC_SET = LED;
    PC_H = 0x44644444u; // PC13 open-drain, initially released
    if (!(REG(0x40011008) & LED)) for (;;) {}
    PC_CLEAR = LED;
    if (REG(0x40011008) & LED) for (;;) {}
    PC_SET = LED;
    if (!(REG(0x40011008) & LED)) for (;;) {}
    PA_H = 0x444444b4u;
    CR1 = TX_ON;
    DR = 'Y';
#elif defined(MODES)
    PC_H = OUTPUT;                 // enable with reset ODR = 0
    PC_H = 0x44444444u;            // release
    PC_SET = LED;
    PC_H = 0x44b44444u;            // AF output must not follow ODR
    PC_CLEAR = LED;
    PC_H = 0x44644444u;            // open drain low
    PC_SET = LED;                  // open drain releases
    PC_H = OUTPUT;                 // preloaded high
    PC_SET = LED << 16;            // reset through BSRR
    PC_SET = (LED << 16) | LED;    // set wins
    PC_CLEAR = LED;
    RSTR = GPIOC;                  // release on reset
    PC_H = OUTPUT;                 // ignored while reset asserted
    RSTR = 0;
#elif defined(RECOVER)
    ENR = 0;
    PC_H = OUTPUT;
    PC_SET = LED;
    CR1 = TX_ON;
    ENR = CONFIG;
    PA_H = 0x444444b4u;
    DR = 'x';                      // CR1 write was gated
    if (PC_ODR == 0 && PC_H == 0x44444444u) PC_H = OUTPUT;
    CR1 = TX_ON;
    DR = 'A';
    ENR &= ~(GPIOC | SERIAL);
    PC_SET = LED;
    DR = 'x';
    ENR = CONFIG;
    if (PC_ODR == 0) PC_SET = LED;
    DR = 'B';
    CR1 = 0;
    DR = 'x';
    CR1 = TX_ON;
    RSTR = SERIAL;
    RSTR = 0;
    DR = 'x';
#else
    PC_SET = LED;                  // pre-load off as in the bundled example
#ifndef NO_MODE
    PC_H = OUTPUT;
#endif
    PC_CLEAR = LED;
    PC_ODR = LED;
#ifndef NO_TX_PIN
    PA_H = 0x444444b4u;
#endif
#ifdef REMAP
    MAPR = 1u << 2;
    CR1 = TX_ON;
    DR = 'x';
    PB_L = 0x4b444444u;
#endif
#if defined(NO_UE)
    CR1 = 8;
#elif defined(NO_TE)
    CR1 = 0x2000;
#elif !defined(NO_ENABLE)
    CR1 = TX_ON;
#endif
    DR = 'A';
    DR = 'B';
#endif
    for (;;) { __asm__ volatile("nop"); }
}
