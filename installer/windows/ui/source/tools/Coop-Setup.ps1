# Windows PowerShell 5.1 / Windows Forms. No machine policy or registry writes.
[CmdletBinding()]
param(
    [ValidateSet('Install','Launch','Uninstall')][string]$Mode = 'Install',
    [string]$Target,
    [string]$ProfileRoot,
    [string]$Config
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
try {
    Add-Type -Path @((Join-Path $PSScriptRoot 'LocalBuilder.cs'),(Join-Path $PSScriptRoot 'InstallerUi.cs')) -ReferencedAssemblies System.Core,System.Web.Extensions,System.Windows.Forms,System.Drawing
    [Windows.Forms.Application]::EnableVisualStyles()
    $ui = New-Object CoopSetupForm($PSScriptRoot,$Mode,$Target,$ProfileRoot,$Config)
    [Windows.Forms.Application]::Run($ui)
} catch {
    [Windows.Forms.MessageBox]::Show("无法打开合作版管理工具。请完整解压开发包后重试。`r`n`r`n" + $_.Exception.Message,'Hypnostasis 合作版', 'OK','Error') | Out-Null
    exit 1
}
