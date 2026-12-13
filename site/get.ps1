#requires -Version 5.1
<#
.SYNOPSIS
    VIVASVAN BYTE - VivaSystem Tools Official Verified Launcher.
.DESCRIPTION
    Downloads the VivaSystem Tools release manifest from the specified base URL
    (or production default), retrieves the release archive, verifies its SHA-256
    checksum, and requests explicit user confirmation before launching.
    Allows HTTP only for loopback development addresses; enforces HTTPS in production.
#>
[CmdletBinding()]
param(
    [string]$BaseUrl,

    [string]$ManifestUrl,

    [switch]$VerifyOnly,

    [switch]$Elevate
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$defaultProductionBaseUrl = 'https://vivasystemtools.pages.dev'

function Assert-AllowedReleaseUri {
    param([string]$UriString)

    $uri = $null
    if (-not [System.Uri]::TryCreate($UriString, [System.UriKind]::Absolute, [ref]$uri)) {
        throw "Invalid URL: $UriString"
    }

    if ($uri.Scheme -eq [System.Uri]::UriSchemeHttps) {
        return $uri
    }

    if ($uri.Scheme -eq [System.Uri]::UriSchemeHttp -and $uri.IsLoopback) {
        return $uri
    }

    throw "Security policy requires HTTPS for production URLs (HTTP is allowed only for loopback development addresses). Rejected: $UriString"
}

function Get-VivaExecutionPolicyStatus {
    $effective = [string](Get-ExecutionPolicy)
    $scopeList = @(Get-ExecutionPolicy -List)
    $machinePolicy = [string](($scopeList | Where-Object { $_.Scope -eq 'MachinePolicy' } | Select-Object -First 1).ExecutionPolicy)
    $userPolicy = [string](($scopeList | Where-Object { $_.Scope -eq 'UserPolicy' } | Select-Object -First 1).ExecutionPolicy)

    $restrictive = @('Restricted', 'AllSigned')
    $gpoBlocked = ($machinePolicy -in $restrictive) -or ($userPolicy -in $restrictive)
    $gpoScope = if ($machinePolicy -in $restrictive) {
        "MachinePolicy ($machinePolicy)"
    } elseif ($userPolicy -in $restrictive) {
        "UserPolicy ($userPolicy)"
    } else {
        $null
    }

    $inProcessPermitted = ($effective -in @('Bypass', 'Unrestricted', 'RemoteSigned'))

    return [PSCustomObject]@{
        Effective          = $effective
        MachinePolicy      = $machinePolicy
        UserPolicy         = $userPolicy
        GroupPolicyBlocked = $gpoBlocked
        GroupPolicyScope   = $gpoScope
        InProcessPermitted = $inProcessPermitted
    }
}

function Get-InvokedLauncherBaseUrl {
    try {
        $stackText = (Get-PSCallStack | ForEach-Object {
            if ($null -ne $_.Position -and -not [string]::IsNullOrWhiteSpace($_.Position.Text)) {
                $_.Position.Text
            }
        }) -join "`n"

        $match = [System.Text.RegularExpressions.Regex]::Match(
            $stackText,
            '(https?://[^\s"''`]+?)/get\.ps1(?:\?[^\s"''`]*)?',
            [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
        )
        if ($match.Success) {
            return $match.Groups[1].Value.TrimEnd('/')
        }
    } catch {
        # Fallback to environment or default production URL
    }
    return $null
}

Write-Host ''
Write-Host '  VIVASVAN BYTE - VivaSystem Tools Verified Launcher' -ForegroundColor Cyan
Write-Host '  ==================================================' -ForegroundColor DarkGray

$detectedCallStackBase = Get-InvokedLauncherBaseUrl
if ([string]::IsNullOrWhiteSpace($BaseUrl) -and -not [string]::IsNullOrWhiteSpace($env:VIVA_BASE_URL)) {
    $BaseUrl = $env:VIVA_BASE_URL
} elseif ([string]::IsNullOrWhiteSpace($BaseUrl) -and -not [string]::IsNullOrWhiteSpace($detectedCallStackBase)) {
    $BaseUrl = $detectedCallStackBase
}

$explicitBaseProvided = -not [string]::IsNullOrWhiteSpace($BaseUrl)

if (-not [string]::IsNullOrWhiteSpace($ManifestUrl)) {
    $manifestUri = Assert-AllowedReleaseUri -UriString $ManifestUrl
    if ($explicitBaseProvided) {
        $resolvedBase = $BaseUrl.Trim().TrimEnd('/')
        $null = Assert-AllowedReleaseUri -UriString $resolvedBase
    } else {
        $resolvedBase = $manifestUri.GetLeftPart([System.UriPartial]::Authority)
    }
} else {
    $resolvedBase = if ($explicitBaseProvided) { $BaseUrl.Trim().TrimEnd('/') } else { $defaultProductionBaseUrl }
    $null = Assert-AllowedReleaseUri -UriString $resolvedBase
    $ManifestUrl = "$resolvedBase/releases/manifest.json"
    $manifestUri = Assert-AllowedReleaseUri -UriString $ManifestUrl
}

[System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12

Write-Host "  [i] Base URL        : $resolvedBase" -ForegroundColor Gray
Write-Host "  [i] Fetching manifest: $ManifestUrl" -ForegroundColor Cyan
$manifestRaw = Invoke-RestMethod -Uri $ManifestUrl -Method Get -TimeoutSec 15 -ErrorAction Stop
$manifest = if ($manifestRaw -is [string]) {
    $manifestRaw.TrimStart([char]0xFEFF) | ConvertFrom-Json
} else {
    $manifestRaw
}

if ($null -eq $manifest -or
    $null -eq $manifest.PSObject.Properties['version'] -or [string]::IsNullOrWhiteSpace($manifest.version) -or
    $null -eq $manifest.PSObject.Properties['sha256'] -or [string]::IsNullOrWhiteSpace($manifest.sha256)) {
    throw 'Invalid release manifest: missing version or sha256.'
}

$hasDownloadPath = ($null -ne $manifest.PSObject.Properties['downloadPath'] -and -not [string]::IsNullOrWhiteSpace($manifest.downloadPath))
$hasDownloadUrl = ($null -ne $manifest.PSObject.Properties['downloadUrl'] -and -not [string]::IsNullOrWhiteSpace($manifest.downloadUrl))
$hasFileName = ($null -ne $manifest.PSObject.Properties['fileName'] -and -not [string]::IsNullOrWhiteSpace($manifest.fileName))

$relativePath = $null
if ($hasDownloadPath) {
    $relativePath = [string]$manifest.downloadPath
} elseif ($hasDownloadUrl -and ([string]$manifest.downloadUrl).StartsWith('/')) {
    $relativePath = [string]$manifest.downloadUrl
} elseif ($hasFileName) {
    $relativePath = "/releases/$([string]$manifest.fileName)"
}

if (($explicitBaseProvided -or $manifestUri.IsLoopback -or -not $hasDownloadUrl -or ([string]$manifest.downloadUrl).StartsWith('/')) -and -not [string]::IsNullOrWhiteSpace($relativePath)) {
    $packageUrl = "$resolvedBase/$($relativePath.TrimStart('/'))"
} elseif ($hasDownloadUrl) {
    $packageUrl = [string]$manifest.downloadUrl
} else {
    throw 'Invalid release manifest: unable to resolve release package URL.'
}

$null = Assert-AllowedReleaseUri -UriString $packageUrl

$expectedHash = ([string]$manifest.sha256).Trim().ToUpperInvariant()
if ($expectedHash -notmatch '^[A-F0-9]{64}$') {
    throw "Invalid SHA-256 format in manifest: $expectedHash"
}

Write-Host "  [i] Release Version : v$($manifest.version)" -ForegroundColor White
Write-Host "  [i] Package URL     : $packageUrl" -ForegroundColor Gray
Write-Host "  [i] Expected SHA256 : $expectedHash" -ForegroundColor Gray

$stageRoot = Join-Path -Path $env:TEMP -ChildPath ("VivaSystemTools-Launch-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -Path $stageRoot -ItemType Directory -Force | Out-Null
$zipPath = Join-Path -Path $stageRoot -ChildPath 'VivaSystemTools.zip'

try {
    Write-Host '  [i] Downloading official release archive...' -ForegroundColor Cyan
    Invoke-WebRequest -Uri $packageUrl -OutFile $zipPath -UseBasicParsing -TimeoutSec 45 -ErrorAction Stop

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

    $policyStatus = Get-VivaExecutionPolicyStatus
    Write-Host "  [i] ExecutionPolicy : $($policyStatus.Effective)" -ForegroundColor Gray

    if ($policyStatus.GroupPolicyBlocked) {
        Write-Host ''
        Write-Host "  [X] Blocked by organizational Group Policy: $($policyStatus.GroupPolicyScope)." -ForegroundColor Red
        Write-Host '  [-] VivaSystem Tools respects Group Policy and will not override it.' -ForegroundColor Yellow
        Write-Host '  [-] Contact your IT administrator for a signed or approved deployment.' -ForegroundColor Yellow
        Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
        return
    }

    Write-Host ''
    if (-not $policyStatus.InProcessPermitted) {
        Write-Host "  [!] Effective PowerShell execution policy '$($policyStatus.Effective)' restricts local scripts." -ForegroundColor Yellow
        Write-Host '  [i] After confirmation, VivaSystem Tools will launch using a temporary process-scoped' -ForegroundColor Cyan
        Write-Host '      session (-ExecutionPolicy Bypass) without changing system or user policies.' -ForegroundColor Cyan
    }
    Write-Host '  [!] Confirmation required before extracting and running VivaSystem Tools.' -ForegroundColor Yellow
    $answer = Read-Host '  Proceed to extract and launch VivaSystem Tools? [y/N]'
    if ($null -eq $answer -or $answer.Trim() -notmatch '^(y|yes)$') {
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
        if ($null -ne $elevPrompt -and $elevPrompt.Trim() -match '^(y|yes)$') {
            Start-Process -FilePath 'powershell.exe' -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$entryPs1`"" -Verb RunAs
            return
        }
    }

    if ($policyStatus.InProcessPermitted) {
        $hasMotw = $null -ne (Get-Item -LiteralPath $entryPs1 -Stream 'Zone.Identifier' -ErrorAction SilentlyContinue)
        if ($policyStatus.Effective -eq 'RemoteSigned' -and $hasMotw) {
            Write-Host '  [i] Extracted script carries Zone.Identifier under RemoteSigned; launching process-scoped session...' -ForegroundColor Cyan
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $entryPs1
        } else {
            & $entryPs1
        }
    } else {
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $entryPs1
    }
} finally {
    if (-not $Elevate -and (Test-Path -LiteralPath $stageRoot)) {
        Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
