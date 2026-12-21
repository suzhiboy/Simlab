#define R(a) (*(volatile unsigned *)(a))
#define EVENTS ((volatile unsigned *)0x20000100)
static void dma_irq(void) {
    unsigned flags = R(0x40020000);
    R(0x40020004) = flags & 6;
    unsigned n = ++EVENTS[0];
    EVENTS[n] = flags;
    if (n==4) R(0xe000e180) = 1<<11;
}
__attribute__((used,section(".interrupt_vectors")))
void (*const vectors[26])(void) = { [25] = dma_irq };

void Reset_Handler(void) {
    EVENTS[0] = 0;
    R(0x40021018) = 0x204;
    R(0x40010800) = 0x44440444;
    R(0x4002101c) = 2;
    R(0x40021014) |= 1;
    R(0x40020010) = 0x4001244c;
    R(0x40020014) = 0x20000000;
    R(0x4002000c) = 64;
    R(0x40020008) = 0x5a7;
    R(0xe000e100) = 1<<11;
    R(0x40000428) = 7;
    R(0x4000042c) = 999;
    R(0x40000414) = 1;
    R(0x40012434) = 3;
    R(0x40012408) = 0x180101;
    R(0x40000404) = 0x20;
    R(0x40000400) = 1;
    for (;;) __asm__ volatile("wfi" ::: "memory");
}
