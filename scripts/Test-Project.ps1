#requires -Version 5.1
<#
.SYNOPSIS
    Runs automated Pester tests and non-destructive CLI functional checks for VivaSystem Tools.
#>
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$projectRoot = Split-Path -Path $PSScriptRoot -Parent
$testsDir = Join-Path -Path $projectRoot -ChildPath 'tests'

Import-Module Pester -ErrorAction Stop

Write-Host '[*] Running VivaSystem Tools Automated Test Suite...' -ForegroundColor Cyan
$result = Invoke-Pester -Script $testsDir -PassThru

if ($result.FailedCount -gt 0) {
    Write-Host "[X] $($result.FailedCount) test(s) failed." -ForegroundColor Red
    exit 1
}

Write-Host '[*] Running non-destructive CLI functional checks...' -ForegroundColor Cyan
$entryPs1 = Join-Path -Path $projectRoot -ChildPath 'src\VivaSystemTools.ps1'

$statusJson = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $entryPs1 -Action Status -Json
$statusObj = $statusJson | ConvertFrom-Json
if ($statusObj.Brand -ne 'VIVASVAN BYTE') {
    throw 'CLI Status JSON check failed: Brand mismatch.'
}

$infoJson = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $entryPs1 -Action Info -Json
$infoObj = $infoJson | ConvertFrom-Json
if ($null -eq $infoObj.Processors) {
    throw 'CLI Info JSON check failed: Processors missing.'
}

Write-Host "[+] All $($result.PassedCount) Pester tests and CLI checks passed." -ForegroundColor Green
exit 0
