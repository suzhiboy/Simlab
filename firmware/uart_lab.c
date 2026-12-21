/* STM32F103C8 serial lab. Compare the first failed write with the
 * configuration after recovery. No runtime or external input required. */
#include <stdint.h>
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define RCC_APB2ENR REG(0x40021018)
#define GPIOA_CRH   REG(0x40010804)
#define USART1_DR   REG(0x40013804)
#define USART1_BRR  REG(0x40013808)
#define USART1_CR1  REG(0x4001380c)
#define UE (1u << 13)
#define TE (1u << 3)

__attribute__((noreturn)) void Reset_Handler(void) {
    RCC_APB2ENR = (1u << 2) | (1u << 14);
    GPIOA_CRH = 0x444444b4;
    USART1_BRR = 69;
    USART1_CR1 = UE;
    USART1_DR = '?';    // TE = 0，首字节丢失
    USART1_CR1 = UE | TE;
    USART1_DR = 'O';
    USART1_DR = 'K';
    USART1_DR = '\r';
    USART1_DR = '\n';
    for (;;) __asm__ volatile("wfi" ::: "memory");
}
