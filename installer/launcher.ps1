param([Parameter(Mandatory)][string]$Destination, [switch]$UpdateTest)
$ErrorActionPreference = "Stop"
$compiler = "$env:SystemRoot\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
$flags = if ($UpdateTest) { '/define:UPDATE_TEST' } else { '/define:RELEASE' }
& $compiler /nologo /target:winexe /platform:x64 /codepage:65001 /optimize+ /r:System.Web.Extensions.dll $flags "/out:$Destination\SimLab.exe" "$PSScriptRoot\Launcher.cs"
if ($LASTEXITCODE) { throw "SimLab launcher build failed" }
