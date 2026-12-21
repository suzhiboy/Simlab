// Open-drain rows PA0..3, pulled-up columns PA4..7. Active-low digit enables.
#include <stdint.h>
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define ROWS REG(0x4001080c)
#define INPUT REG(0x40010808)
#define DISPLAY REG(0x40010c0c)
#define SEQUENCE REG(0x20000000)
#define SLOT REG(0x20000004)
#define LAST REG(0x20000008)
#define SAME REG(0x2000000c)
#define HELD REG(0x20000010)
#define KEYS REG(0x20000014)

static const uint8_t segments[16] = {
    63,6,91,79,102,109,125,7,127,111,119,124,57,94,0,0
};
static const uint8_t keymap[16] = {1,2,3,10,4,5,6,11,7,8,9,12,14,0,15,13};

static void scan(uint32_t code) {
    if (code != LAST) {
        LAST = code;
        SAME = 0;
        return;
    }
    if (SAME < 2) ++SAME;
    if (SAME != 2) return;
    if (!code) {
        HELD = 0;
        return;
    }
    if (HELD || (code & (code-1))) return;
    HELD = 1;
    unsigned k = 0;
    while (!(code & 1)) { code >>= 1; k++; }
    unsigned key = keymap[k];
    if (key == 14) SEQUENCE = 0xeeee;
    else if (key == 15) SEQUENCE = 0xe000 | (SEQUENCE >> 4);
    else SEQUENCE = ((SEQUENCE << 4) | key) & 0xffff;
}

void SysTick_Handler(void) {
    unsigned row = SLOT;
    KEYS |= ((~INPUT >> 4) & 15) << (4*row);
    if (row==3) {
        scan(KEYS);
        KEYS = 0;
    }
    SLOT = (row+1)&3;
    ROWS = 0xff ^ (1u<<SLOT);
    DISPLAY = 0xf000;
    unsigned digit = (SEQUENCE >> (12-4*row)) & 15;
    DISPLAY = (0xf000u ^ (1u<<(12+row))) | (segments[digit]<<3);
}

__attribute__((used,section(".interrupt_vectors")))
void (* const exceptions[14])(void) = { [13] = SysTick_Handler };

__attribute__((noreturn)) void Reset_Handler(void) {
    SLOT = LAST = SAME = HELD = KEYS = 0;
    SEQUENCE = 0x1234;
    REG(0x40021018) = (1u<<2) | (1u<<3);
    ROWS = 0xfe;
    REG(0x40010800) = 0x88886666;
    DISPLAY = 0xf000;
    REG(0x40010c00) = 0x22222444;
    REG(0x40010c04) = 0x22224422;
    REG(0xe000e014) = 7999;
    REG(0xe000e018) = 0;
    REG(0xe000e010) = 7;
    for (;;) __asm__ volatile("wfi" ::: "memory");
}
