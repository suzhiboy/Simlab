# Run from this checkout with PowerShell. Tests the DLL actually loaded by the desktop app.
param([string]$BuildDir = '.build-local/out', [switch]$Vulkan)
$ErrorActionPreference = 'Stop'
Push-Location (Split-Path -Parent $PSScriptRoot)
$originalBoards = $env:SIMLAB_BOARD_ROOT
$originalPath = $env:PATH
$originalRun = $env:SIMLAB_VERIFY_RUN
$runId = [guid]::NewGuid().ToString('N')
$localRoot = Join-Path (Get-Location) '.build-local'
$runRoot = Join-Path $localRoot "verify-$runId"
$created = $false
try {
    New-Item -ItemType Directory -Path $runRoot -ErrorAction Stop | Out-Null
    $created = $true
    $env:SIMLAB_VERIFY_RUN = $runId
    $env:PATH = "$(Resolve-Path godot_project/bin);$env:PATH"
    $launchers = @(Get-ChildItem -File -Filter 'Run-*.cmd')
    if ($launchers.Count -ne 1 -or $launchers[0].Name -ne 'Run-Managed.cmd') {
        throw 'Expected Run-Managed.cmd as the only desktop launcher'
    }
    python tests/build_archive_test.py
    if ($LASTEXITCODE) { throw 'Build archive checks failed' }
    python tests/behavior32_test.py
    if ($LASTEXITCODE) { throw 'Component contract failed' }
    python tests/simpack_test.py
    if ($LASTEXITCODE) { throw 'Board package checks failed' }
    $env:SIMLAB_BOARD_ROOT = Join-Path $runRoot 'boards'
    python tools/simpack.py install examples/cross40.simpack --root $env:SIMLAB_BOARD_ROOT
    if ($LASTEXITCODE) { throw 'Board package installation failed' }
    $kit = "$env:SIMLAB_BOARD_ROOT-kit"
    python tools/creator.py init $kit
    if ($LASTEXITCODE) { throw 'Creator starter failed' }
    python tools/creator.py check $kit
    if ($LASTEXITCODE) { throw 'Creator validation failed' }
    python tools/simpack.py install "$kit/board.simpack"
    if ($LASTEXITCODE) { throw 'Model installation failed' }
    python tests/board_limits.py "$env:SIMLAB_BOARD_ROOT-invalid"
    if ($LASTEXITCODE) { throw 'Boundary fixtures failed' }
    $before = python tools/repo_check.py worktree
    if ($LASTEXITCODE -or !$before) { throw 'Cannot fingerprint verification inputs' }
    & ./tools/managed.ps1 -BuildOnly
    $assembly = 'godot_project/.godot/mono/temp/bin/Debug/SimLab.dll'
    $digest = (Get-FileHash $assembly).Hash
    $bridge = (Get-FileHash godot_project/bin/simbridge.dll).Hash
    $markers = [System.Collections.Generic.HashSet[string]]::new()
    function Invoke-LabCheck([string]$Marker, [string[]]$Options) {
        $lines = & ./Run-Managed.cmd --quit-after 1200 @Options 2>&1
        $code = $LASTEXITCODE
        foreach ($line in $lines) {
            if ("$line" -match '^([A-Z0-9_]+_PASS)\b') { [void]$markers.Add($Matches[1]) }
        }
        $lines
        if ($code -ne 0 -or ($lines -match 'ERROR:') -or !($lines -match $Marker)) {
            throw "Godot test failed: $Options"
        }
    }
    & .\tests\bin\core_smoke.exe godot_project/firmware/blink_uart.elf godot_project/firmware/blink_uart.bin
    if ($LASTEXITCODE -ne 0) { throw 'Core smoke failed' }
    & .\tests\bin\debug_smoke.exe godot_project/firmware/blink_uart.elf godot_project/firmware/blink_uart.bin
    if ($LASTEXITCODE -ne 0) { throw 'Debugger core failed' }
    Invoke-LabCheck 'SVD_PASS' @('--headless','--script','res://tests/SvdSmoke.gd')
    Invoke-LabCheck "SESSION_PASS managed=true" @('--headless','--script','res://tests/SessionSmoke.gd')
    Write-Output 'LAUNCHER_PASS Run-Managed.cmd managed=true'
    Invoke-LabCheck 'LIFECYCLE_PASS' @('--headless','--script','res://tests/LifecycleSmoke.gd')
    $profileId = [Guid]::NewGuid().ToString('N')
    Invoke-LabCheck 'RECOVERY_WRITTEN' @('--headless','--script','res://tests/RecoverySmoke.gd','--',$profileId,'write')
    Invoke-LabCheck 'RECOVERY_PASS' @('--headless','--script','res://tests/RecoverySmoke.gd','--',$profileId,'read')
    Invoke-LabCheck 'INPUT_LIMITS_PASS' @('--headless','--script','res://tests/InputLimitsSmoke.gd')
    Invoke-LabCheck 'PROJECT_PASS' @('--headless','--script','res://tests/ProjectSmoke.gd')
    Invoke-LabCheck 'PIPE_PASS' @('--headless','--script','res://tests/PipeSmoke.gd')
    Invoke-LabCheck 'BREADBOARD_PASS' @('--headless','--script','res://tests/BreadboardSmoke.gd')
    Invoke-LabCheck 'MOUNT_WRITTEN' @('--headless','--script','res://tests/MountingSmoke.gd','--',$profileId,'write')
    Invoke-LabCheck 'MOUNT_REOPEN_PASS' @('--headless','--script','res://tests/MountingSmoke.gd','--',$profileId,'read')
    Invoke-LabCheck 'BLUEPILL_PASS' @('--headless','--script','res://tests/BluePillSmoke.gd')
    Invoke-LabCheck 'INSERTION_PASS' @('--headless','--script','res://tests/InsertionSmoke.gd')
    Invoke-LabCheck 'MOUNTING_PASS' @('--headless','--script','res://tests/MountingSmoke.gd')
    Invoke-LabCheck 'TOPOLOGY_PASS' @('--headless','--script','res://tests/TopologySmoke.gd')
    Invoke-LabCheck 'INPUT_PASS' @('--headless','--script','res://tests/InputSmoke.gd')
    Invoke-LabCheck 'PARTS_PASS' @('--headless','--script','res://tests/PartsSmoke.gd')
    Invoke-LabCheck 'WIRING_PASS' @('--headless','--script','res://tests/WiringSmoke.gd')
    $fixtureArgs = @()
    $matrix = Join-Path $BuildDir 'peripheral_test.exe'
    if (Test-Path -LiteralPath $matrix) {
        $fixtures = (Resolve-Path (Join-Path $BuildDir 'fixtures')).Path
        Push-Location $BuildDir
        try {
            & .\peripheral_test.exe fixtures
            if ($LASTEXITCODE -ne 0) { throw 'Peripheral matrix failed' }
        } finally { Pop-Location }
        $fixtureArgs = @('--', "--fixtures=$fixtures")
    } else {
        Write-Warning 'Peripheral fixtures unavailable. Build with SIM_TEST_ARM_CC to enable the full matrix.'
    }
    $timerTest = Join-Path $BuildDir 'timer_test.exe'
    if (Test-Path -LiteralPath $timerTest) {
        $timerArgs = @('godot_project/firmware/timer_pwm.elf','godot_project/firmware/timer_pwm.bin')
        $irq = Join-Path $BuildDir 'fixtures/irq.elf'
        if (Test-Path -LiteralPath $irq) { $timerArgs += $irq }
        & $timerTest @timerArgs
        if ($LASTEXITCODE -ne 0) { throw 'Timer test failed' }
    }
    $uartTest = Join-Path $BuildDir 'uart_test.exe'
    if (Test-Path -LiteralPath $uartTest) {
        & $uartTest godot_project/firmware/uart_lab.elf godot_project/firmware/uart_lab.bin
        if ($LASTEXITCODE -ne 0) { throw 'UART replay test failed' }
    }
    foreach ($ext in 'elf','bin') {
        Invoke-LabCheck 'UART_LAB_PASS' @('--headless','--','--smoke',"--firmware=res://firmware/uart_lab.$ext")
        Invoke-LabCheck 'NATIVE_SMOKE_PASS' @('--headless','--','--smoke',"--firmware=res://firmware/timer_pwm.$ext")
        Invoke-LabCheck 'NATIVE_SMOKE_PASS' @('--headless','--','--smoke',"--firmware=res://firmware/blink_uart.$ext")
    }
    Invoke-LabCheck 'UART_PANEL_PASS' @('--headless','--script','res://tests/UartSmoke.gd')
    Invoke-LabCheck 'TERMINAL_PASS' @('--headless','--script','res://tests/TerminalSmoke.gd')
    Invoke-LabCheck 'DIGIT_PASS' @('--headless','--script','res://tests/DigitSmoke.gd')
    Invoke-LabCheck 'ANALYZER_PASS' @('--headless','--script','res://tests/AnalyzerSmoke.gd')
    Invoke-LabCheck 'EXTI_UI_PASS' @('--headless','--script','res://tests/ExtiSmoke.gd')
    Invoke-LabCheck 'PWM_DEVICE_PASS' @('--headless','--script','res://tests/PwmDeviceSmoke.gd')
    Invoke-LabCheck 'MATRIX_PASS' @('--headless','--script','res://tests/MatrixSmoke.gd')
    Invoke-LabCheck 'ANALOG_PASS' @('--headless','--script','res://tests/AnalogSmoke.gd')
    Invoke-LabCheck 'SAMPLING_PASS' @('--headless','--script','res://tests/SamplingSmoke.gd')
    Invoke-LabCheck 'DMA_UI_PASS' @('--headless','--script','res://tests/DmaSmoke.gd')
    Invoke-LabCheck 'INCIDENT_PASS' @('--headless','--script','res://tests/IncidentSmoke.gd')
    Invoke-LabCheck 'BUS_UI_PASS' @('--headless','--script','res://tests/BusSmoke.gd')
    Invoke-LabCheck 'PROBE_PASS' @('--headless','--script','res://tests/ProbeSmoke.gd')
    Invoke-LabCheck 'EXPERIMENT_PASS' @('--headless','--script','res://tests/ExperimentSmoke.gd')
    $hal = Test-Path -LiteralPath '.build-local/hal-sdk/hal/Src/stm32f1xx_hal_gpio.c'
    if ($hal) {
        python -X utf8 tests/multifile_test.py
        if ($LASTEXITCODE) { throw 'Multi-file project build failed' }
        Invoke-LabCheck 'COMPILER_PASS' @('--headless','--script','res://tests/CompilerSmoke.gd')
    } else {
        Write-Warning 'HAL compiler test skipped. Run tools/setup-hal.ps1 to enable it.'
    }
    if ($env:SIMLAB_WASMTIME -eq '1') {
        python -X utf8 tests/wasm32_test.py
        if ($LASTEXITCODE) { throw 'Wasmtime sensor pilot failed' }
    }
    if ($env:SIMLAB_NGSPICE) {
        $mixed = Join-Path $BuildDir 'mixed_test.exe'
        if (!(Test-Path -LiteralPath $mixed)) { throw 'Build the mixed_test target before ngspice verification' }
        python -X utf8 tests/spice31.py --replay $mixed
        if ($LASTEXITCODE) { throw 'Analog experiment failed' }
    }
    if ($env:SIMLAB_RENODE) {
        python -X utf8 tests/renode30.py
        if ($LASTEXITCODE) { throw 'Renode pilot failed' }
    }
    $nativeDebug = Invoke-LabCheck 'DEBUG_SMOKE_PASS' @('--headless','--script','res://tests/DebuggerSmoke.gd')
    $nativeDebug
    if ($env:SIMLAB_GDB) {
        $external = python -X utf8 tests/adapter29.py
        $external
        if ($LASTEXITCODE -or "$external" -notmatch 'GDB_DAP_PASS (breakpoint=\w+ step=\w+ source=\w+) blink_count=0->1' -or
            !("$nativeDebug".Contains($Matches[1])) -or !("$nativeDebug".Contains('blink_count=0->1'))) {
            throw 'External debugger disagrees with SimBridge'
        }
    }
    Invoke-LabCheck 'DEBUG_PANEL_SMOKE_PASS' @('--headless','--script','res://tests/DebuggerPanelSmoke.gd')
    Invoke-LabCheck 'COMPLETION_PASS' @('--headless','--script','res://tests/CompletionSmoke.gd')
    Invoke-LabCheck 'CODE_EDITOR_PASS' @('--headless','--script','res://tests/CodeEditorSmoke.gd')
    Invoke-LabCheck 'EXPLORER_PASS' @('--headless','--script','res://tests/ExplorerSmoke.gd')
    Invoke-LabCheck 'UNIFIED_SMOKE_PASS' @('--headless','--script','res://tests/UnifiedSmoke.gd')
    $scriptPath = (Resolve-Path tests/workbench_smoke.gd).Path
    Invoke-LabCheck 'WORKBENCH_SMOKE_PASS' (@('--headless','--script',$scriptPath) + $fixtureArgs)
    if ($Vulkan) {
        Invoke-LabCheck 'LOAD_PROGRAM_PASS' @('--headless','--script','res://tests/LoadProgramSmoke.gd')
        Invoke-LabCheck 'COMPLETION_PASS' @('--resolution','1000x640','--script','res://tests/CompletionSmoke.gd')
        Invoke-LabCheck 'CODE_EDITOR_PASS' @('--resolution','1000x640','--script','res://tests/CodeEditorSmoke.gd')
        Invoke-LabCheck 'EXPLORER_PASS' @('--resolution','1000x640','--script','res://tests/ExplorerSmoke.gd')
        Invoke-LabCheck 'VERSION_PASS' @('--resolution','1000x640','--script','res://tests/VersionSmoke.gd')
        Invoke-LabCheck 'POINTS_PASS' @('--resolution','1000x640','--script','res://tests/PointsSmoke.gd')
        Invoke-LabCheck 'PAUSE_PASS' @('--resolution','1000x640','--script','res://tests/PauseSmoke.gd')
        foreach ($size in '1000x640','1600x1000') {
            Invoke-LabCheck 'LSP_OPTIONAL_PASS' @('--resolution',$size,'--script','res://tests/LanguageServerSmoke.gd')
        }
        Invoke-LabCheck 'SEMANTIC_PASS' @('--resolution','1000x640','--script','res://tests/SemanticSmoke.gd')
        Invoke-LabCheck 'DIAGNOSTICS_PASS' @('--resolution','1000x640','--script','res://tests/DiagnosticsSmoke.gd')
        Invoke-LabCheck 'NAVIGATION_PASS' @('--resolution','1000x640','--script','res://tests/NavigationSmoke.gd')
        Invoke-LabCheck 'ONBOARDING_PASS' @('--resolution','1000x640','--script','res://tests/OnboardingSmoke.gd')
        Invoke-LabCheck 'PROJECT_PASS' @('--resolution','1000x640','--script','res://tests/ProjectSmoke.gd')
        Invoke-LabCheck 'PIPE_PASS' @('--resolution','1000x640','--script','res://tests/PipeSmoke.gd')
        Invoke-LabCheck 'FIRST_LAB_PASS' @('--resolution','1000x640','--script','res://tests/FirstLabSmoke.gd')
        Invoke-LabCheck 'JUMPER_PASS' @('--resolution','1000x640','--script','res://tests/JumperSmoke.gd')
        Invoke-LabCheck 'ASSIGN_PASS' @('--resolution','1000x640','--script','res://tests/AssignSmoke.gd')
        Invoke-LabCheck 'PINTRACE_PASS' @('--resolution','1000x640','--script','res://tests/PinTraceSmoke.gd')
        Invoke-LabCheck 'REPAIR_PASS' @('--resolution','1000x640','--script','res://tests/RepairSmoke.gd')
        Invoke-LabCheck 'ENVIRONMENT_PASS' @('--resolution','1000x640','--script','res://tests/EnvironmentSmoke.gd')
        Invoke-LabCheck 'DUAL_BOARD_PASS' @('--resolution','1000x640','--script','res://tests/DualBoardSmoke.gd')
        Invoke-LabCheck 'TERMINALS_PASS' @('--resolution','1000x640','--script','res://tests/TerminalsSmoke.gd')
        Invoke-LabCheck 'DUAL_GUIDE_PASS' @('--resolution','1000x640','--script','res://tests/DualGuideSmoke.gd')
        Invoke-LabCheck 'DRAFTS_PASS' @('--resolution','1000x640','--script','res://tests/DraftsSmoke.gd')
        Invoke-LabCheck 'CLONE_PASS' @('--resolution','1000x640','--script','res://tests/CloneSmoke.gd')
        Invoke-LabCheck 'PORTABLE_PASS' @('--resolution','1000x640','--script','res://tests/PortableSmoke.gd')
        Invoke-LabCheck 'AUTO_WIRE_PASS' @('--resolution','1000x640','--script','res://tests/AutoWireSmoke.gd')
        Invoke-LabCheck 'BREADBOARD_PASS' @('--resolution','1000x640','--script','res://tests/BreadboardSmoke.gd')
        Invoke-LabCheck 'PAUSE_PASS' @('--resolution','1000x640','--script','res://tests/PauseSmoke.gd','--','--cross')
        Invoke-LabCheck 'PORTABLE_PASS' @('--resolution','1000x640','--script','res://tests/PortableSmoke.gd','--','--cross')
        Invoke-LabCheck 'EXTENSIONS_PASS' @('--resolution','1000x640','--script','res://tests/ExtensionsSmoke.gd')
        foreach ($size in '1000x640','1600x1000') {
            Invoke-LabCheck 'CAPTURE_PASS' @('--resolution',$size,'--script','res://tests/CaptureSmoke.gd')
        }
        Invoke-LabCheck 'MULTIEXTI_PASS' @('--resolution','1000x640','--script','res://tests/MultiExtiSmoke.gd')
        Invoke-LabCheck 'LANGUAGE_PASS' @('--resolution','1000x640','--script','res://tests/LanguageSmoke.gd')
        Invoke-LabCheck 'GENERATOR_PASS' @('--resolution','1000x640','--script','res://tests/GeneratorSmoke.gd')
        Invoke-LabCheck 'INPUT_LIMITS_PASS' @('--resolution','1000x640','--script','res://tests/InputLimitsSmoke.gd')
        Invoke-LabCheck 'CREATOR_PASS' @('--resolution','1000x640','--script','res://tests/CreatorSmoke.gd')
        Invoke-LabCheck 'REGISTRY_PASS' @('--resolution','1000x640','--script','res://tests/RegistrySmoke.gd')
        Invoke-LabCheck 'BLUEPILL_PASS' @('--resolution','1000x640','--script','res://tests/BluePillSmoke.gd')
        Invoke-LabCheck 'INSERTION_PASS' @('--resolution','1000x640','--script','res://tests/InsertionSmoke.gd')
        Invoke-LabCheck 'MOUNTING_PASS' @('--resolution','1000x640','--script','res://tests/MountingSmoke.gd')
        Invoke-LabCheck 'ROUTING_PASS' @('--resolution','1000x640','--script','res://tests/TopologySmoke.gd')
        Invoke-LabCheck 'INPUT_3D_PASS' @('--resolution','1000x640','--script','res://tests/InputSmoke.gd')
        Invoke-LabCheck 'PART_EDITOR_PASS' @('--resolution','1000x640','--script','res://tests/PartsSmoke.gd')
        Invoke-LabCheck 'WIRE_DRAG_PASS' @('--resolution','1000x640','--script','res://tests/WiringSmoke.gd')
        Invoke-LabCheck 'UART_PANEL_PASS' @('--resolution','1000x640','--script','res://tests/UartSmoke.gd')
        Invoke-LabCheck 'TERMINAL_PASS' @('--resolution','1000x640','--script','res://tests/TerminalSmoke.gd')
        Invoke-LabCheck 'DIGIT_PASS' @('--resolution','1000x640','--script','res://tests/DigitSmoke.gd')
        Invoke-LabCheck 'ANALYZER_PASS' @('--resolution','1000x640','--script','res://tests/AnalyzerSmoke.gd')
        Invoke-LabCheck 'EXTI_UI_PASS' @('--resolution','1000x640','--script','res://tests/ExtiSmoke.gd')
        Invoke-LabCheck 'PWM_DEVICE_PASS' @('--resolution','1000x640','--script','res://tests/PwmDeviceSmoke.gd')
        Invoke-LabCheck 'MATRIX_PASS' @('--resolution','1000x640','--script','res://tests/MatrixSmoke.gd')
        Invoke-LabCheck 'ANALOG_PASS' @('--resolution','1000x640','--script','res://tests/AnalogSmoke.gd')
        Invoke-LabCheck 'SAMPLING_PASS' @('--resolution','1000x640','--script','res://tests/SamplingSmoke.gd')
        Invoke-LabCheck 'DMA_UI_PASS' @('--resolution','1000x640','--script','res://tests/DmaSmoke.gd')
        Invoke-LabCheck 'INCIDENT_PASS' @('--resolution','1000x640','--script','res://tests/IncidentSmoke.gd')
        Invoke-LabCheck 'BUS_UI_PASS' @('--resolution','1000x640','--script','res://tests/BusSmoke.gd')
        Invoke-LabCheck 'PROBE_PASS' @('--resolution','1000x640','--script','res://tests/ProbeSmoke.gd')
        foreach ($size in '1000x640','1600x1000') {
            Invoke-LabCheck 'EXPERIMENT_PASS' @('--resolution',$size,'--script','res://tests/ExperimentSmoke.gd')
        }
        Invoke-LabCheck 'CATALOG_IO_PASS' @('--resolution','1000x640','--script','res://tests/CatalogSmoke.gd')
        if ($hal) {
            Invoke-LabCheck 'COMPILER_PASS' @('--resolution','1000x640','--script','res://tests/CompilerSmoke.gd')
        }
        Invoke-LabCheck 'DEBUG_UI_SMOKE_PASS' @('--script','res://tests/DebuggerWindowSmoke.gd')
        Invoke-LabCheck 'UNIFIED_SMOKE_PASS' @('--resolution','1000x640','--script','res://tests/UnifiedSmoke.gd')
        Invoke-LabCheck 'NATIVE_SMOKE_PASS' @('--','--smoke')
        foreach ($size in '1000x640','1600x1000') {
            Invoke-LabCheck 'SVD_PASS' @('--resolution',$size,'--script','res://tests/SvdSmoke.gd')
            Invoke-LabCheck 'WORKSPACE_PASS' @('--resolution',$size,'--script','res://tests/WorkspaceSmoke.gd')
            Invoke-LabCheck 'WORKBENCH_SMOKE_PASS' (@('--resolution',$size,'--script',$scriptPath) + $fixtureArgs)
        }
    }
    $required = @('DEBUG_CAPABILITIES_PASS','CENTER_PASS','DUAL_UI_PASS','TRACE_PASS','TIM3_BREAK_PASS','EXPERIMENT_PASS','PROBE_PASS','PERIOD_PASS')
    if ($hal) { $required += 'REBUILD_PASS' }
    if ($Vulkan) { $required += @('CATALOG_PASS','FEEDBACK_PASS','LESSON_SWITCH_PASS','BUTTON_PINS_PASS','CAPTURE_GUIDE_PASS') }
    if ($markers.Contains('CLANGD_PASS')) { $required += @('LIVE_ISSUES_PASS','LSP_NAVIGATION_PASS') }
    foreach ($marker in $required) {
        if (!$markers.Contains($marker)) { throw "Missing regression marker: $marker" }
    }
    $after = python tools/repo_check.py worktree
    if ($LASTEXITCODE -or $before -ne $after -or $bridge -ne (Get-FileHash godot_project/bin/simbridge.dll).Hash -or
        $digest -ne (Get-FileHash $assembly).Hash) {
        throw 'Sources or binaries changed during verification'
    }
    Set-Content -LiteralPath '.build-local/csharp-inputs.sha256' -Value $after -Encoding ascii
    Write-Output "CSHARP_PASS assembly=$digest bridge=$bridge Vulkan=$Vulkan"
} finally {
    $env:SIMLAB_BOARD_ROOT = $originalBoards
    $env:PATH = $originalPath
    $env:SIMLAB_VERIFY_RUN = $originalRun
    Pop-Location
    if ($created -and (Resolve-Path -LiteralPath $runRoot).Path -eq (Join-Path $localRoot "verify-$runId") -and
        !((Get-Item -LiteralPath $runRoot).Attributes -band [IO.FileAttributes]::ReparsePoint) -and
        !(Get-ChildItem -LiteralPath $runRoot -Recurse -Force -Attributes ReparsePoint)) {
        Remove-Item -LiteralPath $runRoot -Recurse -Force
    }
}
