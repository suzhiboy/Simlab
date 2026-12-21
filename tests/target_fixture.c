#include <stdint.h>
#define REG(a) (*(volatile uint32_t *)(a))

static void tick(void) {
    REG(0x4001100c) ^= 1u << 13;
    REG(0x40013804) = 'T';
}

__attribute__((used,section(".interrupt_vectors")))
void (*const exceptions[14])(void) = {[13] = tick};

__attribute__((noinline,noreturn,section(".probe")))
void probe(void) {
    REG(0x40021018) = 0x4014;
    REG(0x40010804) = 0x444444b4;
    REG(0x40011004) = 2u << 20;
    REG(0x40013808) = 69;
    REG(0x4001380c) = 0x2008;
    REG(0xe000e014) = 7999;
    REG(0xe000e010) = 7;
    for (;;) __asm__ volatile("wfi");
}

void Reset_Handler(void) {
    probe();
}
