extends RefCounted

# Keep the serialized lesson indices stable.
const LESSONS := ["key_led","key_rate","key_debounce","key_exti","key_dual"]
const LESSON_NAMES := ["按键控制 LED","切换闪烁频率","软件消抖","外部中断","双按键中断"]
const GUIDE := ["按住任一按键点亮 PC13","按住快闪 5 Hz，松开慢闪 1 Hz","稳定 20 ms 后，每次按下翻转一次","按 A 触发中断，按住 B 启用 20 ms 屏蔽","A 点亮，B 熄灭，长按不重复。"]
const CARDS := {
    "PC13":["板载灯与探针","观察两盏 LED 同步闪烁","F12   PC13","wave"],
    "Digit":["串口数码管","串口依次发 9、8，观察 e 段点亮","F12   PA4","terminal"],
    "Matrix":["矩阵键盘","进入交互，按 5、9、0、1 显示 5901","F12   PA0","cube"],
    "PWM":["调色与舵机","串口发 r、g、b 改变颜色和舵机角度","F3   TIM3","clock"],
    "ADC":["模拟调光","进入交互，拖动电位器改变灯光亮度","万用表","wave"],
    "DMA":["采样与复制","分四次发 s 采样，发 c 复制到 SRAM","F8   内存","chip"],
    "MultiExti":["三路外部中断","进入交互，A 点亮、B 熄灭、C 翻转 PC13","EXTI2–4","chip"],
    "Capture":["输入捕获","连接 PA0 与 PA6，核对串口周期和 F12 波形","F12   PA6","clock"],
    "Sampling":["连续采样","进入交互，拖动电位器观察 PA3 采样曲线","1 kHz","wave"],
    "Weather":["温湿度与 OLED","调节传感器，串口发 r 更新显示","F12   协议","terminal"]
}
const TEMPLATES := {
    "空白工程": "",
    "PC13 闪灯": "PC13",
    "GPIO 闪灯": "GPIO",
    "一位数码管": "Digit",
    "温湿度与 OLED": "Weather",
    "多文件 PC13": "Multi"
}

const SOURCES := {"PC13":"blink_uart","GPIO":"blink_uart","Digit":"uart_digit","Weather":"weather",
    "Matrix":"key_matrix","PWM":"pwm_devices","ADC":"adc_dimmer","DMA":"irq_dma","MultiExti":"exti_multi","Capture":"capture","Sampling":"sampling",
    "key_led":"key_led","key_rate":"key_rate","key_debounce":"key_debounce","key_exti":"key_exti","key_dual":"key_dual"}
const GROUPS := {
    "GPIO":["key_dual","MultiExti","PC13","key_led","key_rate","key_debounce","key_exti"],
    "显示与交互":["Digit","Matrix"],
    "定时与采样":["PWM","ADC","DMA","Sampling","Capture"],
    "传感器":["Weather"]
}

static func details(key: String) -> Array:
    var i := LESSONS.find(key)
    if i>=0:
        return [LESSON_NAMES[i],GUIDE[i],"PA0 / PA1","chip"]
    return CARDS[key]

static func group_for(key: String) -> String:
    for group in GROUPS:
        if key in GROUPS[group]:
            return group
    return ""

const TAGS := {
    "key_dual":"EXTI0 EXTI1 PC13", "key_exti":"EXTI0 PC13", "key_led":"PC13",
    "Digit":"USART1 PA0 PA1 PA2 PA3 PA4 PA5 PA6", "Weather":"I2C SPI SHT",
    "ADC":"PA3 ADC1", "PWM":"RGB PA0 PA1 PA2 PA6", "MultiExti":"EXTI2 EXTI3 EXTI4 PA2 PA3 PA4 PC13","Capture":"PA0 PA6 TIM3 CH1 TIM2 PWM","Sampling":"ADC DMA TIM3"
}

static func search_text(key: String) -> String:
    return " ".join([key,details(key)[0],details(key)[1],details(key)[2],group_for(key),TAGS.get(key,"")])
