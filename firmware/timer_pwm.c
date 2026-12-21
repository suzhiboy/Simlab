/* STM32F103C8, HSI 8 MHz. No SDK or startup library required.
 * TIM2 CH1 on PA0: 1 kHz. SysTick changes duty every 500 ms.
 * TIM3 update: 250 ms, PC13 active low. The main loop sleeps between IRQs.
 */
#include <stdint.h>
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define TIM2 0x40000000u
#define TIM3 0x40000400u
#define TIM4 0x40000800u
#define GPIOC_ODR REG(0x4001100c)
#define LED (1u << 13)
#define TICKS REG(0x20000000)
#define DUTY REG(0x20000004)
#define WAKEUPS REG(0x20000008)
#define SYST_CSR REG(0xe000e010)
#define SYST_RVR REG(0xe000e014)
#define SYST_CVR REG(0xe000e018)
#define NVIC_ISER REG(0xe000e100)
#define UART_DR REG(0x40013804)

static void uart(const char *s) {
    while (*s) {
        while (!(REG(0x40013800) & 0x80u)) {}
        UART_DR = (uint8_t)*s++;
    }
}

void SysTick_Handler(void) {
    if (++TICKS == 500) {
        TICKS = 0;
        DUTY = DUTY == 750 ? 250 : DUTY + 250;
        REG(TIM2+0x34) = DUTY;
    }
}

void TIM3_IRQHandler(void) {
    REG(TIM3+0x10) = 0;
    GPIOC_ODR ^= LED;
    uart((GPIOC_ODR & LED) ? "LED OFF\r\n" : "LED ON\r\n");
}

// The linker supplies vector words 0 and 1.
__attribute__((used,section(".interrupt_vectors")))
void (* const exceptions[45])(void) = {
    [15-2] = SysTick_Handler,
    [16+29-2] = TIM3_IRQHandler
};

__attribute__((noreturn)) void Reset_Handler(void) {
    TICKS = WAKEUPS = 0;
    DUTY = 250;
    REG(0x40021018) = (1u<<2) | (1u<<4) | (1u<<14);
    REG(0x4002101c) = 3; // TIM2, TIM3
    GPIOC_ODR = LED;
    REG(0x40011004) = 0x44244444;
    REG(0x40010800) = 0x4444444b; // PA0 alternate push-pull
    REG(0x40010804) = 0x444444b4; // PA9 USART1_TX
    REG(0x40013808) = 69;
    REG(0x4001380c) = 0x2008;
    uart("TIM2 CH1 / PA0   1 kHz\r\n");

    REG(TIM2+0x28) = 7;
    REG(TIM2+0x2c) = 999;
    REG(TIM2+0x18) = 0x68; // OC1M=PWM1, preload CCR1
    REG(TIM2+0x34) = DUTY;
    REG(TIM2+0x20) = 1;
    REG(TIM2+0x14) = 1;
    REG(TIM2+0x10) = 0;
    REG(TIM2) = 0x81;

    REG(TIM3+0x28) = 799;
    REG(TIM3+0x2c) = 2499;
    REG(TIM3+0x14) = 1;
    REG(TIM3+0x10) = 0;
    REG(TIM3+0x0c) = 1;
    NVIC_ISER = 1u<<29;
    REG(TIM3) = 1;

    SYST_RVR = 7999;
    SYST_CVR = 0;
    SYST_CSR = 7;
    for (;;) {
        __asm__ volatile("wfi" ::: "memory");
        ++WAKEUPS;
    }
}
