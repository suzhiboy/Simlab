#include "led.h"

#define GPIOC_ODR (*(volatile unsigned *)0x4001100c)

void led_init(void) {
    *(volatile unsigned *)0x40021018 |= 16;
    GPIOC_ODR |= 1u << 13;
    *(volatile unsigned *)0x40011004 = 2u << 20;
}

void led_toggle(void) {
    GPIOC_ODR ^= 1u << 13;
}
