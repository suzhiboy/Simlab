param([switch]$TestInstaller, [switch]$BuildSource, [string]$Archive = "")
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$dir = Join-Path $root ('.build-local/便携 试用 ' + [guid]::NewGuid().ToString('N').Substring(0,8))
if (!$Archive) { $Archive = "$root/.build-local/SimLab-win-x64.zip" }
$installer = Join-Path (Split-Path -Parent (Resolve-Path -LiteralPath $Archive).Path) 'Install-SimLab.ps1'
if ($TestInstaller) {
    if ((Split-Path -Leaf $Archive) -cne 'SimLab-win-x64.zip') { throw 'Unexpected archive name' }
    & $installer -Destination $dir
} else {
    [IO.Compression.ZipFile]::ExtractToDirectory((Resolve-Path -LiteralPath $Archive).Path,$dir)
}
$keys = 'PATH','APPDATA','LOCALAPPDATA','DOTNET_ROOT','DOTNET_ROOT_X64','DOTNET_MULTILEVEL_LOOKUP','PYTHONPATH'
$original = @{}
foreach ($key in $keys) { $original[$key] = [Environment]::GetEnvironmentVariable($key) }
function Invoke-PortableCheck([string[]]$Flags) {
    $result = & ./Run-Managed.cmd --resolution 1000x640 --quit-after 700 --script res://tests/PortableSmoke.gd -- @Flags 2>&1
    $result
    if ($LASTEXITCODE -or ($result -match 'ERROR:') -or !($result -match 'PORTABLE_PASS') -or
        (('--isolated' -in $Flags) -and !($result -match 'PRIVATE_RUNTIME_PASS')) -or
        (('--build' -in $Flags) -and !($result -match 'PORTABLE_BUILD_PASS'))) { throw 'Portable check failed' }
}
Push-Location $dir
try {
    $env:PATH = "$env:SystemRoot/System32;$env:SystemRoot"
    $env:APPDATA = Join-Path $env:TEMP ("sl-"+[guid]::NewGuid().ToString("N").Substring(0,8))
    $env:LOCALAPPDATA = "$env:APPDATA/local"
    New-Item -ItemType Directory -Path $env:APPDATA,$env:LOCALAPPDATA | Out-Null
    $env:DOTNET_MULTILEVEL_LOOKUP = '0'
    $env:PYTHONPATH = $null
    $launch = & ./Run-Managed.cmd --resolution 1000x640 --quit-after 700 -- --smoke 2>&1
    $launch
    if ($LASTEXITCODE -or ($launch -match 'ERROR:') -or !($launch -match 'NATIVE_SMOKE_PASS')) { throw 'Startup failed' }
    Invoke-PortableCheck @('--isolated')
    Invoke-PortableCheck @('--isolated','--reopen')
    if ($BuildSource) {
        $env:PATH = $original.PATH
        New-Item -ItemType Directory -Path .build-local/out | Out-Null
        Get-Content "$root/.build-local/out/CMakeCache.txt" | Where-Object { $_ -match '^ARM_(GCC|OBJCOPY):FILEPATH=' } |
            Set-Content .build-local/out/CMakeCache.txt -Encoding utf8
        New-Item -ItemType Directory -Path .build-local/py | Out-Null
        Copy-Item "$root/.build-local/py/elftools" .build-local/py/elftools -Recurse
        Invoke-PortableCheck @('--build')
    }
    Write-Output "PORTABLE_ARCHIVE_PASS $dir"
} finally {
    Pop-Location
    foreach ($key in $keys) { [Environment]::SetEnvironmentVariable($key,$original[$key]) }
}
if ($TestInstaller) {
    Copy-Item "$dir/godot_project/examples/Digit.simlab" "$dir/personal.simlab"
    Add-Content "$dir/examples/pc13/blink.simfw" 'user edit'
    & $installer -Destination $dir -Uninstall
    if ((Test-Path "$dir/Run-Managed.cmd") -or !(Test-Path "$dir/personal.simlab") -or
        !(Test-Path "$dir/examples/pc13/blink.simfw")) { throw 'Unexpected uninstall result' }
    Write-Output 'INSTALL_PASS'
}
