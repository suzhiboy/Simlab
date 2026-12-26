# Run from the project root. Use the dedicated test identity, never the user's file type.
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\SimLab.STM32F103.Trial33C_is1'
$ext = 'HKCU:\Software\Classes\.simlab33ctest'
$prog = 'HKCU:\Software\Classes\SimLab.Trial33C'
$links = @('DesktopDirectory','Programs') | ForEach-Object {
    Join-Path ([Environment]::GetFolderPath($_)) 'SimLab Trial33C.lnk'
}
$owned = @($key,$ext,$prog) + $links
foreach ($item in $owned) {
    if (Test-Path $item) { throw "Existing test registration: $item" }
}
$dir = Join-Path (Resolve-Path .build-local).Path ("安装 验收 " + [guid]::NewGuid().ToString("N").Substring(0,8))
$setup = "$pwd\.build-local\SimLab-Check.exe"
function Invoke-SilentPackage([string]$File, [string]$Options) {
    $process = Start-Process -FilePath $File -WindowStyle Hidden -Wait -PassThru -ArgumentList (
        "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART " + $Options)
    if ($process.ExitCode) { throw "Exit $($process.ExitCode) for $File" }
}
$sample = "$dir\保留.simlab"
$hash = (Get-FileHash godot_project/examples/PC13.simlab).Hash
$previousSetting = $env:SIMLAB_UPDATE_DISABLED
$firstInstall = $true
try {
    $env:SIMLAB_UPDATE_DISABLED = '1'
    foreach ($version in '0.33.2','0.34.0') {
        & "$PSScriptRoot\build.ps1" -Trial -Version $version
        Invoke-SilentPackage $setup "/DIR=""$dir"" /TASKS=desktop,associate"
        if ($firstInstall) {
            Copy-Item godot_project/examples/PC13.simlab $sample
            $firstInstall = $false
        }
        $record = Get-ItemProperty $key
        if ($record.DisplayVersion -ne $version -or $record.InstallLocation -ne "$dir\" -or
            (Get-FileHash $sample).Hash -ne $hash) { throw "Upgrade failed" }
        foreach ($link in $links) {
            if ((New-Object -ComObject WScript.Shell).CreateShortcut($link).TargetPath -ne "$dir\SimLab.exe") {
                throw "Broken shortcut"
            }
        }
        if ((Get-Item $ext).GetValue('') -ne 'SimLab.Trial33C' -or
            (Get-Item "$prog\shell\open\command").GetValue('') -ne """$dir\SimLab.exe"" ""%1""") {
            throw "Incorrect association"
        }
    }
    foreach ($check in 'check-launch','check-tools','check-runtime') {
        pwsh -NoProfile -File "$PSScriptRoot\$check.ps1" $dir
        if ($LASTEXITCODE) { throw $check }
    }
} finally {
    $env:SIMLAB_UPDATE_DISABLED = $previousSetting
    if ((Test-Path $key) -and (Get-ItemProperty $key).InstallLocation -eq "$dir\") {
        Invoke-SilentPackage "$dir\unins000.exe" ''
    }
}
foreach ($item in $owned + @("$dir\SimLab.exe")) {
    if (Test-Path $item) { throw "Uninstall left $item" }
}
if ((Get-FileHash $sample).Hash -ne $hash) { throw "User file changed" }
"INSTALL_UPGRADE_UNINSTALL_PASS"
