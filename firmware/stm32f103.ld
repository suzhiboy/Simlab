/* Minimal image. Optional handlers follow the initial MSP and reset words.
 * Allow only the explicitly initialized blink counter in .bss. */
ENTRY(Reset_Handler)
MEMORY
{
    FLASH (rx)  : ORIGIN = 0x08000000, LENGTH = 64K
    RAM   (rwx) : ORIGIN = 0x20000000, LENGTH = 20K
}
PHDRS
{
    flash PT_LOAD FLAGS(5);
}
SECTIONS
{
    .vectors ORIGIN(FLASH) :
    {
        LONG(ORIGIN(RAM) + LENGTH(RAM))
        LONG(Reset_Handler | 1)
        KEEP(*(.interrupt_vectors))
    } > FLASH :flash

    .text :
    {
        KEEP(*(.text.Reset_Handler))
        *(.text .text.*)
        *(.rodata .rodata.*)
        . = ALIGN(4);
    } > FLASH :flash
    .data : { *(.data .data.*) } > RAM :NONE
    .bss (NOLOAD) : { *(.bss .bss.*) *(COMMON) } > RAM :NONE
    ASSERT(SIZEOF(.data) == 0 && (SIZEOF(.bss) == 0 || (SIZEOF(.bss) == 4 && DEFINED(blink_count))),
           "Only blink_count is initialized by Reset_Handler")
    /DISCARD/ : { *(.ARM.exidx*) *(.ARM.extab*) *(.comment) *(.note*) }
}
