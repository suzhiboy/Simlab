param(
    [string]$Destination = "$env:LOCALAPPDATA\SimLab-Trial",
    [switch]$Uninstall
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$archive = Join-Path $PSScriptRoot 'SimLab-win-x64.zip'
if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne '@SHA256@') {
    throw 'Archive checksum mismatch. Use the matching offline kit.'
}
$target = [IO.Path]::GetFullPath($Destination).TrimEnd('\','/')
if (!$target -or $target.EndsWith(':')) { throw 'Invalid destination.' }
$marker = Join-Path $target '.simlab-install'
if (!$Uninstall) {
    if (Test-Path -LiteralPath $target) { throw 'Choose a new directory.' }
    [IO.Compression.ZipFile]::ExtractToDirectory($archive,$target)
    [IO.File]::WriteAllText($marker,'@SHA256@')
    Write-Output "Launch $target\Run-Managed.cmd"
    return
}
if ((Get-Item -LiteralPath $target -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { throw 'Linked installation.' }
if ([IO.File]::ReadAllText($marker) -ne '@SHA256@') { throw 'Wrong installation or kit.' }
$zip = [IO.Compression.ZipFile]::OpenRead($archive)
try {
    $directories = @{}
    foreach ($entry in $zip.Entries) {
        $file = Join-Path $target $entry.FullName
        $parent = [IO.Path]::GetDirectoryName($file)
        while ($parent -and $parent -ne $target) {
            if (!$parent.StartsWith($target+'\',[StringComparison]::OrdinalIgnoreCase)) { throw 'Invalid archive path.' }
            if ([IO.Directory]::Exists($parent) -and ((Get-Item -Force -LiteralPath $parent).Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                throw 'Linked folder. Inspect before uninstall.'
            }
            $directories[$parent] = $true
            $parent = [IO.Path]::GetDirectoryName($parent)
        }
        if (!(Test-Path -LiteralPath $file -PathType Leaf)) { continue }
        $stream = $entry.Open()
        try { $expected = (Get-FileHash -InputStream $stream -Algorithm SHA256).Hash }
        finally { $stream.Dispose() }
        if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -eq $expected) {
            Remove-Item -LiteralPath $file
        }
    }
} finally { $zip.Dispose() }
Remove-Item -LiteralPath $marker
foreach ($dir in (@($directories.Keys) | Sort-Object Length -Descending)) {
    if ([IO.Directory]::Exists($dir) -and ![IO.Directory]::GetFileSystemEntries($dir).Length) {
        [IO.Directory]::Delete($dir)
    }
}
if (![IO.Directory]::GetFileSystemEntries($target).Length) { [IO.Directory]::Delete($target) }
Write-Output 'Removed unchanged program files. User files and settings retained.'
