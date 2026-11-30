[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$Bundle,
    [Parameter(Mandatory=$true)][string]$Game,
    [Parameter(Mandatory=$true)][string]$Workspace,
    [Parameter(Mandatory=$true)][string]$Zip,
    [Parameter(Mandatory=$true)][string]$InstalledState,
    [switch]$ResumeExisting
)
$ErrorActionPreference='Stop'
if($PSVersionTable.PSEdition -ne 'Desktop'){throw 'Use Windows PowerShell 5.1 (powershell.exe)'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$work=[IO.Path]::GetFullPath($Workspace)
if(!$work.StartsWith((Join-Path $repo '.local')+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Isolated repository .local workspace required'}
if((Test-Path -LiteralPath $work) -and !$ResumeExisting){throw 'Existing fixture requires explicit -ResumeExisting'}
$worker=(Resolve-Path -LiteralPath (Join-Path $Bundle 'tools/SteamLauncher.exe')).Path
$gamePath=(Resolve-Path -LiteralPath $Game).Path
$zipPath=(Resolve-Path -LiteralPath $Zip).Path
$statePath=(Resolve-Path -LiteralPath $InstalledState).Path
New-Item -ItemType Directory -Path $work -Force | Out-Null
$assembly=Join-Path $work ('BridgeUpdateTests-'+[guid]::NewGuid().ToString('N')+'.dll')
$compiler=Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
& $compiler /nologo /target:library ("/out:"+$assembly) ("/reference:"+$worker) /reference:System.Web.Extensions.dll /reference:System.IO.Compression.dll /reference:System.IO.Compression.FileSystem.dll (Join-Path $PSScriptRoot 'SteamBridgeUpdateTests.cs')
if($LASTEXITCODE -ne 0){throw 'Test assembly compilation failed'}
$null=[Reflection.Assembly]::LoadFrom($worker)
$null=[Reflection.Assembly]::LoadFrom($assembly)
Push-Location $repo
try {
    $result=[SteamBridgeUpdateTests]::Run($work,$gamePath,$zipPath,$statePath)
    [IO.File]::WriteAllText((Join-Path $work 'result.json'),$result)
    Write-Host 'Bridge update tests passed; result.json written.'
} finally {Pop-Location}
