// RGB on TIM2 CH1..3, servo on TIM3 CH1. HSI 8 MHz.
#include <stdint.h>
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define T2 0x40000000u
#define T3 0x40000400u
#define SR REG(0x40013800)
#define DR REG(0x40013804)

static void set_outputs(unsigned r, unsigned g, unsigned b, unsigned pulse) {
    REG(T2+0x34) = r;
    REG(T2+0x38) = g;
    REG(T2+0x3c) = b;
    REG(T3+0x34) = pulse;
}

static void timer(uint32_t t, unsigned period, unsigned channels) {
    REG(t+0x28) = 7;
    REG(t+0x2c) = period-1;
    REG(t+0x18) = channels==1 ? 0x68 : 0x6868;
    REG(t+0x1c) = channels==1 ? 0 : 0x68;
    REG(t+0x20) = channels;
    REG(t+0x14) = 1;
    REG(t) = 0x81;
}

static void reply(const char *s) {
    while (*s) {
        while (!(SR & 128)) {}
        DR = (uint8_t)*s++;
    }
}

void SysTick_Handler(void) {}
__attribute__((used,section(".interrupt_vectors")))
void (* const exceptions[14])(void) = { [13] = SysTick_Handler };

__attribute__((noreturn)) void Reset_Handler(void) {
    REG(0x40021018) = (1u<<2) | (1u<<14);
    REG(0x4002101c) = 3;
    REG(0x40010800) = 0x4b444bbb;
    REG(0x40010804) = 0x444444b4;
    REG(0x40013808) = 69;
    REG(0x4001380c) = 0x200c;
    set_outputs(250,500,750,1500);
    timer(T2,1000,0x111);
    timer(T3,20000,1);
    reply("PWM READY\r\n");
    REG(0xe000e014) = 7999;
    REG(0xe000e018) = 0;
    REG(0xe000e010) = 7;
    for (;;) {
        while (!(SR & 32)) __asm__ volatile("wfi" ::: "memory");
        switch ((uint8_t)DR) {
        case 'r': set_outputs(1000,0,0,1000); reply("RED 0\r\n"); break;
        case 'g': set_outputs(0,1000,0,1500); reply("GREEN 90\r\n"); break;
        case 'b': set_outputs(0,0,1000,2000); reply("BLUE 180\r\n"); break;
        case 'm': set_outputs(250,500,750,1500); reply("MIX 90\r\n"); break;
        case '\r': case '\n': break;
        default: reply("r g b m\r\n");
        }
    }
}
