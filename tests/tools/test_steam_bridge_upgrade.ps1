[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$PreviousBundle,
    [Parameter(Mandatory=$true)][string]$ExistingIsolatedHome,
    [Parameter(Mandatory=$true)][string]$Game,
    [Parameter(Mandatory=$true)][string]$Zip,
    [Parameter(Mandatory=$true)][string]$InstalledState,
    [Parameter(Mandatory=$true)][string]$Evidence,
    [switch]$UserCacheFixture
)
$ErrorActionPreference='Stop'
if($PSVersionTable.PSEdition -ne 'Desktop'){throw 'Use Windows PowerShell 5.1'}
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$root=(Resolve-Path -LiteralPath $ExistingIsolatedHome).Path
$out=[IO.Path]::GetFullPath($Evidence)
foreach($p in @($root,$out)){if(!$p.StartsWith((Join-Path $repo '.local')+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Repository .local fixtures required'}}
if(Test-Path -LiteralPath $out){throw 'New evidence directory required'}
if ($UserCacheFixture) {
    # Exercise the same filesystem as the normal per-user launcher without opening its live home.
    $fresh=Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) ('HypnostasisCoopUpgradeTest-'+[Guid]::NewGuid().ToString('N'))
    if (Test-Path -LiteralPath $fresh) { throw 'Expected new cache fixture' }
    Copy-Item -LiteralPath $root -Destination $fresh -Recurse -ErrorAction Stop
    $root=$fresh
}

New-Item -ItemType Directory -Path $out | Out-Null
if ($UserCacheFixture) { [IO.File]::WriteAllText((Join-Path $out 'isolated-cache-path.txt'),$root) }
$worker=(Resolve-Path -LiteralPath (Join-Path $PreviousBundle 'tools/SteamLauncher.exe')).Path
$tag=(Get-Content -LiteralPath (Join-Path $PreviousBundle 'package.json') -Raw | ConvertFrom-Json).release_tag
Copy-Item -LiteralPath (Join-Path $root 'active.json') -Destination (Join-Path $out 'previous-active.json')
Copy-Item -LiteralPath (Join-Path $root 'worker.json') -Destination (Join-Path $out 'previous-worker.json')
$assembly=Join-Path $out 'BridgeUpgradeTests.dll'
$compiler=Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
& $compiler /nologo /target:library ("/out:"+$assembly) ("/reference:"+$worker) /reference:System.Web.Extensions.dll (Join-Path $PSScriptRoot 'SteamBridgeUpgradeTests.cs')
if($LASTEXITCODE -ne 0){throw 'Test assembly compilation failed'}
# Load the exact hashed bytes; Windows PowerShell can classify a Steam library
# on a mapped drive as remote when using Assembly.LoadFrom.
$workerBytes=[IO.File]::ReadAllBytes($worker)
$sha=[Security.Cryptography.SHA256]::Create()
try { $loadedHash=[BitConverter]::ToString($sha.ComputeHash($workerBytes)).Replace('-','').ToLowerInvariant() } finally { $sha.Dispose() }
$expected=(Get-Content (Join-Path $root 'active.json') -Raw | ConvertFrom-Json).worker_sha256
if ($loadedHash -ne $expected) { throw 'Previous worker differs from its installed identity' }
$null=[Reflection.Assembly]::Load($workerBytes)
$null=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes($assembly))
$gamePath=(Resolve-Path -LiteralPath $Game).Path
$zipPath=(Resolve-Path -LiteralPath $Zip).Path
$statePath=(Resolve-Path -LiteralPath $InstalledState).Path
Push-Location $repo
try{
    $result=[SteamBridgeUpgradeTests]::Run($root,$gamePath,$zipPath,$statePath,$tag,$loadedHash)
    [IO.File]::WriteAllText((Join-Path $out 'result.json'),$result)
    Write-Host 'Published previous worker upgrade passed.'
}finally{Pop-Location}
