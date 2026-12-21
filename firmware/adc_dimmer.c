// ADC1_IN3 on PA3, TIM2_CH1 on PA0. Software conversion every millisecond.
#include <stdint.h>
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define ADC_SR REG(0x40012400)
#define ADC_CR2 REG(0x40012408)
#define ADC_DR REG(0x4001244c)
#define TIM2_CCR1 REG(0x40000034)
#define SAMPLE REG(0x20000000)

void SysTick_Handler(void) {
    ADC_CR2 |= 1u<<22;
    while (!(ADC_SR & 2)) {}
    SAMPLE = ADC_DR;
    TIM2_CCR1 = (SAMPLE*1000u+2047u)/4095u;
}

__attribute__((used,section(".interrupt_vectors")))
void (* const exceptions[14])(void) = { [13] = SysTick_Handler };

__attribute__((noreturn)) void Reset_Handler(void) {
    SAMPLE = 0;
    REG(0x40021018) = (1u<<2) | (1u<<9);
    REG(0x4002101c) = 1;
    REG(0x40010800) = 0x4444044b;
    REG(0x40000028) = 7;
    REG(0x4000002c) = 999;
    REG(0x40000018) = 0x68;
    REG(0x40000020) = 1;
    REG(0x40000014) = 1;
    REG(0x40000000) = 0x81;
    REG(0x40012434) = 3;
    ADC_CR2 = (7u<<17) | (1u<<20) | 1;
    REG(0xe000e014) = 7999;
    REG(0xe000e018) = 0;
    REG(0xe000e010) = 7;
    for (;;) __asm__ volatile("wfi" ::: "memory");
}
