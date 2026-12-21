#include "led.h"

volatile unsigned interval_ms = LED_INTERVAL_MS;

void SysTick_Handler(void) {
    led_toggle();
}

int main(void) {
    led_init();
    *(volatile unsigned *)0xe000e014 = interval_ms * TICKS_PER_MS - 1;
    *(volatile unsigned *)0xe000e018 = 0;
    *(volatile unsigned *)0xe000e010 = 7;
    for (;;) __asm__("wfi");
}
