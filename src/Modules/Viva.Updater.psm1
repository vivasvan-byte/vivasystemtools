#requires -Version 5.1
Set-StrictMode -Version Latest

function Compare-VivaSemVer {
    <#
    .SYNOPSIS
        Compares two semantic version strings (e.g. 1.0.0 vs 1.2.0). Returns -1, 0, or 1.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$CurrentVersion,

        [Parameter(Mandatory = $true)]
        [string]$LatestVersion
    )

    $curClean = ($CurrentVersion.Trim().TrimStart('v', 'V') -split '-')[0]
    $latClean = ($LatestVersion.Trim().TrimStart('v', 'V') -split '-')[0]

    $curVer = [Version]::Parse($curClean)
    $latVer = [Version]::Parse($latClean)

    return $curVer.CompareTo($latVer)
}

function Test-VivaFileSha256 {
    <#
    .SYNOPSIS
        Verifies a local file against an expected 64-character SHA-256 hex digest.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,

        [Parameter(Mandatory = $true)]
        [string]$ExpectedSha256
    )

    if (-not (Test-Path -LiteralPath $FilePath)) {
        throw "File not found for SHA-256 verification: $FilePath"
    }

    $normalizedExpected = $ExpectedSha256.Trim().ToUpperInvariant()
    if ($normalizedExpected -notmatch '^[A-F0-9]{64}$') {
        return [PSCustomObject]@{
            IsMatch      = $false
            ExpectedHash = $normalizedExpected
            ActualHash   = $null
            Reason       = 'Expected SHA-256 value is not a valid 64-character hex string.'
        }
    }

    $actual = (Get-FileHash -LiteralPath $FilePath -Algorithm SHA256).Hash.ToUpperInvariant()
    $match = ($actual -eq $normalizedExpected)

    return [PSCustomObject]@{
        IsMatch      = $match
        ExpectedHash = $normalizedExpected
        ActualHash   = $actual
        Reason       = if ($match) { 'SHA-256 checksum verified.' } else { 'SHA-256 checksum mismatch!' }
    }
}

function Test-VivaUpdate {
    <#
    .SYNOPSIS
        Checks the configured HTTPS manifest URL for a newer release of VivaSystem Tools.
    #>
    [CmdletBinding()]
    param(
        [string]$ManifestUrl,

        [string]$CurrentVersion
    )

    $config = Get-VivaConfig
    if ([string]::IsNullOrWhiteSpace($ManifestUrl)) {
        $ManifestUrl = [string]$config.urls.manifestUrl
    }
    if ([string]::IsNullOrWhiteSpace($CurrentVersion)) {
        $CurrentVersion = [string]$config.version
    }

    if (-not (Test-VivaAllowedReleaseUrl -Url $ManifestUrl)) {
        $msg = "Update check blocked: manifest URL must use HTTPS (or loopback HTTP for local development): $ManifestUrl"
        Write-VivaLog -Message $msg -Level 'ERROR' -Category 'Updater'
        return [PSCustomObject]@{
            Success         = $false
            UpdateAvailable = $false
            CurrentVersion  = $CurrentVersion
            LatestVersion   = $null
            DownloadUrl     = $null
            Sha256          = $null
            ReleaseNotes    = $null
            Message         = $msg
        }
    }

    try {
        [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
        $manifestRaw = Invoke-RestMethod -Uri $ManifestUrl -Method Get -TimeoutSec 10 -ErrorAction Stop
        $manifest = if ($manifestRaw -is [string]) {
            $manifestRaw.TrimStart([char]0xFEFF) | ConvertFrom-Json
        } else {
            $manifestRaw
        }

        if ($null -eq $manifest -or
            $null -eq $manifest.PSObject.Properties['version'] -or [string]::IsNullOrWhiteSpace($manifest.version) -or
            $null -eq $manifest.PSObject.Properties['sha256'] -or [string]::IsNullOrWhiteSpace($manifest.sha256)) {
            throw 'Remote manifest is missing required fields (version, sha256).'
        }

        $manifestUri = [System.Uri]$ManifestUrl
        $activeOrigin = $manifestUri.GetLeftPart([System.UriPartial]::Authority)
        $resolvedDownloadUrl = [string]$manifest.downloadUrl
        $hasDownloadPath = ($null -ne $manifest.PSObject.Properties['downloadPath'] -and -not [string]::IsNullOrWhiteSpace($manifest.downloadPath))

        if ($manifestUri.IsLoopback -and $hasDownloadPath) {
            $relPath = ([string]$manifest.downloadPath).TrimStart('/')
            $resolvedDownloadUrl = "$activeOrigin/$relPath"
        } elseif ([string]::IsNullOrWhiteSpace($resolvedDownloadUrl) -and $hasDownloadPath) {
            $relPath = ([string]$manifest.downloadPath).TrimStart('/')
            $resolvedDownloadUrl = "$activeOrigin/$relPath"
        } elseif (-not [string]::IsNullOrWhiteSpace($resolvedDownloadUrl) -and $resolvedDownloadUrl.StartsWith('/')) {
            $resolvedDownloadUrl = "$activeOrigin$resolvedDownloadUrl"
        }

        $cmp = Compare-VivaSemVer -CurrentVersion $CurrentVersion -LatestVersion ([string]$manifest.version)
        $hasUpdate = ($cmp -lt 0)

        $msg = if ($hasUpdate) {
            "New version v$($manifest.version) is available (current: v$CurrentVersion)."
        } else {
            "VivaSystem Tools v$CurrentVersion is up to date."
        }

        Write-VivaLog -Message $msg -Level 'INFO' -Category 'Updater'

        return [PSCustomObject]@{
            Success         = $true
            UpdateAvailable = $hasUpdate
            CurrentVersion  = $CurrentVersion
            LatestVersion   = [string]$manifest.version
            DownloadUrl     = $resolvedDownloadUrl
            Sha256          = [string]$manifest.sha256
            ReleaseNotes    = [string]$manifest.releaseNotes
            Message         = $msg
        }
    } catch {
        $errMsg = "Unable to check for updates: $($_.Exception.Message)"
        Write-VivaLog -Message $errMsg -Level 'WARN' -Category 'Updater'
        return [PSCustomObject]@{
            Success         = $false
            UpdateAvailable = $false
            CurrentVersion  = $CurrentVersion
            LatestVersion   = $null
            DownloadUrl     = $null
            Sha256          = $null
            ReleaseNotes    = $null
            Message         = $errMsg
        }
    }
}

function Save-VivaVerifiedRelease {
    <#
    .SYNOPSIS
        Downloads a release package over HTTPS and validates its SHA-256 digest before returning its path.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$DownloadUrl,

        [Parameter(Mandatory = $true)]
        [string]$ExpectedSha256,

        [Parameter(Mandatory = $true)]
        [string]$DestinationPath
    )

    if (-not (Test-VivaAllowedReleaseUrl -Url $DownloadUrl)) {
        throw "Refusing to download from insecure non-loopback URL: $DownloadUrl"
    }

    $destDir = Split-Path -Path $DestinationPath -Parent
    if (-not [string]::IsNullOrWhiteSpace($destDir) -and -not (Test-Path -LiteralPath $destDir)) {
        New-Item -Path $destDir -ItemType Directory -Force | Out-Null
    }

    [System.Net.ServicePointManager]::SecurityProtocol = [System.Net.ServicePointManager]::SecurityProtocol -bor [System.Net.SecurityProtocolType]::Tls12
    $prevProgress = $ProgressPreference
    $ProgressPreference = 'SilentlyContinue'
    try {
        Invoke-WebRequest -Uri $DownloadUrl -OutFile $DestinationPath -UseBasicParsing -TimeoutSec 30 -ErrorAction Stop
    } finally {
        $ProgressPreference = $prevProgress
    }

    $check = Test-VivaFileSha256 -FilePath $DestinationPath -ExpectedSha256 $ExpectedSha256
    if (-not $check.IsMatch) {
        Remove-Item -LiteralPath $DestinationPath -Force -ErrorAction SilentlyContinue
        throw "Integrity verification failed for $DownloadUrl. Expected $($check.ExpectedHash), got $($check.ActualHash)."
    }

    Write-VivaLog -Message "Downloaded and verified release package: $DestinationPath (SHA-256: $($check.ActualHash))" -Level 'SUCCESS' -Category 'Updater'
    return [PSCustomObject]@{
        Verified = $true
        FilePath = $DestinationPath
        Sha256   = $check.ActualHash
    }
}

Export-ModuleMember -Function @(
    'Compare-VivaSemVer',
    'Test-VivaFileSha256',
    'Test-VivaUpdate',
    'Save-VivaVerifiedRelease'
)
