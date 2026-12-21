param([Parameter(Mandatory)][string]$Install)
$ErrorActionPreference = 'Stop'
$base = (Resolve-Path $Install).Path
$env:APPDATA = Join-Path $env:TEMP ("sl-" + [guid]::NewGuid().ToString("N").Substring(0,8))
$env:LOCALAPPDATA = "$env:APPDATA\local"
New-Item -ItemType Directory -Path $env:LOCALAPPDATA | Out-Null
$env:PATH = "$env:SystemRoot\System32;$env:SystemRoot"
$name = "测试 工程"
$file = "$env:APPDATA\$name.simlab"
Copy-Item "$base\godot_project\examples\PC13.simlab" $file
$app = Start-Process "$base\SimLab.exe" -ArgumentList ('"' + $file + '"') -PassThru -WindowStyle Hidden
try {
    for ($i=0; $i -lt 60 -and !$app.HasExited; $i++) {
        Start-Sleep -Milliseconds 500
        $child = Get-CimInstance Win32_Process -Filter "ParentProcessId=$($app.Id) AND Name LIKE 'Godot%exe'" |
            Select-Object -First 1
        if (!$child) { continue }
        $window = Get-Process -Id $child.ProcessId -ErrorAction SilentlyContinue
        if ($window.MainWindowTitle -like "*$name*") {
            $window.MainWindowTitle
            [void]$window.CloseMainWindow()
            if (!$app.WaitForExit(10000) -or $app.ExitCode) { throw "Shutdown failed" }
            "LAUNCH_PROJECT_PASS"
            exit 0
        }
    }
    throw "Project startup failed: $($window.MainWindowTitle)"
} finally {
    if (!$app.HasExited) { $app.Kill($true) }
}
