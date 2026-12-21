// PA0 and PA1 are active-low buttons. SysTick samples at 1 ms on HSI.
#include <stdint.h>
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define GPIOA_IDR REG(0x40010808)
#define GPIOC_ODR REG(0x4001100c)
#define LED (1u << 13)
#define COUNT REG(0x20000000)
#define STABLE REG(0x20000004)
#define PRESSED REG(0x20000008)

void SysTick_Handler(void) {
    uint32_t down = (GPIOA_IDR & 3u) != 3u;
    PRESSED = down;
    // Accept a change after 20 consecutive samples. Toggle on press only.
    if (down == STABLE) COUNT = 0;
    else if (++COUNT >= 20) {
        COUNT = 0;
        STABLE = down;
        if (down) GPIOC_ODR ^= LED;
    }
}

__attribute__((used,section(".interrupt_vectors")))
void (* const exceptions[14])(void) = { [13] = SysTick_Handler };

__attribute__((noreturn)) void Reset_Handler(void) {
    COUNT = STABLE = PRESSED = 0;
    REG(0x40021018) = (1u<<2) | (1u<<4);
    REG(0x4001080c) = 3;           // PA0/1 pull up, PA2 pull down
    REG(0x40010800) = 0x44444888;
    GPIOC_ODR = LED;
    REG(0x40011004) = 0x44244444; // PC13 push-pull, LED active low
    REG(0xe000e014) = 7999;
    REG(0xe000e018) = 0;
    REG(0xe000e010) = 7;
    for (;;) __asm__ volatile("wfi" ::: "memory");
}
