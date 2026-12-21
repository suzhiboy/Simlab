#include <stdint.h>

#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define TIM3(off) REG(0x40000400u + (off))
#define DMA1(off) REG(0x40020000u + (off))
#define SAMPLES ((volatile uint16_t *)0x20000000u)
#define HALF_COUNT REG(0x20000080)
#define FULL_COUNT REG(0x20000084)

void DMA1_Channel1_IRQHandler(void) {
    uint32_t flags = DMA1(0);
    DMA1(4) = flags & 6;
    if (flags & 4) ++HALF_COUNT;
    if (flags & 2) ++FULL_COUNT;
}

__attribute__((used,section(".interrupt_vectors")))
void (*const vectors[26])(void) = { [25] = DMA1_Channel1_IRQHandler };

__attribute__((noreturn)) void Reset_Handler(void) {
    REG(0x40021014) |= 1;      // DMA1
    REG(0x40021018) = 0x204;   // GPIOA and ADC1
    REG(0x4002101c) = 2;       // TIM3
    REG(0x40010800) = 0x44440444; // PA3 analog
    HALF_COUNT = FULL_COUNT = 0;
    for (unsigned i=0; i<64; ++i) SAMPLES[i] = 0;
    DMA1(0x10) = 0x4001244c;  // ADC1_DR
    DMA1(0x14) = (uintptr_t)SAMPLES;
    DMA1(0x0c) = 64;
    DMA1(8) = 0x5a7;          // halfwords, MINC, circular, HTIE, TCIE, EN
    REG(0xe000e100) = 1u<<11;
    TIM3(0x28) = 7;           // 8 MHz / 8 / 1000 = 1 kHz
    TIM3(0x2c) = 999;
    TIM3(0x14) = 1;
    REG(0x40012434) = 3;
    REG(0x40012408) = 0x180101; // TIM3 TRGO, DMA, ADON
    TIM3(4) = 0x20;
    TIM3(0) = 1;
    for (;;) __asm__ volatile("wfi" ::: "memory");
}
