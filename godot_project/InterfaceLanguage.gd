extends RefCounted

const EN := {
    "源码":"Code", "工程资源":"Explorer", "当前工程":"Project", "构建目标":"Build target",
    "尚未关联源码":"No linked source", "导入源码并编译":"Import and build", "导入工程包":"Import project",
    "常用操作":"Actions", "调试器":"Debugger", "开始使用":"Get started",
    "点击源码文件开始编辑。进入元器件库搭建电路。\n接线完成后打开代码编辑器，按 Ctrl+Shift+B 编译并运行。":"Open a file to edit it. Use Parts to wire the circuit.\nPress Ctrl+Shift+B to build and run.",
    "PA9   ·   串口 TX":"PA9   ·   UART TX", "高  ·  熄灭":"High · Off", "低  ·  点亮":"Low · On",
    "低电平点亮":"Active low", "变化次数":"Edges", "上次间隔":"Interval", "寄存器  F2":"Regs F2",
    "编译输出":"Output", "问题":"Issues", "逻辑分析仪 F12":"Logic F12", "简化模型":"Simplified",
    "虚拟时间    72 条指令 / µs":"Virtual time    72 instr / µs", "知道了":"Got it", "按 Esc 关闭":"Esc to close",
    "点击运行（F5），观察绿色板载灯和串口。示例每隔约 250 ms 虚拟时间\n翻转一次。0 对应 LED ON，1 对应 LED OFF。停止（Shift+F5）保留记录。\n换文件或再次运行会清空记录，需要保留时请先复制。":"Press F5. PC13 toggles every 250 ms of virtual time. Low turns the LED on.\nCheck LED ON and LED OFF in Serial. Shift+F5 stops and keeps the log.",
    "Ctrl+N 新建 C 工程，在「代码编辑器」修改并按 Ctrl+S 保存。\nCtrl+B 只编译并加载，Ctrl+Shift+B 编译并运行。F5 运行已加载的程序。":"Ctrl+N creates a project. Save with Ctrl+S. Build with Ctrl+B or build and run with Ctrl+Shift+B.",
    "停止后按 Ctrl+Alt+O 选择可信的 ARM 小端 ELF32 或 BIN，确认后按 F5。\n向量表从 0x08000000 开始，Flash 上限 64 KiB。无输出时可切回示例自检。":"Stop, then use Ctrl+Alt+O for trusted little-endian ARM ELF32 or BIN files.\nVectors start at 0x08000000. Flash capacity is 64 KiB.",
    "点击「PWM 实验」切换示例，F3 查看定时器和中断，F2 查看寄存器。\n波形截至最近一次变化，悬停可看跨度。点击串口「收发」发送数据或载入控灯实验。\n按 F4 查看首次受阻原因、定位源码或载入串口排障实验。\nF8 进入调试，F5 启动或继续，F6 暂停，F9 切换断点，F10 / F11 单步。":"F2 opens registers, F3 timers and F4 UART diagnostics.\nF8 opens the debugger. F5 resumes, F6 pauses, F9 toggles a breakpoint and F10 / F11 step.",
    "悬停排针查看名称，移到 PC13 灯上可定位对应排针。引脚排布为教学示意。\n按 F7 进入接线，点「示范」后按 F5，观察 PC13 低电平点亮外接 LED。":"Hover over pins for names. Press F7, choose Demo and press F5 to test an external LED.",
    "欢迎使用 SimLab":"Welcome to SimLab", "开始实验":"Start tutorial", "跳过":"Skip",
    "第一次点亮 LED\n\n在面包板上接一根跳线，修改 C 代码，再观察 PC13 波形。\n实验会创建独立副本。跳过后可从「实验库」随时开始。":"Blink an LED\n\nSkip and press F5 to run the built-in LED demo.\nThe wiring and C tutorial requires a compiler.",
    "工程  ▾":"File  ▾", "实验库":"Labs", "元器件库":"Parts", "代码编辑器":"Editor",
    "加载已编译程序":"Load ELF/BIN", "使用指南":"Help", "示例":"Demo", "就绪":"Ready",
    "编译并运行":"Build & run", "运行":"Run", "停止":"Stop", "调试":"Debug",
    "接线 F7":"Wire F7", "标注":"Labels", "俯视":"Top", "复位":"Reset", "自动布线":"Auto wire",
    "示范":"Demo", "清空":"Clear", "定时器 F3":"Timers F3", "寄存器 F2":"Regs F2",
    "3D 场景":"3D view", "入门实验":"First lab", "PWM 实验":"PWM", "闪灯实验":"Blink",
    "载入闪灯示例":"Load blink demo", "点击「运行」启动示例":"Press Run to start",
    "观察 PC13 板载灯交替亮灭":"Watch the PC13 LED blink",
    "查看串口中的 LED ON / OFF":"Check serial for LED ON / OFF",
    "示例已启动":"Demo started", "已检测到 PC13 交替变化":"PC13 toggled",
    "已收到 LED ON 和 LED OFF":"Received LED ON and LED OFF",
    "引脚监测":"Pins", "等待变化":"Waiting", "串口":"Serial", "收发":"I/O", "诊断 F4":"Check F4",
    "等待串口输出":"Waiting for serial data", "运行中":"Running", "已停止":"Stopped",
    "已暂停":"Paused", "继续":"Resume", "板载灯与探针":"LED and probe",
    "左键旋转 · 右键平移 · 滚轮缩放 · 悬停引脚":"Drag to orbit · Right drag to pan · Scroll to zoom",
    "PC13   ·   板载灯":"PC13   ·   LED", "未命名工程":"Untitled",
    "首次闪灯引导":"Blink tutorial", "退出引导":"Exit", "重置":"Reset",
    "01 / 接通 LED":"01 / Wire LED", "02 / 修改闪灯间隔":"02 / Blink rate",
    "接线已通。打开 led.h，将 250u 改为 100u。":"Open led.h and replace 250u with 100u.",
    "打开 led.h":"Open led.h", "新建工程":"New project", "第一次实验":"First lab",
    "编写 C 程序":"Write C", "加载自己的固件":"Load firmware", "如何解读数据":"Inspect data",
    "查看开发板":"Explore the board",
}

static var catalog: Translation

static func apply(language: String) -> void:
    if catalog == null:
        catalog = Translation.new()
        catalog.locale = "en"
        for key in EN:
            catalog.add_message(key,EN[key])
    TranslationServer.remove_translation(catalog)
    if language=="en":
        TranslationServer.add_translation(catalog)
    TranslationServer.set_locale(language)
