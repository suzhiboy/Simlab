// Minimal freestanding STM32F103xB startup. No libc or C++ constructors.
extern unsigned _sidata, _sdata, _edata, _sbss, _ebss;
extern int main(void);
extern void SimLab_BeforeInit(void) __attribute__((weak));

void Default_Handler(void) { for (;;) {} }
void SysTick_Handler(void) __attribute__((weak, alias("Default_Handler")));

void DMA1_Channel1_IRQHandler(void) __attribute__((weak, alias("Default_Handler")));

__attribute__((used,section(".interrupt_vectors")))
void (*const vectors[26])(void) = { [13] = SysTick_Handler, [25] = DMA1_Channel1_IRQHandler };

void Reset_Handler(void) {
    if (SimLab_BeforeInit) SimLab_BeforeInit();
    unsigned *src = &_sidata;
    for (volatile unsigned *dst = &_sdata; dst < &_edata; ++dst)
        *dst = *src++;
    for (volatile unsigned *dst = &_sbss; dst < &_ebss; ++dst)
        *dst = 0;
    main();
    for (;;) {}
}
