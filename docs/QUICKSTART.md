# SimLab · 第一次点亮 LED / First blink

Windows x64 · Vulkan · Run-Managed.cmd

> 首次从源码使用，请先[构建工作台与固件](../README.md#从源码启动)。Build the bridge and example firmware first.

1. 在欢迎页选「跳过」，按 F5 运行预编译示例。无需安装编译器。初次接线教程需要另装编译工具。
2. 观察 PC13 板载灯。低电平点亮，约每 250 ms 虚拟时间翻转一次。串口交替显示 LED ON 和 LED OFF。
3. Shift+F5 停止，Ctrl+Shift+S 另存到文档目录，Ctrl+O 重开。F1 → 中文 / EN 可随时切换，重启沿用选择。

1. Launch Run-Managed.cmd. Select **中文 / EN** in the welcome dialog or F1 help. Advanced panels may fall back to Chinese.
2. Select **Skip** and press F5 for the precompiled demo. No compiler required. The separate wiring tutorial needs the optional C tools.
3. Watch PC13 toggle every 250 ms of virtual time. Low turns the LED on. Serial alternates between LED ON and LED OFF.
4. Stop with Shift+F5. Save a copy in Documents with Ctrl+Shift+S. Reopen with Ctrl+O.

![English workbench](English1000.png)

## 输入捕获 / Input capture

打开「实验库」，搜索 `PA6`，选择「输入捕获」并按 F5。PA0、PA6 和串口都应显示 1000 µs。按 F12，选择 CH2 的上升沿并点击「测周期」。游标间隔为 1000 µs，高电平持续 250 µs。按 Esc、Shift+F5，拔掉跳线再按 F5。PA0 仍有脉冲，PA6 读数消失。

Open **Labs**, search for `PA6`, and choose **Input capture**. Press F5. PA0, PA6 and UART should all show 1000 µs. Press F12, select **CH2** and **Rising**, then click **Measure**. The cursors span 1000 µs, including 250 µs high. Press Esc, stop with Shift+F5, delete the jumper and press F5 again. PA0 still pulses while PA6 has no reading.

## 开发板示例 / Board example

在源码仓库根目录用 Python 3.9+ 检查随附的 Cross 40 包。第二条命令仅用于安装可信示例。
From the checkout root, validate the bundled Cross 40 board using Python 3.9+. Run the second command only to install a trusted example.

```powershell
python tools/simpack.py check examples/cross40.simpack
python tools/simpack.py install examples/cross40.simpack
```

重启，按 Ctrl+N 选择 Cross 40，确认 PC13 位于 J2.5。Restart, press Ctrl+N and select Cross 40. Check PC13 at J2.5. See [SIMPACK](SIMPACK.md).
