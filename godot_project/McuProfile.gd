extends RefCounted

const ID := "simlab.mcu.stm32f103c8"
const TARGET := "STM32F103C8T6"
const VERSION := "1.0.0"
const CAPABILITIES := ["gpio","exti0","exti1","exti2","exti3","exti4","adc1","usart1","i2c1","spi1","tim2","tim3_ch1_capture","dma1"]

static func channel(code: String) -> int:
    match code:
        "G": return -2
        "3V": return -3
        "R","VB","5V": return -1
    return "ABC".find(code[0])*16+int(code.substr(1))
