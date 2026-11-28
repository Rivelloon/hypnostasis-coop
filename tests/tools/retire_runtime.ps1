#Requires -Version 7.0
<# Retire only a completed test runtime's binary files. Evidence stays intact.
Dry run by default. Pin a required runtime with a .keep-runtime file.
#>
param(
    [Parameter(Mandatory=$true)][string]$Runtime,
    [Parameter(Mandatory=$true)][string]$Evidence,
    [switch]$Apply
)
$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$local = Join-Path $repo '.local'
$runtimePath = (Resolve-Path -LiteralPath $Runtime).Path
$evidencePath = (Resolve-Path -LiteralPath $Evidence).Path
foreach ($path in @($runtimePath, $evidencePath)) {
    if (-not $path.StartsWith($local + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) { throw 'Only repository .local directories are supported.' }
    $item = Get-Item -LiteralPath $path -Force
    if (-not $item.PSIsContainer) { throw 'Expected directory.' }
    while ($null -ne $item) {
        if (($item.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw 'Reparse points are not supported.' }
        $item = $item.Parent
    }
}
if ($runtimePath -eq $evidencePath -or $evidencePath.StartsWith($runtimePath + '\', [StringComparison]::OrdinalIgnoreCase) -or $runtimePath.StartsWith($evidencePath + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'Runtime and evidence must be separate.' }
if (Test-Path -LiteralPath (Join-Path $runtimePath '.keep-runtime')) { throw 'Pinned runtime; keep it until its retention purpose is reviewed.' }
$build = Get-Content -LiteralPath (Join-Path $runtimePath 'build.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$result = Get-Content -LiteralPath (Join-Path $evidencePath 'result.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$verified = Get-Content -LiteralPath (Join-Path $evidencePath 'packed_verification.json') -Raw -Encoding UTF8 | ConvertFrom-Json
if (-not $build.engine_sha256 -or $null -eq $result.pass) { throw 'Missing build or completed result metadata.' }
$pack = Join-Path $runtimePath 'hypnostasis_coop.pck'
if ((Get-FileHash -LiteralPath $pack -Algorithm SHA256).Hash.ToLowerInvariant() -ne $verified.pck_sha256) { throw 'Evidence does not describe this runtime.' }
if ((Get-FileHash -LiteralPath (Join-Path $runtimePath 'HypnostasisCoop.exe') -Algorithm SHA256).Hash.ToLowerInvariant() -ne $build.engine_sha256) { throw 'Engine identity differs.' }
$running = Get-CimInstance Win32_Process | Where-Object {
    ($_.ExecutablePath -and $_.ExecutablePath.StartsWith($runtimePath + '\', [StringComparison]::OrdinalIgnoreCase)) -or
    ($_.CommandLine -and $_.CommandLine.Replace('/', '\').IndexOf($pack, [StringComparison]::OrdinalIgnoreCase) -ge 0)
}
if ($running) { throw 'Runtime is still used by a running process, including a stable executable with --main-pack.' }
$files = @(Get-ChildItem -LiteralPath $runtimePath -File | Where-Object { $_.Name -in @('hypnostasis_coop.pck','HypnostasisCoop.exe') -or $_.Extension -eq '.dll' })
foreach ($file in $files) {
    if (($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0 -or $file.DirectoryName -ne $runtimePath) { throw 'Unsafe binary path.' }
}
$record = @{ runtime = $runtimePath; evidence = $evidencePath; pck_sha256 = $verified.pck_sha256; files = @($files | ForEach-Object { @{ name=$_.Name; bytes=$_.Length } }); applied = [bool]$Apply }
if ($Apply) {
    $recordPath = Join-Path $runtimePath 'retirement.json'
    $record.applied = $false
    $record | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $recordPath -Encoding UTF8
    foreach ($file in $files) { Remove-Item -LiteralPath $file.FullName -Force }
    $record.applied = $true
    $record | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath $recordPath -Encoding UTF8
}
$record | ConvertTo-Json -Depth 6
