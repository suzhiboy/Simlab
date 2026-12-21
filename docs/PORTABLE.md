# SimLab · Windows x64 本地试用

完整解压到可写目录，双击 Run-Managed.cmd。保留 .build-local 和 godot_project 下的 .godot 目录。需要支持 Vulkan 的显卡驱动。使用 Godot 4.3 .NET 桌面程序直接加载工作台和预编译程序集，随包带 .NET 8 运行时。启动和运行内置固件无需安装 SDK、Python 或编译器。

首次启动可跳过引导。点击实验库选择板载灯与探针，按 F5 运行，F8 暂停调试，Shift+F5 停止。工程另存到个人目录。偏好和恢复点仍在当前 Windows 用户的应用数据目录。

编译自己的 C 程序需要 Python 3.9+、pyelftools 和 Arm GNU Toolchain。把 Python 及工具链 bin 目录加入 PATH，在解压根目录运行 python -m pip install -r tools/requirements-debug.txt，重启工作台，检查「工程 → 环境检查」。HAL 可选，需要 Git 和 PowerShell 7，运行 pwsh -File tools/setup-hal.ps1。clangd 可选。仅加载信任的固件与工程。

## 验收

在无开发工具的 Windows x64 电脑上完整解压并双击启动，验证跳过引导和打开示例。可用 PowerShell 7 在解压根目录运行 ./tests/portable.ps1 -Archive "原始压缩包的完整路径"。脚本另行解压，在临时用户数据目录中保存和重开 15 个实验、调试、核对随包运行时。验收通过后显示 PORTABLE_ARCHIVE_PASS。极长的用户数据路径可能导致着色器缓存写入错误。

## 随附组件与使用范围

此包供本地测试，未完成公开发行审核。Godot 4.3 和 godot-cpp 的许可见 notices/LICENSE.txt、COPYRIGHT.txt 和 godot-cpp.md。.NET 的条款和第三方声明在 .build-local/dotnet 下。仿真桥使用 Unicorn 2.1.4（GPL v2，见 notices/COPYING）及静态链接的 libelf（LGPL，见 notices/COPYING.LIB）。对外分发前还须核对实际二进制来源、相应源码、重链接材料和整体许可兼容性。此包不含 HAL SDK 和 ARM 工具链。

- https://github.com/godotengine/godot/tree/4.3-stable
- https://github.com/unicorn-engine/unicorn/tree/2.1.4
- https://packages.msys2.org/packages/mingw-w64-ucrt-x86_64-libelf

## 离线安装模式

维护者运行 python -X utf8 tools/portable.py，将 .build-local 中同批生成的 Install-SimLab.ps1 和 SimLab-win-x64.zip 放在一起。仅使用可信本地构建。内嵌 SHA-256 可检查文件配对，无法认证来源。

进入两文件所在目录，在 Windows PowerShell 运行 ./Install-SimLab.ps1，默认安装到 %LOCALAPPDATA%\SimLab-Trial。可用 -Destination 指定新的可写目录。按输出路径双击 Run-Managed.cmd，阅读 docs/QUICKSTART.md。若本机策略禁止运行脚本，可直接解压 ZIP。基础包不含编译工具。

退出程序，使用同一脚本和 ZIP 运行 ./Install-SimLab.ps1 -Uninstall，自定义目录须带相同 -Destination。只移除与原包内容相同的随附文件。个人工程、改动文件、构建产物、缓存和偏好可能留在原位。先导出完整工程包，在新目录验证后再卸载旧版本。

维护者用 ./tests/portable.ps1 -TestInstaller 验收配套安装脚本。普通便携测试不执行外部安装脚本。
