# Run against a separate copy of a previously installed Steam game.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$GameCopy,
    [Parameter(Mandatory=$true)][string]$Bundle,
    [string]$Output
)
$ErrorActionPreference = 'Stop'
$local = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../.local'))
$game = (Resolve-Path -LiteralPath $GameCopy).Path
if (!$game.StartsWith($local + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'Expected a disposable fixture under .local' }
$dir = Split-Path -Parent $game
$pack = Join-Path $dir 'hypnostasis.pck'
$marker = Join-Path $dir '.hypnostasis-coop-steam.json'
$backup = Join-Path $dir 'hypnostasis.exe.coop-original'
$bundleRoot = (Resolve-Path -LiteralPath $Bundle).Path
Add-Type -Path (Join-Path $bundleRoot 'tools/LocalBuilder.cs'),(Join-Path $bundleRoot 'tools/SteamInstaller.cs') -ReferencedAssemblies System.Core,System.Web.Extensions
$checks=New-Object 'Collections.Generic.List[string]'
function Assert-Update($condition,$message) {
    if (!$condition) { throw $message }
    $checks.Add($message); Write-Host "PASS $message"
}
$old = Get-Content -LiteralPath $marker -Raw -Encoding UTF8 | ConvertFrom-Json
$oldPackHash = [CoopLocalBuilder]::HashFile($pack)
Assert-Update ($old.pck_sha256 -eq $oldPackHash) 'Old pack matches the fixture record'
$engineHash = [CoopLocalBuilder]::HashFile($game)
$backupHash = [CoopLocalBuilder]::HashFile($backup)
$log = [Action[string]]{param($message) Write-Host $message}
# A prepared update record may exist while the old PCK is still current.
$pending = $old.PSObject.Copy()
$pending | Add-Member -NotePropertyName previous_release_tag -NotePropertyValue $old.release_tag
$pending.release_tag = "coop-v9.0.0"
foreach ($key in @('pck_sha256','bundle_sha256','patch_sha256')) {
    $pending | Add-Member -NotePropertyName ('previous_' + $key) -NotePropertyValue $old.$key
    $pending.$key = 'a' * 64
}
[IO.File]::WriteAllText($marker,($pending | ConvertTo-Json))
[SteamCoopInstaller]::Install($game,$bundleRoot,$log)
$new = Get-Content -LiteralPath $marker -Raw -Encoding UTF8 | ConvertFrom-Json
Assert-Update ($new.release_tag -eq ('coop-v' + [SteamCoopInstaller]::ReleaseVersion)) 'Launcher recognizes committed release'
Assert-Update ($new.bundle_sha256 -eq [CoopLocalBuilder]::HashFile((Join-Path $bundleRoot 'package.json'))) 'Committed new bundle'
Assert-Update ($new.pck_sha256 -eq [CoopLocalBuilder]::HashFile($pack)) 'New PCK matches committed marker'
if ($new.patch_sha256 -ne $old.patch_sha256) {
    Assert-Update ($new.pck_sha256 -ne $oldPackHash) 'Updated product inputs changed the PCK'
} else {
    Assert-Update ($new.pck_sha256 -eq $oldPackHash) 'Installer-only update retained exact PCK bytes'
}
Assert-Update ($backupHash -eq [CoopLocalBuilder]::HashFile($backup) -and $engineHash -eq [CoopLocalBuilder]::HashFile($game)) 'Retained original backup and engine'
Assert-Update ([CoopLocalBuilder]::HashFile((Join-Path $dir $new.updater_file)) -eq $new.updater_sha256) 'Installed automatic updater matches marker hash'
$record = [IO.File]::ReadAllText($marker)
[SteamCoopInstaller]::Install($game,$bundleRoot,$log)
Assert-Update ($record -eq [IO.File]::ReadAllText($marker)) 'Repeat install is idempotent'
# Recover after publishing the new pack but before finalizing its marker.
foreach ($key in @('pck_sha256','bundle_sha256','patch_sha256')) {
    $new | Add-Member -NotePropertyName ('previous_' + $key) -NotePropertyValue $old.$key
}
[IO.File]::WriteAllText($marker,($new | ConvertTo-Json))
[SteamCoopInstaller]::Uninstall($game,$log)
Assert-Update ([CoopLocalBuilder]::HashFile($game) -eq $backupHash -and !(Test-Path $marker) -and !(Test-Path $pack)) 'Uninstall after update restores original'

if ($Output) { [IO.File]::WriteAllText([IO.Path]::GetFullPath($Output),(@{pass=$true;checks=@($checks);from_tag=$old.release_tag;to_tag=("coop-v"+[SteamCoopInstaller]::ReleaseVersion)}|ConvertTo-Json -Depth 5)) }
