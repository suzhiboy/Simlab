// A / B / C on PA2, PA3 and PA4. PC13 is active low.
#include <stdint.h>
#define R(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define PR R(0x40010414)
#define LED (1u<<13)

void EXTI2_IRQHandler(void) { PR=4; R(0x40011010)=LED<<16; }
void EXTI3_IRQHandler(void) { PR=8; R(0x40011010)=LED; }
void EXTI4_IRQHandler(void) { PR=16; R(0x4001100c)^=LED; }

__attribute__((used,section(".interrupt_vectors")))
void (* const exceptions[25])(void) = {
    [22]=EXTI2_IRQHandler, [23]=EXTI3_IRQHandler, [24]=EXTI4_IRQHandler
};

__attribute__((noreturn)) void Reset_Handler(void) {
    R(0x40021018)=0x15;
    R(0x4001080c)=28;
    R(0x40010800)=0x44488844;
    R(0x40011010)=LED;
    R(0x40011004)=0x44244444;
    R(0x40010008)=0;
    R(0x4001000c)=0;
    R(0x4001040c)=28;
    PR=28;
    R(0x40010400)=28;
    R(0xe000e408)=0x102030;
    R(0xe000e100)=0x700;
    for (;;) __asm__ volatile("wfi" ::: "memory");
}
