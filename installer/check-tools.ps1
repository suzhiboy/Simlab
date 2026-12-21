param([Parameter(Mandatory)][string]$Install)
$ErrorActionPreference = "Stop"
$PSNativeCommandUseErrorActionPreference = $true
$base = (Resolve-Path $Install).Path
$local = "$base\.build-local"
$env:PATH = "$local\python;$local\llvm\bin;$env:SystemRoot\System32;$env:SystemRoot"
$env:SIMLAB_DATA_DIR = Join-Path $env:TEMP ("SimLab 编译 " + [guid]::NewGuid().ToString("N").Substring(0,8))
$env:SIMLAB_VERIFY_RUN = $null
& "$local\llvm\bin\clangd.exe" --version
$py = "$local\python\python.exe"
$script = "$base\tools\compile_lab.py"
$tools = & $py -I -X utf8 $script --inspect | ConvertFrom-Json
foreach ($name in "Python","ARM_GCC","ARM_OBJCOPY","pyelftools") {
    if (!$tools.$name.StartsWith("$local\", [StringComparison]::OrdinalIgnoreCase)) { throw "Non-private $name" }
}
foreach ($sample in "pc13\blink.simfw","hal_gpio\hal.simfw") {
    $result = & $py -I -X utf8 $script "$base\examples\$sample"
    $result
    if ($LASTEXITCODE) { throw "Build failed" }
    $elf = [IO.Path]::GetFullPath(($result | ConvertFrom-Json).elf)
    if (!$elf.StartsWith("$env:SIMLAB_DATA_DIR\user-builds\")) { throw "Unexpected output location" }
    foreach ($suffix in "elf","bin","debug.json") {
        if (!(Test-Path -LiteralPath ([IO.Path]::ChangeExtension($elf,$suffix)))) { throw "Missing $suffix" }
    }
}
"PRIVATE_TOOLS_PASS"
