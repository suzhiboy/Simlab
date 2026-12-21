// HSI 8 MHz. Wire PA0 (TIM2 CH1) to PA6 (TIM3 CH1).
#include <stdint.h>
#define R(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define OUT 0x40000000u
#define IN  0x40000400u
#define PERIOD R(0x20000000)
#define PREVIOUS R(0x20000004)
#define COUNT R(0x20000008)

void TIM3_IRQHandler(void) {
    uint32_t now = R(IN+0x34); // CCR1 read acknowledges CC1IF
    if (COUNT++) {
        PERIOD = (uint16_t)(now-PREVIOUS);
        if ((COUNT & 63)==2) {
            uint32_t n = PERIOD;
            char text[] = "00000 us\r\n";
            for (int i=4; i>=0; --i) {
                text[i] += n%10;
                n /= 10;
            }
            for (char *p=text+(text[0]=='0'); *p; ++p) R(0x40013804)=*p;
        }
    }
    PREVIOUS = now;
}

__attribute__((used,section(".interrupt_vectors")))
void (* const exceptions[44])(void) = {[43]=TIM3_IRQHandler};

__attribute__((noreturn)) void Reset_Handler(void) {
    COUNT=PERIOD=0;
    R(0x40021018)=0x4004;
    R(0x4002101c)=3;
    R(0x40010800)=0x4444444b;
    R(0x40010804)=0x444444b4;
    R(0x40013808)=69;
    R(0x4001380c)=0x2008;
    R(IN+0x28)=7;
    R(IN+0x18)=1;
    R(IN+0x20)=1;
    R(IN+0x14)=1;
    R(IN+0x10)=0;
    R(IN+0x0c)=2;
    R(0xe000e100)=1u<<29;
    R(IN)=1;
    R(OUT+0x28)=7;
    R(OUT+0x2c)=999;
    R(OUT+0x18)=0x68;
    R(OUT+0x34)=250;
    R(OUT+0x20)=1;
    R(OUT+0x14)=1;
    R(OUT)=1;
    for (;;) __asm__ volatile("wfi" ::: "memory");
}
