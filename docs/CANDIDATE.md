# Windows x64 本地候选包

在独立的干净检出根目录，用 PowerShell 7 执行以下命令。依赖目录须在检出之外，由维护者预先核验。需要 Git、Python 3.9+、可交互 Vulkan 桌面。依赖按开发机 .build-local 结构准备，具体文件见 [clean.ps1](../release/clean.ps1)。包括 .NET 8 SDK、Godot 4.3 Mono、py/elftools、LLVM-MinGW、godot-cpp 许可和四个许可缓存。勿在含凭据或接收不可信任务的运行器上执行。

```powershell
./release/clean.ps1 -Dependencies D:/SimLabDeps
```

维护者的手动 CI（未随源码快照分发） 仅面向 main 上带 simlab-vulkan 标签的专用 Windows x64 运行器。由运行器配置 SIMLAB_DEPENDENCIES。任务只读检出，在本机保留结果，无上传或发布步骤。只重建 C# 程序，原生桥、测试程序和固件使用 Git 固定版本。干净演练不含 HAL SDK 和可选的原生外设测试夹具。原生代码变化另按 AGENTS.md 重建并通过 CTest。

## 本地复核

已完成 Vulkan 回归的工作目录也可单独执行以下命令。第一条会覆盖同名候选文件，先将已验收的旧版整套复制到独立目录。

```powershell
./release/candidate.ps1
./tests/portable.ps1 -TestInstaller
./release/check-gate.ps1
./release/candidate.ps1 -VerifyOnly
```

在 .build-local 查看 candidate.json 的构建、校验、签名和发布状态。复核结果另写 verification.json。SHA256SUMS 覆盖 ZIP、配套安装脚本与 SimLab.cdx.json。CycloneDX 1.5 清单包含 ZIP 逐文件摘要及主要运行依赖。依赖名称与许可按现有材料登记，libelf 版本待确认，不能据此认定分发许可已齐备。复核时从 ZIP 重算清单。反例检查会临时修改清单和摘要并恢复，勿并发操作同一目录。

## 公开前必须单独核验

当前脚本仅生成未签名本地包。未来由授权维护者签署安装脚本后，重新生成其中对应的 SHA256SUMS 条目，并从可信渠道取得预期证书指纹。运行下列命令，签名缺失、证书不符、安装脚本与模板或 ZIP 不匹配、清单不一致都必须停止。安装签名不认证插件。签名通过仍须独立完成许可审查、干净系统验收及公开授权。

```powershell
./release/candidate.ps1 -VerifyOnly -RequireSigned -Signer $env:SIMLAB_SIGNER_THUMBPRINT
```
