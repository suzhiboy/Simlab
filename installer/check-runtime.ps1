param([Parameter(Mandatory)][string]$Install)
$ErrorActionPreference = "Stop"
Set-Location -LiteralPath $Install
$local = "$pwd\.build-local"
$env:APPDATA = Join-Path $env:TEMP ("sl-" + [guid]::NewGuid().ToString("N").Substring(0,8))
$env:LOCALAPPDATA = "$env:APPDATA\local"
$env:SIMLAB_DATA_DIR = "$env:LOCALAPPDATA\SimLab"
New-Item -ItemType Directory -Path $env:SIMLAB_DATA_DIR | Out-Null
$env:SIMLAB_VERIFY_RUN = $null
$env:PATH = "$local\python;$local\llvm\bin;$env:SystemRoot\System32;$env:SystemRoot"
$env:DOTNET_MULTILEVEL_LOOKUP = '0'
$env:DOTNET_ROOT_X64 = $env:DOTNET_ROOT = "$local\dotnet"
$env:PATH = "$local\dotnet;$pwd\godot_project\bin;$env:PATH"
$engine = "Godot_v4.3-stable_mono_win64"
$result = & "$local\$engine\${engine}_console.exe" --path "$pwd\godot_project" --resolution 1000x640 --quit-after 1500 --script res://tests/PortableSmoke.gd -- --build 2>&1
$result
if ($LASTEXITCODE -or ($result -match "ERROR:") -or !($result -match "PORTABLE_PASS") -or
    !($result -match "PORTABLE_BUILD_PASS") -or !(Test-Path "$env:SIMLAB_DATA_DIR\user-builds\*\*.elf") -or
    (Test-Path "$local\user-builds")) { throw "Installed runtime failed" }
"INSTALLED_RUNTIME_PASS"
