[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$Bundle,[Parameter(Mandatory=$true)][string]$Game,[Parameter(Mandatory=$true)][string]$Workspace)
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$work=(Resolve-Path -LiteralPath $Workspace).Path
if(!$work.StartsWith((Join-Path $repo '.local')+'\',[StringComparison]::OrdinalIgnoreCase)){throw 'Repository .local fixture required'}
$phase=Get-Content (Join-Path $work 'install-phase.json') -Raw | ConvertFrom-Json
if(!$phase.pass){throw 'Successful first phase required'}
$null=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes((Join-Path (Resolve-Path $Bundle).Path 'tools/SteamLauncher.exe')))
$checks=New-Object 'Collections.Generic.List[string]'
foreach($c in $phase.checks){$checks.Add([string]$c)}
function Check([bool]$ok,[string]$name){if(!$ok){throw ('FAIL: '+$name)};$checks.Add($name);Write-Host ('PASS: '+$name)}
function Refuses([scriptblock]$action,[string]$name){$refused=$false;try{& $action}catch{$refused=$true};Check $refused $name}
$log=[Action[string]]{param($s)Write-Host $s}
$source=(Resolve-Path -LiteralPath $Game).Path
$fixture=Join-Path $work 'game/hypnostasis.exe'
$fakeSteam=Join-Path $work 'steam';$bridgeHome=Join-Path $work 'home'
$config=Join-Path $fakeSteam 'userdata/123/config/localconfig.vdf';$config2=Join-Path $fakeSteam 'userdata/456/config/localconfig.vdf'
$sentinel=Join-Path $work 'profile/mp_save0.save'
$original=$phase.original;$sentinelHash=$phase.sentinel_sha256;$oldTag=$phase.previous_release;$active=$phase.active
$a=New-Object 'SteamBridgeWorker+Active';foreach($field in $active.PSObject.Properties){$a.($field.Name)=[string]$field.Value}
# A Steam verification/update restoring the same original leaves launch entry intact.
$copied=$false
for($attempt=0;$attempt -lt 10;$attempt++){try{Copy-Item -LiteralPath $source -Destination $fixture -Force;$copied=$true;break}catch [IO.IOException]{Start-Sleep -Milliseconds 300}}
if(!$copied){throw 'Original replacement remained locked after process exit'}
Check ([SteamLaunchOptions]::Read([IO.File]::ReadAllText($config)).Contains('SteamBridge.exe')) 'Steam original replacement cannot overwrite external entry'
# Unknown game bytes must never start using the old pack. Restore immediately.
$stream=[IO.File]::Open($fixture,[IO.FileMode]::Open,[IO.FileAccess]::ReadWrite)
try{$oldByte=$stream.ReadByte();$stream.Position=0;$stream.WriteByte([byte]($oldByte -bxor 1))}finally{$stream.Dispose()}
try{Refuses {[SteamBridgeWorker]::StartGame($bridgeHome,$fixture,$a,@('--headless'))} 'new unadapted game cannot launch old pack'}finally{$stream=[IO.File]::OpenWrite($fixture);try{$stream.WriteByte([byte]$oldByte)}finally{$stream.Dispose()}}
[SteamBridgeWorker]::Uninstall($fixture,$bridgeHome,$log,$fakeSteam)
Check ([SteamLaunchOptions]::Read([IO.File]::ReadAllText($config)) -eq '--windowed') 'uninstall restores original arguments'
Check ($null -eq [SteamLaunchOptions]::Read([IO.File]::ReadAllText($config2))) 'uninstall removes initially absent launch option'
Check ([SteamBridgeWorker]::Hash($source) -eq $original -and [SteamBridgeWorker]::Hash($sentinel) -eq $sentinelHash) 'real game and isolated save unchanged'
@{pass=$true;checks=$checks;previous_release=$oldTag;active=$active;actual_steam_ui=$false;real_install_modified=$false;real_save_modified=$false}|ConvertTo-Json -Depth 8|Set-Content (Join-Path $work 'result.json') -Encoding UTF8
