[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$PreviousBundle,
    [Parameter(Mandatory=$true)][string]$ExistingIsolatedHome,
    [Parameter(Mandatory=$true)][string]$Game,
    [Parameter(Mandatory=$true)][string]$Zip,
    [Parameter(Mandatory=$true)][string]$InstalledState,
    [Parameter(Mandatory=$true)][string]$Evidence
)
$ErrorActionPreference='Stop'
if($PSVersionTable.PSEdition -ne 'Desktop'){throw 'Use Windows PowerShell 5.1'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$root=(Resolve-Path -LiteralPath $ExistingIsolatedHome).Path
$out=[IO.Path]::GetFullPath($Evidence)
foreach($p in @($root,$out)){if(!$p.StartsWith((Join-Path $repo '.local')+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Repository .local fixtures required'}}
if(Test-Path -LiteralPath $out){throw 'New evidence directory required'}
New-Item -ItemType Directory -Path $out | Out-Null
$worker=(Resolve-Path -LiteralPath (Join-Path $PreviousBundle 'tools/SteamLauncher.exe')).Path
$tag=(Get-Content -LiteralPath (Join-Path $PreviousBundle 'package.json') -Raw | ConvertFrom-Json).release_tag
Copy-Item -LiteralPath (Join-Path $root 'active.json') -Destination (Join-Path $out 'previous-active.json')
Copy-Item -LiteralPath (Join-Path $root 'worker.json') -Destination (Join-Path $out 'previous-worker.json')
$assembly=Join-Path $out 'BridgeUpgradeTests.dll'
$compiler=Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
& $compiler /nologo /target:library ("/out:"+$assembly) ("/reference:"+$worker) /reference:System.Web.Extensions.dll (Join-Path $PSScriptRoot 'SteamBridgeUpgradeTests.cs')
if($LASTEXITCODE -ne 0){throw 'Test assembly compilation failed'}
$null=[Reflection.Assembly]::LoadFrom($worker)
$null=[Reflection.Assembly]::LoadFrom($assembly)
$gamePath=(Resolve-Path -LiteralPath $Game).Path
$zipPath=(Resolve-Path -LiteralPath $Zip).Path
$statePath=(Resolve-Path -LiteralPath $InstalledState).Path
Push-Location $repo
try{
    $result=[SteamBridgeUpgradeTests]::Run($root,$gamePath,$zipPath,$statePath,$tag)
    [IO.File]::WriteAllText((Join-Path $out 'result.json'),$result)
    Write-Host 'Published previous worker upgrade passed.'
}finally{Pop-Location}
