# Download only the source and headers needed for the optional HAL GPIO build.
$ErrorActionPreference = 'Stop'
$sdk = Join-Path (Split-Path -Parent $PSScriptRoot) '.build-local/hal-sdk'
New-Item -ItemType Directory -Path $sdk -Force | Out-Null
$modules = @(
    @{ Name='hal'; Repo='STMicroelectronics/stm32f1xx-hal-driver'; Commit='a56ee24aeeff053494f33c4e8fc9598cf569f0d0'; Paths=@('Inc','Src') },
    @{ Name='device'; Repo='STMicroelectronics/cmsis-device-f1'; Commit='c8e9a4a4f16b6d2cb2a2083cbe5161025280fb22'; Paths=@('Include') },
    @{ Name='cmsis'; Repo='ARM-software/CMSIS_5'; Commit='55b19837f5703e418ca37894d5745b1dc05e4c91'; Paths=@('CMSIS/Core/Include') }
)
foreach ($module in $modules) {
    $path = Join-Path $sdk $module.Name
    if (!(Test-Path -LiteralPath $path)) {
        git clone --no-checkout --filter=blob:none --depth 1 "https://github.com/$($module.Repo).git" $path
        if ($LASTEXITCODE) { throw "Cannot obtain $($module.Repo)" }
        git -C $path fetch --depth 1 origin $module.Commit
        if ($LASTEXITCODE) { throw "Cannot fetch $($module.Commit)" }
        git -C $path sparse-checkout set --cone $module.Paths
        if ($LASTEXITCODE) { throw "Cannot configure sparse checkout in $path" }
        git -C $path checkout --detach $module.Commit
        if ($LASTEXITCODE) { throw "Cannot select $($module.Commit)" }
    }
    $head = git -C $path rev-parse HEAD
    if ($LASTEXITCODE -or $head -ne $module.Commit) { throw "Unexpected SDK version in $path" }
    foreach ($folder in $module.Paths) {
        if (!(Test-Path -LiteralPath (Join-Path $path $folder))) { throw "Missing $folder in $path" }
    }
    Write-Output "$($module.Name) $head"
}
