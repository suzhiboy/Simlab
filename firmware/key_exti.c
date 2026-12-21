// Active-low A on PA0. Hold B (PA1) to mask bouncing edges for 20 ms.
#include <stdint.h>
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define GPIOA_IDR REG(0x40010808)
#define GPIOC_ODR REG(0x4001100c)
#define EXTI_IMR REG(0x40010400)
#define EXTI_PR REG(0x40010414)
#define SYST_CTRL REG(0xe000e010)
#define LED (1u << 13)

void SysTick_Handler(void) {
    SYST_CTRL = 0;
    EXTI_PR = 1;
    EXTI_IMR = 1;
}

void EXTI0_IRQHandler(void) {
    EXTI_PR = 1;
    GPIOC_ODR ^= LED;
    if (!(GPIOA_IDR & 2)) {
        EXTI_IMR = 0;
        REG(0xe000e018) = 0;
        SYST_CTRL = 7;
    }
}

__attribute__((used,section(".interrupt_vectors")))
void (* const exceptions[21])(void) = {
    [13] = SysTick_Handler, [20] = EXTI0_IRQHandler
};

__attribute__((noreturn)) void Reset_Handler(void) {
    REG(0x40021018) = 1 | (1u<<2) | (1u<<4);
    REG(0x4001080c) = 3;
    REG(0x40010800) = 0x44444488;
    GPIOC_ODR = LED;
    REG(0x40011004) = 0x44244444;
    REG(0x40010008) = 0;
    REG(0xe000e014) = 159999;  // 20 ms at 8 MHz
    REG(0x4001040c) = 1;
    EXTI_PR = 1;
    EXTI_IMR = 1;
    REG(0xe000e100) = 1u<<6;
    for (;;) __asm__ volatile("wfi" ::: "memory");
}
