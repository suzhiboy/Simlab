# SimLab Windows x64 安装版

双击 `SimLab-Setup-x64.exe`，选一个当前账户可写的空目录。默认位置为 `%LOCALAPPDATA%\Programs\SimLab`。安装向导可选桌面快捷方式和工程关联。若 Windows 已指定其他默认程序，请通过「打开方式」选择 SimLab。双击工程只打开，不自动运行。使用支持 Vulkan 的显卡驱动。

从开始菜单打开 SimLab，在「工程 → 环境检查」查看随附的 Clang、Python、pyelftools、clangd 和 HAL GPIO。新建多文件 C 工程后选择「编译并运行」。HAL 仅覆盖 STM32F103 的 GPIO 示例。程序不修改系统 PATH。启动器使用 Windows 自带的 .NET Framework 4.x，应用自带 .NET 8 运行时。

升级前保存工程并退出，运行新安装包并沿用原目录。请把工程另存到个人文件夹。安装目录中的示例和随包文件会在升级时替换。偏好和自动恢复仍在 Godot 用户数据目录。安装版固件快照在 `%LOCALAPPDATA%\SimLab\user-builds`，补全缓存位于同级 clangd 目录。旧工程可能仍引用开发仓库中的固件，请保留原路径或先导出工程包。通过 Windows 设置的「已安装的应用」卸载，保留个人数据。

## 本地构建和验收

使用当前仓库的便携版依赖及 PowerShell 7。在 .build-local 下准备下列输入。

- inno66/ISCC.exe 为 Inno Setup 6.6.1，zh.isl 为 Simplified Chinese 翻译，哈希见 installer/build.ps1。
- python313.zip 为 CPython 3.13.12 embeddable amd64，哈希见 installer/bundle.py。py 目录提供 pyelftools 0.33 和许可。
- llvm-mingw-20251104-ucrt-x86_64 和 tools/setup-hal.ps1 生成的 hal-sdk。

在仓库根目录依次运行以下命令。验收使用独立的测试应用标识、扩展名和快捷方式，用当前构建模拟从 0.33.2 升级至 0.34.0，检查打开工程、编译、调试和卸载。安装包在 .build-local 中，不提交二进制。

```powershell
./tests/verify.ps1 -Vulkan
./installer/update-smoke.ps1
./installer/accept.ps1
./installer/build.ps1
```

安装包未签名。请从 [GitHub Release](https://github.com/suzhiboy/Simlab/releases/tag/v0.34.0) 下载并核对 SHA-256。已安装的 Windows 启动器每天检查一次该 Release，发现新版本后询问是否下载并运行安装程序。网络不可用时继续启动。旧工程如锁定旧版板包摘要，请先备份并保留原版本。安装目录中的 LICENSE 和 notices 提供许可信息。

从 v0.34.0 开始，正常启动时会检查 GitHub 正式版，成功检查后 24 小时内不再自动查询。打开工程文件时跳过查询。开始菜单中的「SimLab 检查更新」可随时手动检查。设置环境变量 SIMLAB_UPDATE_DISABLED=1 可停用自动检查。旧版、源码启动和便携包需要手动下载安装。

确认后启动器下载发布页的 SHA256SUMS.txt 和 SimLab-Setup-x64.exe。摘要匹配才打开安装向导。升级前请保存工程并退出其他 SimLab 窗口。哈希用于检查下载完整性，安装包没有代码签名。
