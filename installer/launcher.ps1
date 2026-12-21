param([Parameter(Mandatory)][string]$Destination)
$ErrorActionPreference = "Stop"
$compiler = "$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
& $compiler /nologo /target:winexe /platform:x64 /codepage:65001 /optimize+ "/out:$Destination\SimLab.exe" "$PSScriptRoot\Launcher.cs"
if ($LASTEXITCODE) { throw "SimLab launcher build failed" }
