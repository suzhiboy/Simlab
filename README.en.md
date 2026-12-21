<p align="center"><img src="docs/SimLab.png" width="640" alt="SimLab"></p>

<p align="center"><strong>Wire a Blue Pill in 3D, step through C, and trace the signals on its pins.</strong></p>

<p align="center">
  <a href="https://github.com/suzhiboy/STM32-Native-Lab/releases/tag/v0.33.2"><img alt="Installer v0.33.2" src="https://img.shields.io/badge/installer-v0.33.2-287e73?style=flat-square"></a>
  <img alt="Windows x64" src="https://img.shields.io/badge/Windows-x64-316899?style=flat-square">
  <img alt="STM32F103" src="https://img.shields.io/badge/MCU-STM32F103-394653?style=flat-square">
  <img alt="Godot 4.3 .NET" src="https://img.shields.io/badge/Godot-4.3%20.NET-416d91?style=flat-square">
  <a href="LICENSE"><img alt="GPL-2.0-only" src="https://img.shields.io/badge/license-GPL--2.0--only-57616c?style=flat-square"></a>
</p>

<p align="center"><a href="README.md">简体中文</a> · <strong>English</strong></p>

[Download installer](https://github.com/suzhiboy/STM32-Native-Lab/releases) · [Build on Windows](#build-on-windows) · [First blink](docs/QUICKSTART.md) · [Handbook (中文)](HANDBOOK.md) · [Report a bug](https://github.com/suzhiboy/STM32-Native-Lab/issues)

![SimLab showing a Blue Pill and live pin activity](docs/English1600.png)

## Build your own community plugins

**Want to see your board in SimLab?** Start with the [Slate 40 example](examples/model.py), swap in your 3D model, map the header pins, and build a `.simpack`. Install it offline in the extension manager, restart SimLab, and select your board in **New Project**.

You can also design a lab around existing component templates and include wiring instructions and troubleshooting tips. Plugins use declarative data packages and run no third-party scripts. [Creator guide (中文)](docs/CREATOR.md) · [Package format (中文)](docs/SIMPACK.md)

**If you like SimLab, give it a ⭐ Star on GitHub to help others discover it.**

## What happens when you pull a wire?

Open **Input Capture** and connect **PA0** to **PA6**. PA0 generates a 1 kHz PWM signal. Press **F5** and watch the serial terminal. The timer should measure **1,000 µs** between rising edges.

Stop with **Shift+F5**, remove the jumper and run again. The readings disappear. Compare the two pins in the logic analyzer. Which one is still toggling?

| 3D workbench | Logic analyzer |
| --- | --- |
| ![Breadboard and jumper wires](docs/breadboard.png) | ![Four digital traces](docs/analyzer.png) |
| Press **F7** to add parts, then place the board and try automatic routing. | Press **F12** in the scene to compare edges and measure pulse widths with cursors. |

## Explore the lab

| Topic | Try it |
| --- | --- |
| GPIO and interrupts | [Troubleshoot two buttons](docs/DUAL_DEMO.md) or [compare three interrupt lines](docs/SIMULATION23.md). |
| Timers and sampling | Inspect the [input capture firmware](firmware/capture.c) or [ADC dimmer](firmware/adc_dimmer.c). |
| C debugging | Open the [multi-file example](examples/pc13). Pause with **F8**, toggle a breakpoint with **F9** and step with **F11**. |
| Custom hardware | Explore the [board package format](docs/SIMPACK.md) and [component guide](docs/CREATOR.md). |

## Build on Windows

**Windows 10/11 x64** · [Download the full installer](https://github.com/suzhiboy/STM32-Native-Lab/releases/download/v0.33.2/SimLab-Setup-x64.exe). Requires Vulkan. The installer is unsigned. Verify SHA-256 on the release page. For source builds, follow the steps below.

1. Prepare Windows x64 with Vulkan drivers, PowerShell 7, Python 3.9+, CMake 3.22+, Ninja, a C++20 compiler and the Arm GNU Toolchain. Put `arm-none-eabi-gcc` and `arm-none-eabi-objcopy` on your PATH.
2. Prepare compatible x64 builds of Unicorn 2 and libelf, plus a Godot 4.3-compatible godot-cpp checkout. Adjust the paths below and run from the repository root.

```powershell
python -m pip install -r tools/requirements-debug.txt
$godotCpp = 'C:\deps\godot-cpp'
$unicorn = 'C:\deps\unicorn'
$libelf = 'C:\deps\libelf'
cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release "-DGODOT_CPP_DIR=$godotCpp" "-DSIM_UNICORN_ROOT=$unicorn" "-DSIM_LIBELF_ROOT=$libelf" "-DSIM_RUNTIME_DLLS=$unicorn/bin/libunicorn.dll"
cmake --build build --parallel
ctest --test-dir build --output-on-failure
```

3. Check for `simbridge.dll` and its dependencies in `godot_project/bin/`. Dynamic LLVM-MinGW builds may also need `libc++.dll` and `libunwind.dll`. Check for ELF, BIN and debug JSON files in `godot_project/firmware/`.
4. Extract the x64 .NET 8 SDK into `.build-local/dotnet/` and Godot 4.3 .NET into `.build-local/Godot_v4.3-stable_mono_win64/`. Keep the console executable and GodotSharp folder together. Double-click [Run-Managed.cmd](Run-Managed.cmd). Choose **中文 / EN** on the welcome screen or in **F1** help.

## Simulation scope

SimLab includes 15 experiments. C# manages sessions and wiring, Godot renders the workbench, and C++ and Unicorn execute ARM firmware. The CPU uses a fixed instruction budget per unit of virtual time. Peripheral support is partial. Use a physical board to validate electrical behavior and hardware timing.

## License and compatibility

Copyright © 2026 suzhiboy. SimLab code, documentation, artwork, examples and both original board packs are licensed under [GPL-2.0-only](LICENSE). Commercial use, modification and redistribution are permitted under GPLv2. Third-party components retain their respective licenses.

The public Blue Pill and Cross 40 packages have different checksums from the local trial versions. Keep the original environment and files if your project pins an older checksum.

[Project recovery](docs/PROJECT_FORMAT.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md)
