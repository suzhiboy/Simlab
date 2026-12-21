param([switch]$Verify, [switch]$Vulkan, [switch]$BuildOnly, [string]$BuildDir = '.build-local/out')
$ErrorActionPreference = 'Stop'
if ($Verify) {
    & "$PSScriptRoot/../tests/verify.ps1" -BuildDir $BuildDir -Vulkan:$Vulkan
    return
}
Push-Location (Split-Path -Parent $PSScriptRoot)
$keys = 'DOTNET_GENERATE_ASPNET_CERTIFICATE','PATH','DOTNET_ROOT','DOTNET_ROOT_X64','DOTNET_CLI_HOME','NUGET_PACKAGES','DOTNET_CLI_TELEMETRY_OPTOUT'
$old = @{}
foreach ($key in $keys) { $old[$key] = [Environment]::GetEnvironmentVariable($key) }
try {
    $env:DOTNET_GENERATE_ASPNET_CERTIFICATE = 'false'
    $local = (Resolve-Path .build-local).Path
    $env:DOTNET_ROOT = "$local\dotnet"
    $env:DOTNET_ROOT_X64 = $env:DOTNET_ROOT
    $env:DOTNET_CLI_HOME = "$local\dotnet-home"
    $env:NUGET_PACKAGES = "$local\packages"
    $env:DOTNET_CLI_TELEMETRY_OPTOUT = '1'
    $project = (Resolve-Path godot_project).Path
    $env:PATH = "$env:DOTNET_ROOT;$env:PATH"
    if (!(Test-Path "$env:DOTNET_ROOT\dotnet.exe")) {
        throw 'Install the local Godot 4.3 .NET and .NET 8 SDK as described in README.md.'
    }
    Push-Location $project
    try {
        & "$env:DOTNET_ROOT\dotnet.exe" build SimLab.csproj --nologo -p:NuGetAudit=false -p:UseSharedCompilation=false
        if ($LASTEXITCODE) { throw 'Managed build failed' }
    } finally { Pop-Location }
    if ($BuildOnly) { return }
    & ./Run-Managed.cmd
    if ($LASTEXITCODE) { throw 'Godot .NET failed' }
} finally {
    foreach ($key in $keys) { [Environment]::SetEnvironmentVariable($key,$old[$key]) }
    Pop-Location
}
