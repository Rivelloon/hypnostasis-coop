# Original-engine integration; all writes/launch profiles stay in a new .local fixture.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$Game,
    [Parameter(Mandatory=$true)][string]$Bundle,
    [Parameter(Mandatory=$true)][string]$Workspace,
    [string]$PreviousSteamFiles,
    [string]$VanillaBootLog,
    [switch]$ResumeInstalled
)
$ErrorActionPreference = 'Stop'
$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$local = Join-Path $repo '.local'
$work = [IO.Path]::GetFullPath($Workspace)
if (-not $work.StartsWith($local + '\', [StringComparison]::OrdinalIgnoreCase) -or ((Test-Path -LiteralPath $work) -and -not $ResumeInstalled)) { throw 'Use a new fixture under repository .local, or explicitly resume an installed fixture.' }
for ($checkPath = $work; $checkPath; $checkPath = Split-Path -Parent $checkPath) {
    if ((Test-Path -LiteralPath $checkPath) -and ((Get-Item -LiteralPath $checkPath -Force).Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw 'No links in fixture path.' }
}
$source = [IO.Path]::GetFullPath($Game)
$bundleRoot = [IO.Path]::GetFullPath($Bundle)
Add-Type -Path (Join-Path $bundleRoot 'tools/LocalBuilder.cs'),(Join-Path $bundleRoot 'tools/SteamInstaller.cs') -ReferencedAssemblies System.Core,System.Web.Extensions
$sourceHash = [CoopLocalBuilder]::HashFile($source)
if ($sourceHash -ne [CoopLocalBuilder]::OriginalHash) { throw 'Source version differs.' }
$gameDir = Join-Path $work 'game'
$fixture = Join-Path $gameDir 'hypnostasis.exe'
if (-not $ResumeInstalled) {
    New-Item -ItemType Directory -Path $gameDir,(Join-Path $work 'profile'),(Join-Path $work 'evidence') | Out-Null
    Copy-Item -LiteralPath $source -Destination $fixture
    foreach ($file in Get-ChildItem -LiteralPath (Split-Path -Parent $source) -File) {
        if ($file.Extension -eq '.dll' -or $file.Name -eq 'steam_appid.txt') { Copy-Item -LiteralPath $file.FullName -Destination $gameDir }
    }
} elseif (-not (Test-Path -LiteralPath (Join-Path $gameDir '.hypnostasis-coop-steam.json'))) { throw 'Resume requires installed fixture marker.' }
$checks = New-Object 'Collections.Generic.List[string]'
$log = [Action[string]]{ param($line) Write-Host $line }
function Assert-Check([bool]$Condition, [string]$Name) {
    if (-not $Condition) { throw ('FAIL: ' + $Name) }
    $checks.Add($Name); Write-Host ('PASS: ' + $Name)
}
function Expect-Refusal([scriptblock]$Action, [string]$Name) {
    $refused = $false
    try { & $Action } catch { $refused = $true }
    Assert-Check $refused $Name
}
$marker = Join-Path $gameDir '.hypnostasis-coop-steam.json'
$backup = Join-Path $gameDir 'hypnostasis.exe.coop-original'
$pack = Join-Path $gameDir 'hypnostasis.pck'
if ($PreviousSteamFiles -and !$ResumeInstalled) {
    $previous = (Resolve-Path -LiteralPath $PreviousSteamFiles).Path
    $old = Get-Content -LiteralPath (Join-Path $previous '.hypnostasis-coop-steam.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    Assert-Check ($old.game_build -in @('26923420','27001800')) 'previous Steam build marker'
    $old.game = $fixture
    [IO.File]::WriteAllText($marker, ($old | ConvertTo-Json))
    Copy-Item -LiteralPath (Join-Path $previous 'hypnostasis.exe.coop-original') -Destination $backup
    [IO.File]::WriteAllText($pack, 'foreign-file')
    Expect-Refusal { [SteamCoopInstaller]::Install($fixture, $bundleRoot, $log) } 'changed previous pack blocks migration'
    Assert-Check ([IO.File]::ReadAllText($pack) -eq 'foreign-file' -and [CoopLocalBuilder]::HashFile($fixture) -eq $sourceHash) 'foreign pack and patched game preserved'
    Copy-Item -LiteralPath (Join-Path $previous 'hypnostasis.pck') -Destination $pack -Force
    Assert-Check ([CoopLocalBuilder]::HashFile($pack) -eq $old.pck_sha256) 'previous installed pack verified'
}
[SteamCoopInstaller]::Install($fixture, $bundleRoot, $log)
$record = Get-Content -LiteralPath $marker -Raw -Encoding UTF8 | ConvertFrom-Json
$markerText = [IO.File]::ReadAllText($marker)
Assert-Check (([CoopLocalBuilder]::HashFile($fixture)) -eq [SteamCoopInstaller]::EngineHash) 'installed original-name engine'
Assert-Check (([CoopLocalBuilder]::HashFile($backup)) -eq $sourceHash) 'original backup exact'
Assert-Check (([CoopLocalBuilder]::HashFile($pack)) -eq $record.pck_sha256) 'external pack exact'
Assert-Check (@(Get-ChildItem -LiteralPath $work -Directory -Filter '.hypnostasis-coop-build-*').Count -eq 0) 'temporary runtime cleaned'
[SteamCoopInstaller]::Install($fixture, $bundleRoot, $log)
Assert-Check (([IO.File]::ReadAllText($marker)) -eq $markerText) 'repeat install idempotent'
$start = New-Object Diagnostics.ProcessStartInfo
$start.FileName = $fixture
$start.WorkingDirectory = $gameDir
$start.Arguments = '--headless --audio-driver Dummy --max-fps 60 --quit-after 180 -- --coop-disable-achievements'
$start.UseShellExecute = $false
$start.CreateNoWindow = $true
$start.RedirectStandardOutput = $true
$start.RedirectStandardError = $true
$start.EnvironmentVariables['APPDATA'] = Join-Path $work 'profile'
$start.EnvironmentVariables['LOCALAPPDATA'] = Join-Path $work 'profile'
$process = New-Object Diagnostics.Process
$process.StartInfo = $start
[void]$process.Start()
$stdout = $process.StandardOutput.ReadToEndAsync()
$stderr = $process.StandardError.ReadToEndAsync()
Expect-Refusal { [SteamCoopInstaller]::Uninstall($fixture, $log) } 'running game blocks uninstall'
if (-not $process.WaitForExit(60000)) { $process.Kill(); throw 'Fixture engine timeout.' }
$outText = $stdout.Result
$errText = $stderr.Result
[IO.File]::WriteAllText((Join-Path $work 'evidence/boot.stdout.log'), $outText)
[IO.File]::WriteAllText((Join-Path $work 'evidence/boot.stderr.log'), $errText)
Assert-Check ($process.ExitCode -eq 0 -and $outText.Contains('COOP_BOOT: original campaign mod')) 'default executable discovers co-op pack without main-pack argument'
Assert-Check ($outText.Contains('steamInitEx raw result:') -and $outText.Contains('Steamworks: initialized.')) 'Steam API initializes from installed entry'
# Exact native shutdown diagnostics also retained by earlier original-engine
# runs. Do not suppress other resource counts, script errors or loading errors.
$knownExitLines = @('ERROR: Editor plugin is not registered: GifToSpriteFramesPlugin','ERROR: Editor plugin is not registered: GifToAnimatedTexturePlugin','ERROR: 2 resources still in use at exit (run with --verbose for details).')
$certificateError = 'ERROR: Failed to read the root certificate store.'
if ($VanillaBootLog -and ((Get-Content -LiteralPath $VanillaBootLog) -contains $certificateError)) {
    $knownExitLines += $certificateError
}
$unexpected = @(($outText + "`n" + $errText) -split "`r?`n" | Where-Object { $_ -match 'SCRIPT ERROR|Parse Error|Failed loading resource|ERROR:' -and $_ -notin $knownExitLines })
Assert-Check ($unexpected.Count -eq 0) 'production boot has no unexpected engine errors (exact known native exit diagnostics retained)'
Copy-Item -LiteralPath $marker -Destination (Join-Path $work 'evidence/install-marker.json')
$packHold = Join-Path $work 'pack-held-for-recovery.pck'
Move-Item -LiteralPath $pack -Destination $packHold
Expect-Refusal { [IO.File]::WriteAllText($pack, 'foreign-file'); [SteamCoopInstaller]::Uninstall($fixture, $log) } 'changed pack refuses removal'
Assert-Check (([IO.File]::ReadAllText($pack)) -eq 'foreign-file') 'unknown pack preserved'
Remove-Item -LiteralPath $pack
# Missing PCK is a recoverable partial installation; backup remains authoritative.
[SteamCoopInstaller]::Uninstall($fixture, $log)
Assert-Check (([CoopLocalBuilder]::HashFile($fixture)) -eq $sourceHash -and -not (Test-Path -LiteralPath $marker)) 'missing-pack recovery restores original'
[SteamCoopInstaller]::Uninstall($fixture, $log)
Assert-Check (([CoopLocalBuilder]::HashFile($fixture)) -eq $sourceHash) 'repeat uninstall idempotent'
# Simulate interruption after journal + partial staging, before EXE replacement.
[IO.File]::WriteAllText($marker, $markerText)
[IO.File]::WriteAllText((Join-Path $gameDir '.hypnostasis-coop-pack.new'), 'interrupted-copy')
[SteamCoopInstaller]::Uninstall($fixture, $log)
Assert-Check (-not (Test-Path -LiteralPath (Join-Path $gameDir '.hypnostasis-coop-pack.new'))) 'interrupted staging cleaned without backup'
# Simulate completed install then Steam restoring the original EXE. Keep final pack.
[IO.File]::WriteAllText($marker, $markerText)
Copy-Item -LiteralPath $fixture -Destination $backup
Move-Item -LiteralPath $packHold -Destination $pack
[SteamCoopInstaller]::Uninstall($fixture, $log)
Assert-Check (([CoopLocalBuilder]::HashFile($fixture)) -eq $sourceHash -and -not (Test-Path -LiteralPath $pack) -and -not (Test-Path -LiteralPath $backup)) 'Steam repaired original cleanup'
[IO.File]::WriteAllText($pack, 'unmanaged-pack')
Expect-Refusal { [SteamCoopInstaller]::Install($fixture, $bundleRoot, $log) } 'unmanaged pack blocks installation'
Assert-Check (([IO.File]::ReadAllText($pack)) -eq 'unmanaged-pack') 'unmanaged pack preserved'
Remove-Item -LiteralPath $pack
$originalHold = Join-Path $work 'original-held.exe'
Move-Item -LiteralPath $fixture -Destination $originalHold
[IO.File]::WriteAllText($fixture, 'unsupported-game-build')
Expect-Refusal { [SteamCoopInstaller]::Install($fixture, $bundleRoot, $log) } 'unsupported game version rejected'
Assert-Check (([IO.File]::ReadAllText($fixture)) -eq 'unsupported-game-build') 'unsupported game unchanged'
Remove-Item -LiteralPath $fixture
Move-Item -LiteralPath $originalHold -Destination $fixture
Assert-Check (([CoopLocalBuilder]::HashFile($source)) -eq $sourceHash) 'real game unchanged'
$result = [ordered]@{ pass=$true; checks=@($checks); bundle_sha256=[CoopLocalBuilder]::HashFile((Join-Path $bundleRoot 'package.json')); patch_sha256=$record.patch_sha256; pck_sha256=$record.pck_sha256; original_sha256=$sourceHash; engine_sha256=$record.engine_sha256; actual_steam_ui_launch=$false; headless_no_main_pack=$true; known_native_exit_diagnostics=$knownExitLines }
[IO.File]::WriteAllText((Join-Path $work 'evidence/result.json'), ($result | ConvertTo-Json -Depth 6))
Write-Host ('All installer checks passed: ' + $checks.Count)
