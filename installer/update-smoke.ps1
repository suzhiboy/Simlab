param([string]$Root = (Split-Path -Parent $PSScriptRoot))
$ErrorActionPreference = 'Stop'
$local = Join-Path $Root '.build-local'
$target = Join-Path $local ('update-smoke-' + [guid]::NewGuid().ToString('N'))
$server = Join-Path $target 'server.py'
$payload = Join-Path $target 'release.json'
$python = (Get-Command python).Source
$listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
$listener.Start()
$port = ([Net.IPEndPoint]$listener.LocalEndpoint).Port
$listener.Stop()
New-Item -ItemType Directory -Path $target | Out-Null
Set-Content -LiteralPath $payload -Value '{"tag_name":"v0.35.0","draft":false,"prerelease":false}' -Encoding utf8
@'
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
import sys
class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        data = Path(sys.argv[2]).read_bytes()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)
    def log_message(self, *_):
        pass
HTTPServer(("127.0.0.1", int(sys.argv[1])), Handler).serve_forever()
'@ | Set-Content -LiteralPath $server -Encoding ascii
$http = Start-Process -FilePath $python -WindowStyle Hidden -PassThru -ArgumentList @('-u',('"' + $server + '"'),$port,('"' + $payload + '"'))
$previous = $env:SIMLAB_UPDATE_URL
try {
    & "$PSScriptRoot\launcher.ps1" $target -UpdateTest
    $env:SIMLAB_UPDATE_URL = "http://127.0.0.1:$port/release.json"
    $launcher = Join-Path $target 'SimLab.exe'
    function Test-ReleaseResponse($Body, $Expected) {
        Set-Content -LiteralPath $payload -Value $Body -Encoding ascii
        $process = Start-Process -FilePath $launcher -ArgumentList '--check-update' -WindowStyle Hidden -PassThru -Wait
        if ($process.ExitCode -ne $Expected) { throw "Expected $Expected, got $($process.ExitCode) for $Body" }
    }
    Test-ReleaseResponse '{"tag_name":"v0.35.0","draft":false,"prerelease":false}' 10
    Test-ReleaseResponse '{"tag_name":"v0.34.0","draft":false,"prerelease":false}' 0
    Test-ReleaseResponse '{"tag_name":"v0.35.0","draft":false,"prerelease":true}' 0
    Test-ReleaseResponse '{"tag_name":"v0.35.0","draft":true,"prerelease":false}' 0
    Test-ReleaseResponse '{}' 2
    $type = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes($launcher)).GetType('Launcher')
    $verify = $type.GetMethod('Verify',[Reflection.BindingFlags]'Static,NonPublic')
    $line = (Get-FileHash $payload).Hash + '  SimLab-Setup-x64.exe'
    $verify.Invoke($null,[string[]]@($line,$payload))
    Set-Content -LiteralPath $payload -Value 'corrupt'
    try {
        $verify.Invoke($null,[string[]]@($line,$payload))
        throw 'Corrupt payload accepted'
    } catch [System.Management.Automation.MethodInvocationException] {
        if ($_.Exception.GetBaseException() -isnot [IO.InvalidDataException]) { throw }
    }
    'UPDATE_SMOKE_PASS available current prerelease draft invalid checksum'
} finally {
    if (!$http.HasExited) { $http.Kill(); $http.WaitForExit() }
    $env:SIMLAB_UPDATE_URL = $previous
    if ((Resolve-Path -LiteralPath $target).Path -eq $target -and (Split-Path $target) -eq $local -and
        !((Get-Item -LiteralPath $target).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        Remove-Item -LiteralPath $target -Recurse -Force
    }
}
