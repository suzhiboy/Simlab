param([Parameter(Mandatory)][string]$Dependencies)
$ErrorActionPreference = 'Stop'
$root = (Get-Location).Path
if (!(Test-Path "$root/godot_project/SimLab.csproj")) { throw 'Run from checkout root' }
if ((git status --porcelain) -or $LASTEXITCODE -or (Test-Path .build-local) -or
    (Test-Path godot_project/.godot)) { throw 'Use a clean checkout' }
$deps = (Resolve-Path -LiteralPath $Dependencies).Path
New-Item -ItemType Directory .build-local/out,.build-local/py | Out-Null
foreach ($name in 'dotnet','Godot_v4.3-stable_mono_win64','py/elftools',
        'godot-cpp-fbbf9ec4efd8f1055d00edb8d926eef8ba4c2cce/LICENSE.md',
        'LICENSE.txt','COPYRIGHT.txt','COPYING','COPYING.LIB') {
    $target = ".build-local/$name"
    if (!(Test-Path (Split-Path $target))) {
        New-Item -ItemType Directory (Split-Path $target) | Out-Null
    }
    Copy-Item -Recurse -LiteralPath "$deps/$name" -Destination $target
}
$bin = "$deps/llvm-mingw-20251104-ucrt-x86_64/bin"
foreach ($tool in 'clang','llvm-objcopy') {
    if (!(Test-Path "$bin/$tool.exe")) { throw "Missing $tool" }
}
@("ARM_GCC:FILEPATH=$bin/clang.exe","ARM_OBJCOPY:FILEPATH=$bin/llvm-objcopy.exe") |
    Set-Content .build-local/out/CMakeCache.txt -Encoding utf8
& ./tests/verify.ps1 -Vulkan
& "$PSScriptRoot/candidate.ps1"
& ./tests/portable.ps1 -TestInstaller
& "$PSScriptRoot/check-gate.ps1"
& "$PSScriptRoot/candidate.ps1" -VerifyOnly
