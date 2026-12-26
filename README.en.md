<p align="center"><img src="docs/SimLab.png" width="360" alt="SimLab"></p>

<p align="center"><strong>Wire a virtual breadboard on Windows, run STM32F103 firmware and find where a signal drops out.</strong><br>
Compare C breakpoints with pin traces in one 3D workbench. Pull a jumper to reproduce a fault.</p>

<p align="center">
  <a href="https://github.com/suzhiboy/Simlab/releases/tag/v0.34.0"><img alt="Installer v0.34.0" src="https://img.shields.io/badge/installer-v0.34.0-287e73?style=flat-square"></a>
  <img alt="Windows x64" src="https://img.shields.io/badge/Windows-x64-316899?style=flat-square">
  <img alt="STM32F103" src="https://img.shields.io/badge/MCU-STM32F103-394653?style=flat-square">
  <img alt="Godot 4.3 .NET" src="https://img.shields.io/badge/Godot-4.3%20.NET-416d91?style=flat-square">
  <a href="LICENSE"><img alt="GPL-2.0-only" src="https://img.shields.io/badge/license-GPL--2.0--only-57616c?style=flat-square"></a>
</p>

<p align="center"><a href="README.zh-CN.md">简体中文</a> · <strong><a href="https://github.com/suzhiboy/Simlab/releases/download/v0.34.0/SimLab-Setup-x64.exe">Download for Windows</a></strong> · <a href="#demo">30-second demo</a> · <a href="HANDBOOK.md">Handbook (中文)</a> · <a href="#build">Build from source</a></p>

![SimLab running STM32 input capture, removing the jumper and comparing PA0 and PA6](docs/SimLab-Capture.gif)

**Windows 10/11 x64 · 139 MiB · Vulkan required.** The installer includes the runtime, C compiler and code completion. It’s unsigned. Open PowerShell in your download folder and run `Get-FileHash .\SimLab-Setup-x64.exe -Algorithm SHA256`. Compare the hash with the [release page](https://github.com/suzhiboy/Simlab/releases/tag/v0.34.0). If it matches, run the installer, choose an empty writable folder and launch SimLab from Start.

Starting with v0.34.0, the Windows installer adds a daily update check on startup and a “SimLab 检查更新” Start menu shortcut. Install v0.34.0 manually once if upgrading from an earlier version. When a newer version is found, SimLab asks whether to download and run the installer. The download is checked against the published `SHA256SUMS.txt` file before it starts. A failed or unavailable check never blocks the simulator. The source-tree `Run-Managed.cmd` launcher does not perform network checks.

> Godot 4.3 .NET renders the scene, C# tracks connections, and C++ and Unicorn execute ARM firmware. Use SimLab to debug digital signals and firmware logic. Virtual time uses a fixed instruction budget and peripheral coverage is partial. Verify electrical behavior and exact timing on hardware.

## Three shortcuts for debugging firmware

- Skip toolchain setup. Open a bundled lab and press **F5**.
- Serial output stopped? Use **F12** to check whether the signal reached the input.
- Wondering how far the interrupt handler got? Set a breakpoint with **F9** instead of rebuilding with extra logging.

<a id="demo"></a>

## 30-second demo: Does the timer stop when you pull a jumper?

1. **Open the experiment library** and search for `PA6`. The [input capture example](godot_project/examples/Capture.simlab) already connects PA0 to PA6.
2. **Press F5.** The serial terminal prints `1000 us`. PA0 generates a 1 kHz PWM signal, so PA6 sees rising edges one millisecond apart.
3. **Stop with Shift+F5.** In wiring mode, select the jumper and press Delete. Run again with F5. The terminal stops reporting new periods. Press F12 in the 3D scene. PA0 still toggles but PA6 no longer sees matching edges. Check the connection first.

| Workspace | Try this | When it helps |
| --- | --- | --- |
| 3D breadboard | Toggle wiring mode with F7, select an LED and open automatic routing | Check which GPIO drives the LED without hunting through a pinout |
| Logic analyzer | Press F12 and measure the period with cursors | When the terminal goes quiet, check whether the signal reached the input |
| C editor | Set a breakpoint with F9, pause with F6 and step one instruction with F11 | Inspect the [capture interrupt handler](firmware/capture.c) without adding print statements |

<details>
<summary>Explore all 15 experiments</summary>

- **Buttons and interrupts** — Button-controlled LED, blink rate, software debouncing, external interrupt, [dual buttons](docs/DUAL_DEMO.md), three interrupt lines.
- **Timers and sampling** — [Input capture](docs/SIMULATION23.md), RGB and servo control, analog dimming, DMA sampling and copying, continuous sampling.
- **Displays and input** — Onboard LED and probe, serial seven-segment display, matrix keypad, temperature and humidity on OLED.

</details>

## Community plugins: bring your own board layout

Install [Cross 40](examples/cross40.simpack) offline in the extension manager. Restart SimLab and select it in **New Project**. PC13 moves from J2.2 on the Blue Pill to J2.5 on Cross 40. Where would you connect the LED to run the same blink firmware?

Adapt the [Slate 40 example](examples/model.py) to change the 3D model and pin mapping without rebuilding SimLab. The loader reads declarative `.simpack` data and runs no third-party scripts. Board layouts use existing MCU models. [Creator guide (中文)](docs/CREATOR.md) · [Package format (中文)](docs/SIMPACK.md)

<a id="build"></a>

<details>
<summary><strong>Build from source on Windows x64</strong></summary>

Install PowerShell 7, Python 3.9+, CMake 3.22+, Ninja, a C++20 compiler and the Arm GNU Toolchain. Put `arm-none-eabi-gcc` and `arm-none-eabi-objcopy` on PATH. Prepare matching x64 builds of Unicorn 2 and libelf and a Godot 4.3-compatible godot-cpp checkout. [Dependency sources](https://github.com/suzhiboy/Simlab/releases/tag/v0.34.0) are available. Adjust these paths and run from the repository root.

```powershell
python -m pip install -r tools/requirements-debug.txt
$godotCpp = 'C:\deps\godot-cpp'
$unicorn = 'C:\deps\unicorn'
$libelf = 'C:\deps\libelf'
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release "-DGODOT_CPP_DIR=$godotCpp" "-DSIM_UNICORN_ROOT=$unicorn" "-DSIM_LIBELF_ROOT=$libelf" "-DSIM_RUNTIME_DLLS=$unicorn/bin/libunicorn.dll"
cmake --build build --parallel
ctest --test-dir build --output-on-failure
```

Check for `simbridge.dll` and its dependencies in `godot_project/bin/` and ELF, BIN and debug indexes in `godot_project/firmware/`. Extract the x64 .NET 8 SDK into `.build-local/dotnet/` and Godot 4.3 .NET into `.build-local/Godot_v4.3-stable_mono_win64/`. Keep the GodotSharp folder intact. Double-click [Run-Managed.cmd](Run-Managed.cmd) and select English on the welcome screen or in F1 help.

</details>

## License and contributions

© 2026 suzhiboy. Original code, documentation, artwork, examples and the Blue Pill and Cross 40 packs use [GPL-2.0-only](LICENSE). Third-party components retain their own licenses. Both packs were rebuilt for v0.33.2. If your project pins an older checksum, keep the previous environment and [back up your project](docs/PROJECT_FORMAT.md).

[Contribute](CONTRIBUTING.md) · [Report an issue](https://github.com/suzhiboy/Simlab/issues) · [Security](SECURITY.md)

If SimLab helped you track down a misplaced jumper, please [give it a star on GitHub](https://github.com/suzhiboy/Simlab). ⭐
