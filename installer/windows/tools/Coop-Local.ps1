# Windows PowerShell 5.1; per-process compilation only, no Python or external runtime.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateSet('Install','Launch','Uninstall')][string]$Action,
    [string]$Game,
    [Parameter(Mandatory=$true)][string]$Target,
    [string]$Bundle,
    [string]$ProfileRoot,
    [string]$Profile = 'default',
    [switch]$Headless,
    [string[]]$GameArgs = @()
)
$ErrorActionPreference = 'Stop'
try {
    if (-not $Bundle) { $Bundle = Split-Path -Parent $PSScriptRoot }
    Add-Type -Path (Join-Path $PSScriptRoot 'LocalBuilder.cs') -ReferencedAssemblies 'System.Core','System.Web.Extensions'
    switch ($Action) {
        'Install' {
            if (-not $Game) { throw 'Install requires -Game pointing to the original hypnostasis.exe.' }
            [CoopLocalBuilder]::Install($Game, $Bundle, $Target)
        }
        'Launch' {
            if (-not $ProfileRoot) { $ProfileRoot = [IO.Path]::GetFullPath($Target).TrimEnd('\') + '.profiles' }
            $gameExit = [CoopLocalBuilder]::Launch($Target, $ProfileRoot, $Profile, $Headless.IsPresent, $GameArgs)
            exit $gameExit
        }
        'Uninstall' { [CoopLocalBuilder]::Uninstall($Target); Write-Output 'Runtime removed; separate profiles/saves retained.' }
    }
} catch {
    [Console]::Error.WriteLine($_.Exception.ToString())
    exit 1
}
