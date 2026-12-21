// USART1 'r' requests a fresh SHT31 measurement and an SSD1306 screen update.
#include <stdint.h>
#define REG(a) (*(volatile uint32_t *)(uintptr_t)(a))
#define I2C 0x40005400u
#define SPI 0x40013000u
#define PORT REG(0x4001080c)
#define UART REG(0x40013804)
#define REQUEST REG(0x20000000)
#define TICKS REG(0x20000004)

static void send(char c) {
    while (!(REG(0x40013800)&128)) {}
    UART=(uint8_t)c;
}
static void text(const char *s) { while (*s) send(*s++); }

static int address(unsigned read) {
    REG(I2C) |= 0x100;
    while (!(REG(I2C+20)&1)) {}
    REG(I2C+16)=0x88|read;
    while (!(REG(I2C+20)&0x402)) {}
    if (REG(I2C+20)&0x400) {
        REG(I2C) |= 512;
        REG(I2C+20)=0;
        return 0;
    }
    (void)REG(I2C+24);
    return 1;
}

static unsigned crc(const uint8_t *s) {
    uint8_t value=255;
    for (unsigned i=0;i<2;i++) {
        value ^= s[i];
        for (unsigned j=0;j<8;j++) value=(value<<1)^((value&128)?0x31:0);
    }
    return value;
}

static int measure(int *t, int *h) {
    if (!address(0)) return 0;
    REG(I2C+16)=0x24;
    while (!(REG(I2C+20)&128)) {}
    REG(I2C+16)=0;
    while (!(REG(I2C+20)&4)) {}
    REG(I2C) |= 512;
    unsigned start=TICKS;
    while (TICKS-start<16) __asm__ volatile("wfi" ::: "memory");
    REG(I2C) |= 1024;
    if (!address(1)) return 0;
    uint8_t bytes[6];
    for (int i=0;i<6;i++) {
        while (!(REG(I2C+20)&64)) {}
        if (i==5) REG(I2C) &= ~1024u;
        bytes[i]=(uint8_t)REG(I2C+16);
    }
    REG(I2C) |= 512;
    if (crc(bytes)!=bytes[2] || crc(bytes+3)!=bytes[5]) return 0;
    *t=(175*(256*bytes[0]+bytes[1])+32767)/65535-45;
    *h=(100*(256*bytes[3]+bytes[4])+32767)/65535;
    return 1;
}

static const uint8_t glyphs[][5] = {
    {62,65,65,65,62},{0,66,127,64,0},{98,81,73,73,70},{34,65,73,73,54},
    {24,20,18,127,16},{39,69,69,69,57},{62,73,73,73,48},{1,113,9,5,3},
    {54,73,73,73,54},{6,73,73,73,62},{1,1,127,1,1},{127,8,8,8,127},
    {62,65,65,65,34},{99,19,8,100,99},{8,8,8,8,8},{0,0,0,0,0}
};
static void spi(unsigned byte) {
    while (!(REG(SPI+8)&2)) {}
    REG(SPI+12)=byte;
    (void)REG(SPI+12);
}
static void screen(int t,int h) {
    unsigned magnitude=t<0 ? -t : t;
    unsigned rows[2][6]={
        {10,15,t<0?14:(t>=100?1:15),(magnitude/10)%10,magnitude%10,12},
        {11,15,h>=100?1:15,(h/10)%10,h%10,13}
    };
    PORT=0;
    spi(0xaf);
    for (unsigned page=0;page<8;page++) {
        PORT=0;
        spi(0xb0|page); spi(0); spi(0x10);
        PORT=8;
        for (unsigned x=0;x<128;x++) {
            unsigned col=(x-11)/18, sub=(x-11)%18;
            unsigned bits=(x>=11 && col<6 && sub<15) ? glyphs[rows[page/4][col]][sub/3] : 0;
            unsigned out=0;
            for (unsigned y=0;y<8;y++) {
                unsigned line=(page%4)*8+y;
                if (line>=5 && line<26 && (bits&(1u<<((line-5)/3)))) out |= 1u<<y;
            }
            spi(out);
        }
    }
    PORT=16;
    for (unsigned i=0;i<2;i++) {
        text(i?" H=":"T=");
        for (unsigned j=2;j<5;j++) {
            unsigned digit=rows[i][j];
            if (digit!=15) send(digit==14?'-':'0'+digit);
        }
        send(i?'%':'C');
    }
    text("\r\n");
}

void SysTick_Handler(void) { ++TICKS; }
void USART1_IRQHandler(void) {
    if ((REG(0x40013800)&32) && UART=='r') REQUEST=1;
}
__attribute__((used,section(".interrupt_vectors")))
void (* const exceptions[52])(void) = { [13]=SysTick_Handler, [51]=USART1_IRQHandler };

__attribute__((noreturn)) void Reset_Handler(void) {
    REQUEST=1; TICKS=0;
    REG(0x40021018)=(1u<<2)|(1u<<3)|(1u<<12)|(1u<<14);
    REG(0x4002101c)=1u<<21;
    PORT=16;
    REG(0x40010800)=0xb4b22444;
    REG(0x40010804)=0x444444b4;
    REG(0x40010c00)=0xff444444;
    REG(I2C+4)=8; REG(I2C+28)=40; REG(I2C+32)=9; REG(I2C)=1;
    REG(SPI)=0x344;
    REG(0x40013808)=69;
    REG(0x4001380c)=0x202c;
    REG(0xe000e104)=1u<<5;
    REG(0xe000e014)=7999; REG(0xe000e018)=0; REG(0xe000e010)=7;
    for (;;) {
        if (REQUEST) {
            REQUEST=0;
            int t,h;
            if (measure(&t,&h)) screen(t,h);
            else text("I2C ERROR\r\n");
        }
        __asm__ volatile("wfi" ::: "memory");
    }
}
