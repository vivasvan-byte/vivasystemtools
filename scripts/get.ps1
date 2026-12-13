#requires -Version 5.1
<#
.SYNOPSIS
    VIVASVAN BYTE - VivaSystem Tools Official Verified Launcher.
.DESCRIPTION
    Downloads the official VivaSystem Tools release manifest over HTTPS,
    retrieves the release package, verifies its SHA-256 checksum, and requests
    explicit user confirmation before launching.
#>
[CmdletBinding()]
param(
    [string]$ManifestUrl = 'https://vivasystemtools.pages.dev/releases/manifest.json',

    [switch]$VerifyOnly,

    [switch]$Elevate
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

function Assert-HttpsUri {
    param([string]$UriString)
    $uri = $null
    if (-not [System.Uri]::TryCreate($UriString, [System.UriKind]::Absolute, [ref]$uri) -or $uri.Scheme -ne 'https') {
        throw "Security policy requires an HTTPS URL. Rejected: $UriString"
    }
}

Write-Host ''
Write-Host '  VIVASVAN BYTE - VivaSystem Tools Verified Launcher' -ForegroundColor Cyan
Write-Host '  ==================================================' -ForegroundColor DarkGray

Assert-HttpsUri -UriString $ManifestUrl
[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12

Write-Host "  [i] Fetching release manifest: $ManifestUrl" -ForegroundColor Cyan
$manifest = Invoke-RestMethod -Uri $ManifestUrl -Method Get -TimeoutSec 15 -ErrorAction Stop

if ([string]::IsNullOrWhiteSpace($manifest.version) -or
    [string]::IsNullOrWhiteSpace($manifest.downloadUrl) -or
    [string]::IsNullOrWhiteSpace($manifest.sha256)) {
    throw 'Invalid release manifest: missing version, downloadUrl, or sha256.'
}

Assert-HttpsUri -UriString ([string]$manifest.downloadUrl)

$expectedHash = ([string]$manifest.sha256).Trim().ToUpperInvariant()
if ($expectedHash -notmatch '^[A-F0-9]{64}$') {
    throw "Invalid SHA-256 format in manifest: $expectedHash"
}

Write-Host "  [i] Release Version : v$($manifest.version)" -ForegroundColor White
Write-Host "  [i] Package URL     : $($manifest.downloadUrl)" -ForegroundColor Gray
Write-Host "  [i] Expected SHA256 : $expectedHash" -ForegroundColor Gray

$stageRoot = Join-Path -Path $env:TEMP -ChildPath ("VivaSystemTools-Launch-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -Path $stageRoot -ItemType Directory -Force | Out-Null
$zipPath = Join-Path -Path $stageRoot -ChildPath 'VivaSystemTools.zip'

try {
    Write-Host '  [i] Downloading official release archive...' -ForegroundColor Cyan
    Invoke-WebRequest -Uri ([string]$manifest.downloadUrl) -OutFile $zipPath -UseBasicParsing -TimeoutSec 45 -ErrorAction Stop

    $actualHash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($actualHash -ne $expectedHash) {
        Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
        throw "SHA-256 verification FAILED! Expected $expectedHash, got $actualHash. Aborting."
    }

    Write-Host "  [+] SHA-256 integrity verified: $actualHash" -ForegroundColor Green

    if ($VerifyOnly) {
        Write-Host '  [+] VerifyOnly mode complete. Staging directory cleaned.' -ForegroundColor Green
        Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
        return
    }

    Write-Host ''
    Write-Host '  [!] Confirmation required before extracting and running VivaSystem Tools.' -ForegroundColor Yellow
    $answer = Read-Host '  Proceed to extract and launch VivaSystem Tools? [y/N]'
    if ($answer.Trim() -notmatch '^(y|yes)$') {
        Write-Host '  [-] Launch cancelled by user. Cleaning temporary files...' -ForegroundColor Yellow
        Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
        return
    }

    $extractDir = Join-Path -Path $stageRoot -ChildPath 'app'
    Expand-Archive -LiteralPath $zipPath -DestinationPath $extractDir -Force

    $entryPs1 = Join-Path -Path $extractDir -ChildPath 'src\VivaSystemTools.ps1'
    if (-not (Test-Path -LiteralPath $entryPs1)) {
        throw "Entry script not found inside verified archive: $entryPs1"
    }

    if ($Elevate) {
        $elevPrompt = Read-Host '  Confirm UAC Administrator elevation? [y/N]'
        if ($elevPrompt.Trim() -match '^(y|yes)$') {
            Start-Process -FilePath 'powershell.exe' -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$entryPs1`"" -Verb RunAs
            return
        }
    }

    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $entryPs1
} finally {
    # Leave staged files only if elevated process is actively launching from them
    if (-not $Elevate -and (Test-Path -LiteralPath $stageRoot)) {
        Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
