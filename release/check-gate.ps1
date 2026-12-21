$ErrorActionPreference = 'Stop'
$local = Join-Path (Get-Location).Path '.build-local'
$manifest = Join-Path $local 'SHA256SUMS'
$original = [IO.File]::ReadAllBytes($manifest)
try {
    Add-Content -LiteralPath $manifest 'unexpected'
    try {
        & "$PSScriptRoot/candidate.ps1" -VerifyOnly
        throw 'Accepted an altered manifest'
    } catch {
        if ($_.Exception.Message -ne 'Incomplete manifest') { throw }
    }
} finally { [IO.File]::WriteAllBytes($manifest,$original) }
$inventory = Join-Path $local 'SimLab.cdx.json'
$bytes = [IO.File]::ReadAllBytes($inventory)
try {
    Add-Content -LiteralPath $inventory 'modified'
    try {
        & "$PSScriptRoot/candidate.ps1" -VerifyOnly
        throw 'Accepted modified inventory'
    } catch {
        if ($_.Exception.Message -ne 'Digest mismatch SimLab.cdx.json') { throw }
    }
} finally { [IO.File]::WriteAllBytes($inventory,$bytes) }
try {
    & "$PSScriptRoot/candidate.ps1" -VerifyOnly -RequireSigned
    throw 'Accepted an untrusted installer'
} catch {
    if ($_.Exception.Message -ne 'Trusted installer signature required') { throw }
}
Write-Output 'GATE_PASS'
