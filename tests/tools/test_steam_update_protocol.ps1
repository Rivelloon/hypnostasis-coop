param([Parameter(Mandatory=$true)][string]$Bundle,[Parameter(Mandatory=$true)][string]$GameCopy,[Parameter(Mandatory=$true)][string]$Output)
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../.local'))
$game=(Resolve-Path -LiteralPath $GameCopy).Path
$out=[IO.Path]::GetFullPath($Output)
if (!$game.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase) -or !$out.StartsWith($root+'\',[StringComparison]::OrdinalIgnoreCase) -or (Test-Path -LiteralPath $out)) {throw 'New local fixture required'}
New-Item -ItemType Directory -Path $out | Out-Null
$bundleRoot=(Resolve-Path -LiteralPath $Bundle).Path
$null=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes((Join-Path $bundleRoot 'tools/SteamLauncher.exe')))
$checks=New-Object 'Collections.Generic.List[string]'
function Check($condition,$name){if(!$condition){throw $name};$checks.Add($name);Write-Host ('PASS '+$name)}
$ack=Join-Path $out 'ack.json'
[SteamAutoUpdate]::WriteReply($ack,'test-nonce','update','')
Check ([SteamAutoUpdate]::Acknowledged($ack,'test-nonce','update')) 'Matching update nonce accepted'
Check (![SteamAutoUpdate]::Acknowledged($ack,'wrong','update')) 'Wrong nonce refused'
Check (![SteamAutoUpdate]::Acknowledged($ack,'test-nonce','cancel')) 'Wrong state refused'
[SteamAutoUpdate]::WriteReply($ack,'test-nonce','cancel','')
Check (![SteamAutoUpdate]::Acknowledged($ack,'test-nonce','update')) 'Cancellation replaces update acknowledgement atomically'
$supportedBuild=[string](Get-Content (Join-Path $bundleRoot 'package.json') -Raw|ConvertFrom-Json).game_build
Check ([SteamAutoUpdate]::CompatibleBundle($bundleRoot,$supportedBuild)) 'Supported game build accepted'
Check (![SteamAutoUpdate]::CompatibleBundle($bundleRoot,'26923420')) 'Different game build refused'
$marker=Join-Path (Split-Path -Parent $game) '.hypnostasis-coop-steam.json'
$raw=[IO.File]::ReadAllBytes($marker)
try {
 $record=[SteamCoopInstaller]::InstalledState($game)
 $oldTag=[string]$record['release_tag']
 $record['previous_release_tag']=$oldTag;$record['release_tag']='coop-v9.0.0'
 foreach($key in @('pck_sha256','bundle_sha256','patch_sha256')) {$record['previous_'+$key]=$record[$key];$record[$key]='a'*64}
 [IO.File]::WriteAllText($marker,($record|ConvertTo-Json))
 $recovered=[SteamCoopInstaller]::InstalledState($game)
 Check ($recovered['release_tag'] -eq $oldTag) 'Interrupted pre-swap journal resolves previous release tag'
 Check ($recovered['pck_sha256'] -eq $record['previous_pck_sha256']) 'Interrupted journal resolves actual old PCK'
} finally {[IO.File]::WriteAllBytes($marker,$raw)}
$reply=Join-Path $out 'reply.json'
$result=[SteamAutoUpdate]::Run(@('--game-start',$game,'--pid',([string]$PID),'--reply',$reply,'--ack',$ack,'--skip',(Join-Path $out 'skip.json'),'--token','test-nonce','--no-steam-restart'))
Check ($result -eq 1) 'Wrong game process refused before network and writes'
$r=Get-Content -LiteralPath $reply -Raw|ConvertFrom-Json
Check ($r.status -eq 'continue') 'Failed pre-exit check leaves game running'
Check ([Convert]::ToBase64String([IO.File]::ReadAllBytes($marker)) -eq [Convert]::ToBase64String($raw)) 'Failed check preserves exact installed marker'
[IO.File]::WriteAllText((Join-Path $out 'result.json'),(@{pass=$true;checks=@($checks)}|ConvertTo-Json -Depth 5))
