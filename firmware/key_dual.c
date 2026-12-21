// Active-low PA0 turns the LED on, PA1 turns it off.
#include <stdint.h>
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define GPIOC_BSRR REG(0x40011010)
#define EXTI_PR REG(0x40010414)
#define LED (1u << 13)

void EXTI0_IRQHandler(void) {
    EXTI_PR = 1;
    GPIOC_BSRR = LED << 16;
}

void EXTI1_IRQHandler(void) {
    EXTI_PR = 2;
    GPIOC_BSRR = LED;
}

__attribute__((used,section(".interrupt_vectors")))
void (* const exceptions[22])(void) = {
    [20] = EXTI0_IRQHandler, [21] = EXTI1_IRQHandler
};

__attribute__((noreturn)) void Reset_Handler(void) {
    REG(0x40021018) = 1 | (1u<<2) | (1u<<4);
    REG(0x4001080c) = 3;
    REG(0x40010800) = 0x44444488;
    GPIOC_BSRR = LED;
    REG(0x40011004) = 0x44244444;
    REG(0x40010008) = 0;
    REG(0x4001040c) = 3;
    EXTI_PR = 3;
    REG(0x40010400) = 3;
    REG(0xe000e100) = (1u<<6) | (1u<<7);
    for (;;) __asm__ volatile("wfi" ::: "memory");
}
