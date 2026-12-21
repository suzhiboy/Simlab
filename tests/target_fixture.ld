ENTRY(Reset_Handler)
MEMORY {
    FLASH (rx) : ORIGIN = 0x08000000, LENGTH = capacity
    RAM (rwx) : ORIGIN = 0x20000000, LENGTH = 20K
}
SECTIONS {
    .vectors : {
        LONG(ORIGIN(RAM) + LENGTH(RAM))
        LONG(Reset_Handler | 1)
        KEEP(*(.interrupt_vectors))
    } > FLASH
    .text : { *(.text .text.*) } > FLASH
    .probe ORIGIN(FLASH) + LENGTH(FLASH) / 2 : { KEEP(*(.probe)) } > FLASH
    /DISCARD/ : { *(.ARM.exidx*) *(.ARM.extab*) }
}
