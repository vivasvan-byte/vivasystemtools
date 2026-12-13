#requires -Version 5.1
<#
.SYNOPSIS
    VIVASVAN BYTE - VivaSystem Tools Main Entrypoint.
.DESCRIPTION
    Lightweight Windows 10/11 x64 system management and genuine Microsoft licensing utility.
.PARAMETER Action
    Optional non-interactive CLI action: Interactive (default), Status, Info, CheckUpdate, ExportDiagnostics, TempPreview.
.PARAMETER Elevate
    Requests UAC elevation before launching if not currently running as Administrator.
.PARAMETER Json
    Outputs non-interactive command results as JSON.
#>
[CmdletBinding()]
param(
    [ValidateSet('Interactive', 'Status', 'Info', 'CheckUpdate', 'ExportDiagnostics', 'TempPreview')]
    [string]$Action = 'Interactive',

    [switch]$Elevate,

    [switch]$Json
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$moduleDir = Join-Path -Path $PSScriptRoot -ChildPath 'Modules'
Import-Module (Join-Path -Path $moduleDir -ChildPath 'Viva.Common.psm1')

Initialize-VivaLogging | Out-Null
$config = Get-VivaConfig
$isAdmin = Test-VivaIsAdmin
Write-VivaLog -Message "Started $($config.brand) $($config.productName) v$($config.version) [Action=$Action, Admin=$isAdmin]" -Level 'INFO' -Category 'Startup'

if ($Elevate -and -not $isAdmin) {
    $elevResult = Request-VivaElevation -ScriptPath $PSCommandPath -ArgumentList @('-Action', $Action)
    if ($elevResult.Relaunched) {
        exit 0
    }
}

switch ($Action) {
    'Status' {
        Import-VivaModule -ModuleName 'Viva.SystemInfo'
        Import-VivaModule -ModuleName 'Viva.Licensing'
        $result = [PSCustomObject]@{
            Brand          = $config.brand
            Product        = $config.productName
            Version        = $config.version
            IsAdmin        = $isAdmin
            OsInfo         = (Get-VivaOsInfo)
            WindowsLicense = (Get-VivaWindowsLicenseStatus)
            DigitalLicense = (Get-VivaDigitalLicenseStatus)
            OfficeLicense  = (Get-VivaOfficeLicenseStatus)
        }
        if ($Json) {
            $result | ConvertTo-Json -Depth 6
        } else {
            Write-Host "$($config.brand) - $($config.productName) v$($config.version)" -ForegroundColor Cyan
            Write-Host "Windows : $($result.OsInfo.Caption) ($($result.OsInfo.DisplayVersion), Build $($result.OsInfo.FullBuild), $($result.OsInfo.Architecture))"
            Write-Host "Win Lic : $($result.WindowsLicense.Summary)"
            Write-Host "Digital : $($result.DigitalLicense.DigitalLicenseDetected) - $($result.DigitalLicense.Basis)"
            Write-Host "Office  : $($result.OfficeLicense.Summary)"
        }
    }
    'Info' {
        Import-VivaModule -ModuleName 'Viva.SystemInfo'
        $hw = Get-VivaHardwareInfo
        if ($Json) { $hw | ConvertTo-Json -Depth 5 } else { $hw | Format-List }
    }
    'CheckUpdate' {
        Import-VivaModule -ModuleName 'Viva.Updater'
        $upd = Test-VivaUpdate
        if ($Json) { $upd | ConvertTo-Json -Depth 4 } else { $upd | Format-List }
    }
    'TempPreview' {
        Import-VivaModule -ModuleName 'Viva.SystemInfo'
        $prev = Get-VivaTempCleanupPreview
        if ($Json) { $prev | ConvertTo-Json -Depth 4 } else { $prev | Format-List }
    }
    'ExportDiagnostics' {
        Import-VivaModule -ModuleName 'Viva.SystemInfo'
        Import-VivaModule -ModuleName 'Viva.Licensing'
        $bundle = [PSCustomObject]@{
            GeneratedAt    = (Get-Date).ToString('o')
            AppVersion     = $config.version
            OsInfo         = (Get-VivaOsInfo -IncludeExtendedCim)
            WindowsLicense = (Get-VivaWindowsLicenseStatus)
            DigitalLicense = (Get-VivaDigitalLicenseStatus)
            OfficeLicense  = (Get-VivaOfficeLicenseStatus)
            Hardware       = (Get-VivaHardwareInfo)
            Network        = (Invoke-VivaNetworkDiagnostics -SkipRemoteProbe)
        }
        $path = Export-VivaDiagnosticReport -DiagnosticData $bundle
        if ($Json) {
            [PSCustomObject]@{ ReportPath = $path } | ConvertTo-Json
        } else {
            Write-VivaStatus -Message "Diagnostic report exported: $path" -Type Success
        }
    }
    default {
        Import-VivaModule -ModuleName 'Viva.SystemInfo'
        Import-VivaModule -ModuleName 'Viva.Licensing'
        Import-VivaModule -ModuleName 'Viva.UI'
        Start-VivaInteractiveConsole -EntryScriptPath $PSCommandPath
    }
}
