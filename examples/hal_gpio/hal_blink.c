// Minimal F103 HAL project, linked with ST's actual stm32f1xx_hal_gpio.c.
#include "stm32f1xx_hal.h"

volatile uint32_t blink_count;

void SysTick_Handler(void) {
    HAL_GPIO_TogglePin(GPIOC, GPIO_PIN_13);
    blink_count++;
}

__attribute__((used,section(".interrupt_vectors")))
void (* const exceptions[14])(void) = { [13] = SysTick_Handler };

__attribute__((noreturn)) void Reset_Handler(void) {
    blink_count = 0;
    __HAL_RCC_GPIOC_CLK_ENABLE();
    GPIO_InitTypeDef pin;
    pin.Pin = GPIO_PIN_13;
    pin.Mode = GPIO_MODE_OUTPUT_PP;
    pin.Pull = GPIO_NOPULL;
    pin.Speed = GPIO_SPEED_FREQ_LOW;
    HAL_GPIO_WritePin(GPIOC, GPIO_PIN_13, GPIO_PIN_SET);
    HAL_GPIO_Init(GPIOC, &pin);
    SysTick_Config(2000000);
    for (;;) __WFI();
}
