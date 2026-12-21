param([switch]$Trial, [string]$Version = "0.33.1")
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
if ($Version -notmatch '^\d+\.\d+\.\d+$') { throw "Invalid version" }
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    $local = (Resolve-Path .build-local).Path
    if ((Get-FileHash "$local\zh.isl").Hash -ne 'E0B0B350E2245F3C5E65586DFE43D574F6E7F06F2261149ABA284954B3FC9A8D') {
        throw "Check ChineseSimplified.isl"
    }
    $stage = Join-Path $local ("package-" + [guid]::NewGuid().ToString("N").Substring(0,8))
    python -X utf8 installer/bundle.py $stage
    pwsh -NoProfile -File installer/check-tools.ps1 $stage
    $flags = @("/Q","/DPayload=$stage","/DVersion=$Version")
    if ($Trial) { $flags += "/DTrial" }
    & "$local\inno66\ISCC.exe" @flags installer/setup.iss
    if ($LASTEXITCODE) { throw "Installer build failed" }
    $name = if ($Trial) { "SimLab-Check" } else { "SimLab-Setup-x64" }
    Get-FileHash "$local\$name.exe"
    if ((Resolve-Path -LiteralPath $stage).Path -eq $stage -and (Split-Path $stage) -eq $local -and
        !((Get-Item $stage).Attributes -band [IO.FileAttributes]::ReparsePoint) -and
        !(Get-ChildItem $stage -Force -Recurse -Attributes ReparsePoint)) {
        Remove-Item -LiteralPath $stage -Recurse -Force
    }
} finally {
    Pop-Location
}
