#pragma once
#define HAL_MODULE_ENABLED
#define HAL_GPIO_MODULE_ENABLED
#define HAL_RCC_MODULE_ENABLED
#define HSE_VALUE 8000000U
#define HSI_VALUE 8000000U
#define assert_param(expr) ((void)0U)
#include "stm32f1xx_hal_rcc.h"
#include "stm32f1xx_hal_gpio.h"
