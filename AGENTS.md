# Public source snapshot

本快照不含维护者本地 Git 钩子、预编译运行库、测试 EXE 和固件。以下是完整维护仓库的约定。公开快照请按 HANDBOOK.md 从源码构建，运行 CTest，不提交本地生成物。

# Repository Guidelines

## 唯一开发主线

- 本规范仅适用于 STM32 嵌入式 3D 模拟器。以本文件所在的 `STM32-Native-Lab/` 为项目根目录，进入后先阅读本文件。不要在上级工作区初始化 Git，其他项目沿用各自的规范。
- C# 会话、GDScript 界面和兼容代码、原生内核均在本仓库维护。除非用户明确指定旧项目，不要在同级的 `STM32-Native-Lab-Debug/`、`STM32-Lab-3D/`、构建缓存或解压副本中继续开发。
- 本仓库 `STM32-Native-Lab` 的 `main` 是集成主线。开始工作先运行 `git rev-parse --show-toplevel`、`git status -sb`、`git log -1 --oneline`。确认根目录、分支、基准提交及未提交改动。已有任务在对应分支继续。
- 桌面版统一使用 Godot 4.3 .NET。会话和接线拓扑只维护 C# 实现，保留 GDScript 界面和 C++ 仿真内核。禁止从旧 Debug 目录、压缩包、生成目录或按修改时间挑选的副本接续开发。
- 每项独立开发从最新已验证的 `main` 建立短期分支，例如 `git switch -c feat/uart-rx`。并行代理使用独立 Git worktree 和构建目录。交接时报告分支、提交、改动范围、测试结果和遗留工作。
- 保留用户和其他代理的修改。提交时逐项暂存，检查 `git diff --cached --stat` 与 `git diff --cached`。不要擅自清理、重置、强推或覆盖他人工作。合入前同步主线并复验，能快进时用 `git merge --ff-only`。仅在用户授权后提交或推送。

## 提交与验收

1. 新克隆先运行 `git config --local core.hooksPath .githooks`。使用 Git、Python 3.9+ 和 PowerShell 7。提交检查读取暂存区，勿绕过钩子。
2. 运行代码、测试或构建输入变化后执行 `./tests/verify.ps1`，界面及发布验收加 `-Vulkan`。确认输出 `CSHARP_PASS`。测试后再改代码需重新验证。纯文档修改无需桌面回归。
3. 修改原生代码须重建、运行 CTest、核对并同步部署 DLL 和受影响的测试程序。随附固件、源码快照和索引必须配套提交。勿提交 SDK、缓存、日志、凭据或备份。
4. 执行 `git hook run pre-commit` 检查暂存内容。无法完成桌面测试时明确标记未验证，勿宣称已同步或发布。通过验收的里程碑可创建带说明的 Git 标签。

## Project Structure & Module Organization

- `core/` contains the C++20 simulator, Unicorn backend, and STM32 peripheral models. Keep this layer independent of Godot.
- `gdextension/` connects the simulation worker to Godot through `McuSimulatorNode`. Keep scene-tree access and signal emission on the main thread.
- `godot_project/` contains the desktop application. Start with `Main.tscn` and `Main.gd`. Edit `Board.gd` for 3D geometry and `Workbench.gd` for the main interface.
- `firmware/` holds the C examples and linker script. Edit sources here. Rebuild the ELF, BIN, source snapshots, and debug indexes in `godot_project/firmware/` together.
- `tools/` contains build and symbol-generation utilities. See `docs/VERIFICATION.md` for expected behavior and screenshots.

## Build, Test, and Development Commands

Run these commands in PowerShell from the project root. See `README.md` for Unicorn, libelf, and godot-cpp dependency paths.

- `./Run-Managed.cmd` launches the desktop simulator.
- `cmake -S . -B build -G Ninja -DSIM_BUILD_BRIDGE=OFF -DSIM_BUILD_FIRMWARE=OFF` configures a core-only build using bundled firmware.
- `cmake --build build --parallel` compiles the configured targets.
- `ctest --test-dir build --no-tests=error --output-on-failure` runs the registered regression tests.
- `./tests/verify.ps1 -Vulkan` checks the deployed DLL, firmware, and desktop windows. Omit `-Vulkan` for headless checks.

The existing `.build-local/out` configuration stages the bridge in `.build-local/stage/bin/`. Confirm that `godot_project/bin/simbridge.dll` matches the intended build before desktop verification.

## C# desktop

Edit the C# sources and SimLab.csproj directly in `godot_project/`. Preserve snake_case bridge methods and use `SessionFactory.gd` for lifecycle events. Run `./tools/managed.ps1 -BuildOnly` after changing C# and `./tests/verify.ps1 -Vulkan` for desktop verification. Keep build products under the ignored `.godot/` directory. Keep `Run-Managed.cmd` as the only root desktop launcher.

## Coding Style & Naming Conventions

Use four spaces for indentation. Follow existing files for formatting. Use PascalCase for C++ types and Godot component filenames, snake_case for functions and variables, and UPPER_SNAKE_CASE for constants. Prefix private GDScript helpers with `_`. No repository-wide formatter or linter is configured.

## Testing Guidelines

Add C++ regressions under `tests/` as `*_test.cpp` or `*_smoke.cpp` and register them with CTest. Put Godot integration checks in `godot_project/tests/*Smoke.gd` and add their pass markers to `tests/verify.ps1`. For timing changes, assert virtual timestamps and pin transitions. For debugger changes, exercise pause and resume through the main window.

## Commits & Pull Requests

Use short imperative subjects such as `Preserve BIN breakpoints across restarts`. Describe the behavior change, link relevant issues, list verification commands and results, and include screenshots for visible changes.
