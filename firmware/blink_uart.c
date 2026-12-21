/*
 * Standalone STM32F103C8 Cortex-M3 smoke firmware, not a host-side LED timer.
 * Flash starts with MSP/Thumb reset words supplied by stm32f103.ld.
 * No C runtime, interrupts or vendor SDK. Reset initializes the counter.
 */
#include <stdint.h>

#define REG32(address) (*(volatile uint32_t *)(uintptr_t)(address))
#define RCC_APB2ENR  REG32(0x40021018u)
#define GPIOA_CRH    REG32(0x40010804u)
#define GPIOC_CRH    REG32(0x40011004u)
#define GPIOC_ODR    REG32(0x4001100Cu)
#define USART1_SR    REG32(0x40013800u)
#define USART1_DR    REG32(0x40013804u)
#define USART1_BRR   REG32(0x40013808u)
#define USART1_CR1   REG32(0x4001380Cu)
#define LED_MASK     (1u << 13)
#define TXE          (1u << 7)

/* Named SRAM object for the debugger. Count each active-low LED pulse. */
volatile uint32_t blink_count;

/* At the simulator's nominal 72 instructions/us, each 2-instruction loop
 * contributes 2/72 us. The default is about 250 ms per half-period.
 * This is an instruction-budget model, not a calibrated hardware delay. */
#ifndef BLINK_PAIRS
#define BLINK_PAIRS 9000000u
#endif
_Static_assert(BLINK_PAIRS > 0 && BLINK_PAIRS <= 0xFFFFFFFFu, "invalid delay");

static void wait_half_period(void) {
    uint32_t remaining = BLINK_PAIRS;
    __asm__ volatile(
        "1: subs %[count], %[count], #1\n"
        "   bne 1b\n"
        : [count] "+l"(remaining) : : "cc", "memory");
}

static void uart_write(const char *text) {
    while (*text != '\0') {
        while ((USART1_SR & TXE) == 0u) { }
        USART1_DR = (uint8_t)*text++;
    }
}

__attribute__((noreturn))
void Reset_Handler(void) {
    blink_count = 0u;
    RCC_APB2ENR |= (1u << 2) | (1u << 4) | (1u << 14); /* GPIOA, GPIOC, USART1 */
    (void)RCC_APB2ENR;

    GPIOC_ODR |= LED_MASK;  /* pre-load OFF before enabling the active-low pin */
    GPIOC_CRH = (GPIOC_CRH & ~(0xFu << 20)) | (0x2u << 20); /* PC13: PP, 2 MHz */
    GPIOA_CRH = (GPIOA_CRH & ~(0xFu << 4))  | (0xBu << 4);  /* PA9: AF push-pull */

    /* A real F103 resets to 8 MHz HSI with APB2 /1. 8 MHz / 115200 ≈ 69.
     * The Phase 1 peripheral captures DR stores without UART baud timing. */
    USART1_BRR = 69u;
    USART1_CR1 = (1u << 13) | (1u << 3); /* UE | TE */

    for (;;) {
        blink_count++;
        GPIOC_ODR &= ~LED_MASK;
        uart_write("LED ON\r\n");
        wait_half_period();
        GPIOC_ODR |= LED_MASK;
        uart_write("LED OFF\r\n");
        wait_half_period();
    }
}
