[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$Destination,
    [string]$Patch = 'patch',
    [string]$Index = 'metadata/game-index-27614065.json',
    [ValidatePattern('^[0-9]+\.[0-9]+\.[0-9]+$')][string]$ReleaseVersion
)
$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot '../Build-SourceBundle.ps1') -Patch $Patch -Index $Index -Destination $Destination
$root = [IO.Path]::GetFullPath($Destination).TrimEnd('\')
$toolRoot = Join-Path $root 'tools'
foreach ($name in @('SteamInstaller.cs', 'SteamSetupProgram.cs', 'SteamLauncher.cs', 'SteamAutoUpdate.cs', 'SteamBridge.cs', 'SteamBridgeWorker.cs', 'SteamLaunchOptions.cs', 'setup.manifest')) {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $toolRoot
}
$source = Join-Path $toolRoot 'SteamInstaller.cs'
$code = [IO.File]::ReadAllText($source)
$declared = [regex]::Match($code, 'ReleaseVersion = "([0-9]+\.[0-9]+\.[0-9]+)"').Groups[1].Value
if (!$declared) { throw 'Missing release version.' }
if (!$ReleaseVersion) { $ReleaseVersion = $declared }
$utf8 = New-Object Text.UTF8Encoding $false
if ($ReleaseVersion -ne $declared) {
    $code = $code.Replace(('ReleaseVersion = "' + $declared + '"'), ('ReleaseVersion = "' + $ReleaseVersion + '"'))
    [IO.File]::WriteAllText($source, $code, $utf8)
}
$compiler = Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
& $compiler /nologo /codepage:65001 /target:winexe /main:SteamSetupProgram /optimize+ ('/out:' + (Join-Path $toolRoot 'SteamCoopSetup.exe')) ('/win32manifest:' + (Join-Path $toolRoot 'setup.manifest')) /reference:System.Core.dll /reference:System.Web.Extensions.dll /reference:System.Windows.Forms.dll /reference:System.Drawing.dll /reference:System.IO.Compression.FileSystem.dll /reference:System.IO.Compression.dll (Join-Path $toolRoot 'LocalBuilder.cs') (Join-Path $toolRoot 'SteamInstaller.cs') (Join-Path $toolRoot 'SteamSetupProgram.cs') (Join-Path $toolRoot 'SteamLauncher.cs') (Join-Path $toolRoot 'SteamAutoUpdate.cs') (Join-Path $toolRoot 'SteamBridge.cs') (Join-Path $toolRoot 'SteamBridgeWorker.cs') (Join-Path $toolRoot 'SteamLaunchOptions.cs')
if ($LASTEXITCODE -ne 0) { throw 'Steam installer compile failed.' }
& $compiler /nologo /codepage:65001 /target:winexe /main:SteamLauncher /optimize+ ('/out:' + (Join-Path $toolRoot 'SteamLauncher.exe')) /reference:System.Core.dll /reference:System.Web.Extensions.dll /reference:System.Windows.Forms.dll /reference:System.Drawing.dll /reference:System.IO.Compression.FileSystem.dll /reference:System.IO.Compression.dll (Join-Path $toolRoot 'LocalBuilder.cs') (Join-Path $toolRoot 'SteamInstaller.cs') (Join-Path $toolRoot 'SteamLauncher.cs') (Join-Path $toolRoot 'SteamAutoUpdate.cs') (Join-Path $toolRoot 'SteamBridge.cs') (Join-Path $toolRoot 'SteamBridgeWorker.cs') (Join-Path $toolRoot 'SteamLaunchOptions.cs')
if ($LASTEXITCODE -ne 0) { throw 'Launcher compile failed.' }
& $compiler /nologo /codepage:65001 /target:winexe /main:SteamBridge /optimize+ ('/out:' + (Join-Path $toolRoot 'SteamBridge.exe')) /reference:System.Core.dll /reference:System.Web.Extensions.dll /reference:System.Windows.Forms.dll (Join-Path $toolRoot 'SteamBridge.cs')
if ($LASTEXITCODE -ne 0) { throw 'Bridge compile failed.' }
foreach ($entry in @(@('一键安装.cmd', '--install'), @('一键卸载恢复单人.cmd', '--uninstall'))) {
    $program = if ($entry[1] -eq '--install') { 'SteamLauncher.exe' } else { 'SteamCoopSetup.exe' }
    $content = '@echo off' + "`r`n" + 'start "" "%~dp0tools\' + $program + '" ' + $entry[1] + "`r`n"
    [IO.File]::WriteAllText((Join-Path $root $entry[0]), $content, [Text.Encoding]::ASCII)
}
[IO.File]::WriteAllText((Join-Path $root '启动游戏（Steam）.cmd'), ('@echo off' + "`r`n" + 'start "" "%~dp0tools\SteamLauncher.exe" --play' + "`r`n"), [Text.Encoding]::ASCII)
$guide = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '使用说明.txt'))
[IO.File]::WriteAllText((Join-Path $root '使用说明.txt'), $guide.Replace($declared, $ReleaseVersion), $utf8)
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../..'))
Copy-Item -LiteralPath (Join-Path $repo 'docs/game/多人模式与单人模式完整差异.md') -Destination $root
$manifest = Get-Content -LiteralPath (Join-Path $root 'package.json') -Raw | ConvertFrom-Json
$hashes = [ordered]@{}
foreach ($file in Get-ChildItem -LiteralPath $root -Recurse -File | Sort-Object FullName) {
    $rel = $file.FullName.Substring($root.Length + 1).Replace('\','/')
    if ($rel -ne 'package.json') { $hashes[$rel] = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant() }
}
$manifest.files = $hashes
$manifest | Add-Member -NotePropertyName release_tag -NotePropertyValue ('coop-v' + $ReleaseVersion)
[IO.File]::WriteAllText((Join-Path $root 'package.json'), ($manifest | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding $false))
Write-Output ('Steam installer bundle ready: ' + $root)
