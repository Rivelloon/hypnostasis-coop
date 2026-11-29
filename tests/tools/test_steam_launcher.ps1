param([Parameter(Mandatory=$true)][string]$Bundle, [Parameter(Mandatory=$true)][string]$Zip)
$ErrorActionPreference = 'Stop'
$dir = (Resolve-Path -LiteralPath $Bundle).Path
$archive = Get-Item -LiteralPath $Zip
$null = [Reflection.Assembly]::Load([IO.File]::ReadAllBytes((Join-Path $dir 'tools/SteamLauncher.exe')))
$tag = 'coop-v1.0.2'
$asset = New-Object 'SteamLauncher+AssetInfo'
$asset.name = 'Hypnostasis-Coop-Steam-Windows.zip'
$asset.digest = 'sha256:' + (Get-FileHash -LiteralPath $archive.FullName).Hash.ToLowerInvariant()
$asset.size = $archive.Length
$asset.browser_download_url = "https://github.com/Rivelloon/hypnostasis-coop/releases/download/$tag/$($asset.name)"
$release = New-Object 'SteamLauncher+Release'
$release.tag_name = $tag
$release.assets = @($asset)
if ([SteamLauncher]::ParseTag($tag) -le [version]'1.0.1') { throw 'Version ordering' }
$valid = [SteamLauncher]::SelectAsset($release)
[SteamLauncher]::VerifyArchive($archive.FullName,$valid)
function Refuses([scriptblock]$Operation) {
    try { & $Operation } catch { return }
    throw 'Expected rejection'
}
$release.prerelease = $true
Refuses { [SteamLauncher]::SelectAsset($release) }
$release.prerelease = $false
$asset.digest = 'sha256:' + ('0' * 64)
Refuses { [SteamLauncher]::VerifyArchive($archive.FullName,$asset) }
$asset.size += 1
Refuses { [SteamLauncher]::VerifyArchive($archive.FullName,$asset) }
$asset.browser_download_url = 'https://example.org/file.zip'
Refuses { [SteamLauncher]::SelectAsset($release) }
Refuses { [SteamLauncher]::ParseTag('coop-v1.0.beta') }
Write-Host 'PASS stable release selection, version ordering, verified ZIP, prerelease, hash, length, URL and tag rejection.'

