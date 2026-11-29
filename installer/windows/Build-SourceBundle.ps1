# Developer packaging helper. Copies only reviewed text source + audited metadata.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$Patch,
    [Parameter(Mandatory=$true)][string]$Index,
    [Parameter(Mandatory=$true)][string]$Destination
)
$ErrorActionPreference = 'Stop'
$indexExpected = '948E887B61B22D558E4C15BBCAA26F64CA3B26B4A28F74513C09BEC57EFDA4A6'
if ((Get-FileHash -LiteralPath $Index -Algorithm SHA256).Hash -ne $indexExpected) { throw 'Audited index hash differs.' }
if (Test-Path -LiteralPath $Destination) { throw 'Bundle destination must not exist.' }
$patchRoot = [IO.Path]::GetFullPath($Patch).TrimEnd('\')
$destRoot = [IO.Path]::GetFullPath($Destination).TrimEnd('\')
if ($destRoot.StartsWith($patchRoot + '\', [StringComparison]::OrdinalIgnoreCase) -or $patchRoot.StartsWith($destRoot + '\', [StringComparison]::OrdinalIgnoreCase) -or $patchRoot -eq $destRoot) { throw 'Bundle destination overlaps patch.' }
$sources = @(Get-ChildItem -LiteralPath $patchRoot -File -Recurse -Force)
foreach ($p in Get-ChildItem -LiteralPath $patchRoot -Recurse -Force) { if (($p.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) { throw ('Reparse point: ' + $p.FullName) } }
foreach ($p in $sources) {
    if ($p.Extension -notin @('.gd', '.tscn') -and $p.Name -ne 'project.godot') { throw ('Unreviewed distributable file type: ' + $p.FullName) }
}
New-Item -ItemType Directory -Path (Join-Path $destRoot 'patch'),(Join-Path $destRoot 'tools') | Out-Null
foreach ($p in $sources) {
    $rel = $p.FullName.Substring($patchRoot.Length + 1)
    $to = Join-Path (Join-Path $destRoot 'patch') $rel
    New-Item -ItemType Directory -Path (Split-Path -Parent $to) -Force | Out-Null
    Copy-Item -LiteralPath $p.FullName -Destination $to
}
Copy-Item -LiteralPath $Index -Destination (Join-Path $destRoot 'index.json')
foreach ($name in @('Coop-Local.ps1', 'LocalBuilder.cs')) { Copy-Item -LiteralPath (Join-Path (Join-Path $PSScriptRoot 'tools') $name) -Destination (Join-Path $destRoot 'tools') }
$hashes = [ordered]@{}
foreach ($p in Get-ChildItem -LiteralPath $destRoot -Recurse -File | Sort-Object FullName) {
    $hashes[$p.FullName.Substring($destRoot.Length + 1).Replace('\','/')] = (Get-FileHash -LiteralPath $p.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
}
$manifest = [ordered]@{ kind='HypnostasisCoop.SourceBundle.v1'; game_build='27001800'; original_sha256='d1549a15940eec6fb8ea9680334ad0751dc0d190a1bd5635a413fb520a523c14'; files=$hashes }
[IO.File]::WriteAllText((Join-Path $destRoot 'package.json'), ($manifest | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false))
Write-Output ('Source-only bundle: ' + $destRoot)
