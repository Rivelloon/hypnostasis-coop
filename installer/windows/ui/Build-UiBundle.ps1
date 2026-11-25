# Developer-only wrapper. Existing reviewed core packager stays unchanged.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$Patch,
    [Parameter(Mandatory=$true)][string]$CoreTools,
    [Parameter(Mandatory=$true)][string]$Index,
    [Parameter(Mandatory=$true)][string]$Destination
)
$ErrorActionPreference='Stop'
& (Join-Path $CoreTools 'Build-SourceBundle.ps1') -Patch $Patch -Index $Index -Destination $Destination
foreach($name in @('InstallerUi.cs','CoopSetupProgram.cs','Coop-Setup.ps1')) {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot ('source/tools/'+$name)) -Destination (Join-Path $Destination ('tools/'+$name))
}
$compiler=Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
$toolRoot=Join-Path ([IO.Path]::GetFullPath($Destination)) 'tools'
& $compiler /nologo /target:winexe /optimize+ (('/out:'+(Join-Path $toolRoot 'CoopSetup.exe'))) /reference:System.Core.dll /reference:System.Web.Extensions.dll /reference:System.Windows.Forms.dll /reference:System.Drawing.dll (Join-Path $toolRoot 'LocalBuilder.cs') (Join-Path $toolRoot 'InstallerUi.cs') (Join-Path $toolRoot 'CoopSetupProgram.cs')
if($LASTEXITCODE -ne 0) { throw 'Windows .NET compiler failed.' }
foreach($entry in @(@('安装合作版.cmd','Install'),@('启动合作版.cmd','Launch'),@('卸载合作版.cmd','Uninstall'))) {
    $line='@echo off' + "`r`n" + 'start "" "%~dp0tools\CoopSetup.exe" -Mode ' + $entry[1] + "`r`n"
    [IO.File]::WriteAllText((Join-Path $Destination $entry[0]),$line,[Text.Encoding]::ASCII)
}
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'source/使用说明.txt') -Destination $Destination
$root=[IO.Path]::GetFullPath($Destination).TrimEnd('\')
$manifest=Get-Content -LiteralPath (Join-Path $root 'package.json') -Raw | ConvertFrom-Json
$hashes=[ordered]@{}
foreach($file in Get-ChildItem -LiteralPath $root -Recurse -File | Sort-Object FullName) {
    $rel=$file.FullName.Substring($root.Length+1).Replace('\','/')
    if($rel -ne 'package.json') { $hashes[$rel]=(Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant() }
}
$manifest.files=$hashes
[IO.File]::WriteAllText((Join-Path $root 'package.json'),($manifest|ConvertTo-Json -Depth 6),(New-Object Text.UTF8Encoding $false))
Write-Output 'UI entries included in the source-bundle file manifest.'
