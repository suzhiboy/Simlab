param([switch]$VerifyOnly, [switch]$RequireSigned, [string]$Signer = '')
$ErrorActionPreference = 'Stop'
$root = (Get-Location).Path
$local = Join-Path $root '.build-local'
$files = 'SimLab-win-x64.zip','Install-SimLab.ps1','SimLab.cdx.json'
$manifest = Join-Path $local 'SHA256SUMS'
$report = Join-Path $local $(if ($VerifyOnly) { 'verification.json' } else { 'candidate.json' })
$installer = Join-Path $local $files[1]
$state = [ordered]@{ revision = (git -C $root rev-parse HEAD); built = $false
    verified = $false; signature = 'Unchecked'; signer = ''; published = $false }
try {
    if (!$VerifyOnly) {
        if ((git diff --name-only HEAD -- godot_project tools firmware tests examples) -or $LASTEXITCODE) { throw 'Commit verified inputs first' }
        $fingerprint = python "$root/tools/repo_check.py" worktree
        if ($LASTEXITCODE -or !$fingerprint -or $fingerprint -ne (Get-Content "$local/csharp-inputs.sha256")) {
            throw 'Verify the current checkout before packaging'
        }
        python -X utf8 "$root/tools/portable.py"
        if ($LASTEXITCODE) { throw 'Packaging failed' }
        python -X utf8 "$PSScriptRoot/inventory.py"
        if ($LASTEXITCODE) { throw 'Inventory failed' }
        $state.built = $true
        $files | ForEach-Object {
            (Get-FileHash -LiteralPath (Join-Path $local $_)).Hash + '  ' + $_
        } | Set-Content $manifest -Encoding ascii
    }
    $lines = @(Get-Content -LiteralPath $manifest)
    if ($lines.Count -ne $files.Count) { throw 'Incomplete manifest' }
    foreach ($name in $files) {
        $hash = (Get-FileHash -LiteralPath (Join-Path $local $name)).Hash
        if ("$hash  $name" -cnotin $lines) { throw "Digest mismatch $name" }
    }
    $archive = (Get-FileHash -LiteralPath (Join-Path $local $files[0])).Hash
    $expected = (Get-Content -Raw -LiteralPath "$root/tools/install.ps1").Replace('@SHA256@',$archive.ToLowerInvariant())
    $actual = (Get-Content -Raw -LiteralPath $installer) -split '# SIG # Begin signature block',2
    if ($actual[0].Replace("`r","").TrimEnd() -cne $expected.Replace("`r","").TrimEnd()) {
        throw 'Installer does not match payload'
    }
    python -X utf8 "$PSScriptRoot/inventory.py" --check
    if ($LASTEXITCODE) { throw 'Inventory verification failed' }
    $signature = Get-AuthenticodeSignature -LiteralPath $installer
    $state.signature = [string]$signature.Status
    if ($signature.SignerCertificate) { $state.signer = $signature.SignerCertificate.Thumbprint }
    if ($state.signature -notin 'Valid','NotSigned') { throw 'Invalid signature' }
    if ($RequireSigned -and ($state.signature -ne 'Valid' -or !$Signer -or $Signer -ne $state.signer)) {
        throw 'Trusted installer signature required'
    }
    $state.verified = $true
    Write-Output 'CANDIDATE_PASS'
} finally {
    $state | ConvertTo-Json | Set-Content $report -Encoding utf8
}
