#include <stdint.h>
#define R(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define TIM4(off) R(0x40000800u+(off))
#define TICK R(0xe000e010)
#define COUNT R(0x20000000)
#define MASK (1u<<30)
#define CHECK(expr) do { if (!(expr)) for (;;) {} } while (0)

static void tim4(void) {
    CHECK((R(0xe000ed04)&511)==46 && (R(0xe000e300)&MASK));
    TIM4(0x10) = 0;
    ++COUNT;
}
__attribute__((used,section(".interrupt_vectors")))
void (* const vectors[45])(void) = { [44] = tim4 };

__attribute__((noreturn)) void Reset_Handler(void) {
    R(0x40021000) |= 1u<<16;
    R(0x40021004) = (7u<<18)|(1u<<16)|(5u<<8);
    R(0x40021000) |= 1u<<24;
    R(0x40021004) |= 2; // PLL 72 MHz, APB1 /4, TIM4 clock 36 MHz
    R(0x40021018) = 8;
    R(0x40010c00) = 0x4b444444;
    TIM4(0x2c) = 12;
    R(0x4002101c) = 4;
    CHECK(TIM4(0x2c)==65535);
    R(0x40021010) = 4;
    TIM4(0x28) = 12;
    R(0x40021010) = 0;
    CHECK(!TIM4(0x28));

    // Read-to-clear COUNTFLAG with HCLK/8, no interrupt.
    R(0xe000e014) = 89;
    R(0xe000e018) = 123;
    TICK = 1;
    while (!(TICK & 0x10000)) {}
    CHECK(!(TICK & 0x10000));
    TICK = 0;
    COUNT = 0;
    TIM4(0x28) = 35;
    TIM4(0x2c) = 99;
    TIM4(0x34) = 30;
    TIM4(0x18) = 0x70; // PWM2
    TIM4(0x20) = 1;
    TIM4(0x14) = 1;
    TIM4(0x10) = 0;
    TIM4(0x0c) = 2; // CC1 interrupt, not update
    TIM4(0) = 1;
    while (!(TIM4(0x10)&2)) {}
    CHECK(!COUNT && (R(0xe000e200)&MASK));
    __asm__ volatile("cpsid i" ::: "memory");
    R(0xe000e100) = MASK;
    CHECK(!COUNT);
    __asm__ volatile("cpsie i" ::: "memory");
    while (!COUNT) {}
    CHECK(COUNT==1 && !(R(0xe000e300)&MASK));
    R(0xe000e180) = MASK;
    CHECK(!(R(0xe000e100)&MASK));
    // Firmware marks success by setting a GPIOB latch, then leaves PWM running.
    R(0x40010c04) = 0x44444442;
    R(0x40010c10) = 1u<<8;
    for (;;) __asm__ volatile("wfi" ::: "memory");
}
