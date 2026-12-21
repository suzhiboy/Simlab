#include <stdint.h>
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define UART_DR REG(0x40013804)
#define ADC_CR2 REG(0x40012408)
#define DMA_CCR REG(0x40020008)
#define DMA_N REG(0x4002000c)
#define DMA_SRC REG(0x40020010)
#define DMA_DST REG(0x40020014)
#define BUFFER ((volatile uint16_t *)0x20000000u)
#define COPY ((volatile uint16_t *)0x20000010u)

static void write_text(const char *s) {
    while (*s) {
        while (!(REG(0x40013800)&128)) {}
        UART_DR = (uint8_t)*s++;
    }
}

static void arm(void) {
    DMA_CCR = 0;
    REG(0x40020004) = 1;
    DMA_SRC = 0x4001244c;
    DMA_DST = (uintptr_t)BUFFER;
    DMA_N = 4;
    DMA_CCR = 0x581; // halfwords, increment memory, peripheral to memory
}

void USART1_IRQHandler(void) {
    if (!(REG(0x40013800)&32)) return;
    uint8_t command = (uint8_t)UART_DR;
    if (command=='s') {
        if (!DMA_N) arm();
        ADC_CR2 |= 1u<<22;
        if (DMA_N) write_text("SAMPLE\r\n");
        else write_text("FULL\r\n");
    } else if (command=='c') {
        if (DMA_N) { write_text("INCOMPLETE\r\n"); return; }
        DMA_CCR = 0;
        REG(0x40020004) = 1;
        DMA_SRC = (uintptr_t)BUFFER;
        DMA_DST = (uintptr_t)COPY;
        DMA_N = 4;
        DMA_CCR = 0x45c1;
        write_text((REG(0x40020000)&2) ? "COPIED\r\n" : "ERROR\r\n");
    }
}

__attribute__((used,section(".interrupt_vectors")))
void (* const exceptions[52])(void) = { [51] = USART1_IRQHandler };

__attribute__((noreturn)) void Reset_Handler(void) {
    REG(0x40021014) |= 1;
    REG(0x40021018) = (1u<<2) | (1u<<9) | (1u<<14);
    REG(0x40010800) = 0x44440444;
    REG(0x40010804) = 0x444444b4;
    REG(0x40012434) = 3;
    ADC_CR2 = 0x1e0101;
    for (unsigned i=0; i<4; ++i) BUFFER[i] = COPY[i] = 0;
    arm();
    REG(0x40013808) = 69;
    REG(0x4001380c) = 0x202c;
    REG(0xe000e104) = 1u<<5;
    write_text("DMA READY\r\n");
    for (;;) __asm__ volatile("wfi" ::: "memory");
}
