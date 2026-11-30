[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$Bundle,[Parameter(Mandatory=$true)][string]$Game,[Parameter(Mandatory=$true)][string]$Workspace,[string]$OldBundle,[switch]$ResumeExisting)
$ErrorActionPreference='Stop'
$repo=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$work=[IO.Path]::GetFullPath($Workspace)
if (!$work.StartsWith((Join-Path $repo '.local')+'\',[StringComparison]::OrdinalIgnoreCase) -or ((Test-Path -LiteralPath $work) -and !$ResumeExisting)) {throw 'New isolated .local fixture required'}
$bundleRoot=(Resolve-Path -LiteralPath $Bundle).Path
$source=(Resolve-Path -LiteralPath $Game).Path
$null=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes((Join-Path $bundleRoot 'tools/SteamLauncher.exe')))
$checks=New-Object 'Collections.Generic.List[string]'
function Check([bool]$ok,[string]$name){if(!$ok){throw ('FAIL: '+$name)};$checks.Add($name);Write-Host ('PASS: '+$name)}
function Refuses([scriptblock]$action,[string]$name){$refused=$false;try{& $action}catch{$refused=$true};Check $refused $name}
$log=[Action[string]]{param($s)Write-Host $s}
$base='"UserLocalConfigStore" { "Software" { "Valve" { "Steam" { "apps" { "42" { "LaunchOptions" "other game" } "3611760" { "name" "test" "LaunchOptions" "--windowed" } } } } } }'
$changed=[SteamLaunchOptions]::Replace($base,'"C:\with spaces\中文\SteamBridge.exe" %command% --windowed')
Check ([SteamLaunchOptions]::Read($changed) -eq '"C:\with spaces\中文\SteamBridge.exe" %command% --windowed') 'VDF quotes backslashes Unicode roundtrip'
Check ([SteamLaunchOptions]::Replace($changed,'--windowed') -eq $base) 'only target LaunchOptions token changes'
$fresh='"UserLocalConfigStore" { "Software" { "Valve" { "Steam" { "apps" { "42" { "LaunchOptions" "other game" } } } } } }'
Check ([SteamLaunchOptions]::Read([SteamLaunchOptions]::Replace($fresh,'fresh')) -eq 'fresh') 'first install before first game launch supported'
Refuses {[SteamLaunchOptions]::Read($base.Replace('"name" "test"','"LaunchOptions" "duplicate"'))} 'duplicate launch options refused'
Refuses {[SteamLaunchOptions]::Wrapped('C:\SteamBridge.exe','other %command%')} 'existing custom wrapper preserved by refusing overwrite'
Refuses {[SteamBridgeWorker]::Child($work,'../outside')} 'escaping cache path refused'
$gameDir=Join-Path $work 'game';$fakeSteam=Join-Path $work 'steam';$bridgeHome=Join-Path $work 'home'
$profile=Join-Path $work 'profile';$config=Join-Path $fakeSteam 'userdata/123/config/localconfig.vdf';$config2=Join-Path $fakeSteam 'userdata/456/config/localconfig.vdf'
New-Item -ItemType Directory -Path $gameDir,$profile,(Split-Path $config),(Split-Path $config2) -Force | Out-Null
[IO.File]::WriteAllText($config,$base);[IO.File]::WriteAllText($config2,$fresh)
$fixture=Join-Path $gameDir 'hypnostasis.exe'
Copy-Item -LiteralPath $source -Destination $fixture
foreach($f in Get-ChildItem -LiteralPath (Split-Path $source) -File){if($f.Extension -eq '.dll' -or $f.Name -eq 'steam_appid.txt'){Copy-Item -LiteralPath $f.FullName -Destination $gameDir}}
$original=[SteamBridgeWorker]::Hash($source)
$sentinel=Join-Path $profile 'mp_save0.save';[IO.File]::WriteAllText($sentinel,'DO NOT MODIFY PLAYER SAVE');$sentinelHash=[SteamBridgeWorker]::Hash($sentinel)
if($OldBundle){
    $old=(Resolve-Path -LiteralPath $OldBundle).Path
    $r=Join-Path $work 'old-install.json'
    $p=Start-Process -FilePath (Join-Path $old 'tools/SteamLauncher.exe') -ArgumentList ('--apply-update "'+$fixture+'" --result "'+$r+'"') -PassThru -WindowStyle Hidden
    $p.WaitForExit();Check ((Get-Content $r -Raw | ConvertFrom-Json).status -eq 'installed') 'actual older release installed into fixture'
    $oldTag=(Get-Content (Join-Path $gameDir '.hypnostasis-coop-steam.json') -Raw | ConvertFrom-Json).release_tag
}
[SteamBridgeWorker]::Install($fixture,$bundleRoot,$bridgeHome,$fakeSteam,$log)
Check ([SteamBridgeWorker]::Hash($fixture) -eq $original) 'original embedded EXE restored and retained'
Check (!(Test-Path (Join-Path $gameDir 'hypnostasis.pck')) -and !(Test-Path ($fixture+'.coop-original'))) 'legacy pack and backup removed through recognized migration'
$active=Get-Content (Join-Path $bridgeHome 'active.json') -Raw | ConvertFrom-Json
Check ($active.release_tag -eq 'coop-v1.0.7') 'active release committed'
Check ([SteamLaunchOptions]::Read([IO.File]::ReadAllText($config)).EndsWith('%command% --windowed')) 'Steam wrapper configured and prior arguments preserved'
Check ([SteamLaunchOptions]::Read([IO.File]::ReadAllText($config2)).EndsWith('%command%')) 'fresh account Steam wrapper configured'
Check (Test-Path (Join-Path $bridgeHome '卸载联机Mod.cmd')) 'uninstall entry persists outside extracted ZIP'
$before=[IO.File]::ReadAllText((Join-Path $bridgeHome 'active.json'))
[SteamBridgeWorker]::Install($fixture,$bundleRoot,$bridgeHome,$fakeSteam,$log)
Check ([IO.File]::ReadAllText((Join-Path $bridgeHome 'active.json')) -eq $before) 'repeat install idempotent'
# Launch from the persistent copied bundle after the source bundle is unavailable.
$cacheWorker=Join-Path $bridgeHome ($active.bundle+'/tools/SteamLauncher.exe')
Check ([SteamBridgeWorker]::Hash($cacheWorker) -eq $active.worker_sha256) 'worker runs from persistent copied installation'
$env:APPDATA=$profile;$env:LOCALAPPDATA=Join-Path $profile 'Local';New-Item -ItemType Directory -Path $env:LOCALAPPDATA -Force | Out-Null
$a=New-Object 'SteamBridgeWorker+Active';foreach($field in $active.PSObject.Properties){$a.($field.Name)=[string]$field.Value}
$boot=Join-Path $work 'boot.log'
# A real launch session ends its worker before Steam may replace the EXE.
# Use the actual child worker instead of keeping its .NET module inspection
# handles alive in this test host across the simulated Steam patch.
$p=Start-Process -FilePath $cacheWorker -ArgumentList ('--bridge-run "'+$bridgeHome+'" "'+$fixture+'" --headless --quit-after 30 --log-file "'+$boot+'" -- --coop-disable-achievements') -PassThru -WindowStyle Hidden
$p.WaitForExit(60000) | Out-Null
if(!$p.HasExited){$p.Kill();throw 'Boot timed out'}
$p.Dispose()
Check ((Get-Content $boot -Raw).Contains('COOP_BOOT: original campaign mod')) 'original embedded EXE actually loads external co-op pack'
Refuses {[SteamBridgeWorker]::StartGame($bridgeHome,$fixture,$a,@('--main-pack','other.pck'))} 'conflicting resource override refused'
Check ([SteamBridgeWorker]::Hash($sentinel) -eq $sentinelHash) 'save sentinel unchanged'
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
