# 参与 SimLab

从[首次闪灯](docs/QUICKSTART.md)或[双按键排障演示](docs/DUAL_DEMO.md)开始。提交前阅读[行为规范](CODE_OF_CONDUCT.md)，敏感问题遵循[安全反馈流程](SECURITY.md)。

## 第一次贡献开发板

在源码根目录用 Python 3.9+ 检查官方示例。命令不会安装板包。校验结果应包含 simlab.board.cross、1.0.0、API 1 和 STM32F103C8 依赖。

```powershell
python tools/simpack.py check examples/cross40.simpack
python tests/simpack_test.py
```

按[创作指南](docs/CREATOR.md)另建工作目录。提供唯一 ID、版本、引脚表、依赖、来源与许可、样例工程和测试记录。普通包只放声明式数据。请勿提交动态库、脚本、用户工程或未经授权的资产。摘要请通过独立可信渠道核对。

## 代码和问题报告

- 附上版本、Windows 和显卡驱动、最短步骤、预期与实测。说明使用预编译还是自行编译的固件。隐藏姓名、目录和串口敏感数据。
- 从 main 建短分支，先补回归。遵守 [AGENTS.md](AGENTS.md) 和 [DESIGN.md](DESIGN.md)。运行 ./tests/verify.ps1 -Vulkan，记录 CSHARP_PASS。原生变更另附 CTest、部署 DLL 对比。界面变更附两种窗口截图。
- 一次提交只解决一个问题。说明兼容性、风险和回退方法。提交自己有权提供的内容。请遵守[源码许可](LICENSE)，不得使用 Claude 或 Claude Code 处理项目内容。
