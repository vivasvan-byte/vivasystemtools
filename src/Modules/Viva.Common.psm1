#requires -Version 5.1
Set-StrictMode -Version Latest

$script:VivaLogFilePath = $null
$script:VivaConfigCache = $null

function Get-VivaProjectRoot {
    <#
    .SYNOPSIS
        Returns the root directory of the VivaSystem Tools project.
    #>
    [CmdletBinding()]
    param()

    $moduleDir = $PSScriptRoot
    $srcDir = Split-Path -Path $moduleDir -Parent
    return (Split-Path -Path $srcDir -Parent)
}

function Get-VivaConfig {
    <#
    .SYNOPSIS
        Loads configuration from config/viva-config.json with optional local override.
    #>
    [CmdletBinding()]
    param(
        [switch]$Refresh
    )

    if ($null -ne $script:VivaConfigCache -and -not $Refresh) {
        return $script:VivaConfigCache
    }

    $root = Get-VivaProjectRoot
    $configPath = Join-Path -Path $root -ChildPath 'config\viva-config.json'
    if (-not (Test-Path -LiteralPath $configPath)) {
        throw "Configuration file not found: $configPath"
    }

    $config = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json

    $localConfigPath = Join-Path -Path $root -ChildPath 'config\viva-config.local.json'
    if (Test-Path -LiteralPath $localConfigPath) {
        $localOverride = Get-Content -LiteralPath $localConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json
        if ($null -ne $localOverride.urls) {
            foreach ($prop in $localOverride.urls.PSObject.Properties) {
                $config.urls | Add-Member -NotePropertyName $prop.Name -NotePropertyValue $prop.Value -Force
            }
        }
    }

    $script:VivaConfigCache = $config
    return $config
}

function Get-VivaLogDirectory {
    <#
    .SYNOPSIS
        Resolves the local diagnostic log directory.
    #>
    [CmdletBinding()]
    param(
        [string]$CustomDirectory
    )

    if (-not [string]::IsNullOrWhiteSpace($CustomDirectory)) {
        return $CustomDirectory
    }

    if (-not [string]::IsNullOrWhiteSpace($env:VIVA_LOG_DIR)) {
        return $env:VIVA_LOG_DIR
    }

    if (-not [string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
        return (Join-Path -Path $env:LOCALAPPDATA -ChildPath 'VivasvanByte\VivaSystemTools\logs')
    }

    return (Join-Path -Path (Get-VivaProjectRoot) -ChildPath 'logs')
}

function Initialize-VivaLogging {
    <#
    .SYNOPSIS
        Initializes the local log file and prunes old log files based on retention policy.
    #>
    [CmdletBinding()]
    param(
        [string]$LogDirectory
    )

    $candidates = @()
    if (-not [string]::IsNullOrWhiteSpace($LogDirectory)) {
        $candidates += $LogDirectory
    } else {
        $candidates += (Get-VivaLogDirectory)
        $candidates += (Join-Path -Path (Get-VivaProjectRoot) -ChildPath 'logs')
        if (-not [string]::IsNullOrWhiteSpace($env:TEMP)) {
            $candidates += (Join-Path -Path $env:TEMP -ChildPath 'VivasvanByte\VivaSystemTools\logs')
        }
    }

    $dir = $null
    foreach ($candidate in $candidates) {
        try {
            if (-not [System.IO.Directory]::Exists($candidate)) {
                [System.IO.Directory]::CreateDirectory($candidate) | Out-Null
            }
            $probeFile = [System.IO.Path]::Combine($candidate, '.write_probe')
            [System.IO.File]::WriteAllText($probeFile, 'ok')
            [System.IO.File]::Delete($probeFile)
            $dir = $candidate
            break
        } catch {
            continue
        }
    }

    if ([string]::IsNullOrWhiteSpace($dir)) {
        throw 'Unable to initialize a writable local log directory.'
    }

    $dateStamp = Get-Date -Format 'yyyyMMdd'
    $script:VivaLogFilePath = [System.IO.Path]::Combine($dir, "VivaSystemTools-$dateStamp.log")

    try {
        $config = Get-VivaConfig
        $maxFiles = [int]$config.logging.maxLogFiles
        if ($maxFiles -gt 0) {
            $existingLogs = @([System.IO.Directory]::GetFiles($dir, 'VivaSystemTools-*.log'))
            if ($existingLogs.Count -gt $maxFiles) {
                $existingLogs | ForEach-Object { [System.IO.FileInfo]::new($_) } |
                    Sort-Object -Property LastWriteTime -Descending |
                    Select-Object -Skip $maxFiles |
                    ForEach-Object { [System.IO.File]::Delete($_.FullName) }
            }
        }
    } catch {
        # Retention pruning should never block startup
    }

    return $script:VivaLogFilePath
}

function Protect-VivaSensitiveText {
    <#
    .SYNOPSIS
        Masks 25-character Windows/Office product keys in log messages.
    #>
    [CmdletBinding()]
    param(
        [AllowEmptyString()]
        [string]$Text
    )

    if ([string]::IsNullOrEmpty($Text)) {
        return $Text
    }

    $pattern = '(?<![A-Z0-9])[A-Z0-9]{5}-[A-Z0-9]{5}-[A-Z0-9]{5}-[A-Z0-9]{5}-([A-Z0-9]{5})(?![A-Z0-9])'
    return [System.Text.RegularExpressions.Regex]::Replace(
        $Text,
        $pattern,
        '*****-*****-*****-*****-$1',
        [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
    )
}

function Write-VivaLog {
    <#
    .SYNOPSIS
        Appends a sanitized diagnostic entry to the local log file.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message,

        [ValidateSet('INFO', 'WARN', 'ERROR', 'SUCCESS', 'DEBUG')]
        [string]$Level = 'INFO',

        [string]$Category = 'General',

        [switch]$PassThru
    )

    if ([string]::IsNullOrWhiteSpace($script:VivaLogFilePath)) {
        Initialize-VivaLogging | Out-Null
    }

    $sanitized = Protect-VivaSensitiveText -Text $Message
    $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $entry = "[$timestamp] [$Level] [$Category] $sanitized"

    try {
        Add-Content -LiteralPath $script:VivaLogFilePath -Value $entry -Encoding UTF8 -ErrorAction Stop
    } catch {
        # Do not crash application if log file is locked
    }

    if ($PassThru) {
        return $entry
    }
}

function Write-VivaStatus {
    <#
    .SYNOPSIS
        Writes a color-coded status line to the console and records it to the local log.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Message,

        [ValidateSet('Info', 'Success', 'Warning', 'Error', 'Muted')]
        [string]$Type = 'Info',

        [string]$Category = 'UI',

        [switch]$NoLog
    )

    $prefix = '[i]'
    $color = 'Cyan'
    $logLevel = 'INFO'

    switch ($Type) {
        'Success' { $prefix = '[+]'; $color = 'Green'; $logLevel = 'SUCCESS' }
        'Warning' { $prefix = '[!]'; $color = 'Yellow'; $logLevel = 'WARN' }
        'Error'   { $prefix = '[X]'; $color = 'Red'; $logLevel = 'ERROR' }
        'Muted'   { $prefix = '[-]'; $color = 'DarkGray'; $logLevel = 'INFO' }
        default   { $prefix = '[i]'; $color = 'Cyan'; $logLevel = 'INFO' }
    }

    Write-Host ("  $prefix $Message") -ForegroundColor $color

    if (-not $NoLog) {
        Write-VivaLog -Message $Message -Level $logLevel -Category $Category | Out-Null
    }
}

function Test-VivaIsAdmin {
    <#
    .SYNOPSIS
        Returns $true if the current PowerShell process has Administrator privileges.
    #>
    [CmdletBinding()]
    param()

    $identity = [System.Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object System.Security.Principal.WindowsPrincipal($identity)
    return $principal.IsInRole([System.Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Confirm-VivaAction {
    <#
    .SYNOPSIS
        Prompts the user for explicit Y/N confirmation before sensitive or modifying actions.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$Prompt,

        [switch]$DefaultYes,

        [switch]$Force
    )

    if ($Force) {
        return $true
    }

    $hint = if ($DefaultYes) { '[Y/n]' } else { '[y/N]' }
    $response = Read-Host "  $Prompt $hint"

    if ([string]::IsNullOrWhiteSpace($response)) {
        return [bool]$DefaultYes
    }

    return ($response.Trim() -match '^(y|yes)$')
}

function Request-VivaElevation {
    <#
    .SYNOPSIS
        Requests UAC elevation after explicit user confirmation.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ScriptPath,

        [string[]]$ArgumentList = @(),

        [switch]$Force
    )

    if (Test-VivaIsAdmin) {
        return [PSCustomObject]@{
            Elevated = $true
            Relaunched = $false
            Cancelled = $false
        }
    }

    if (-not (Test-Path -LiteralPath $ScriptPath)) {
        throw "Entry script not found for elevation: $ScriptPath"
    }

    $confirmed = Confirm-VivaAction -Prompt 'Administrator privileges are required. Elevate via UAC prompt now?' -Force:$Force
    if (-not $confirmed) {
        Write-VivaStatus -Message 'Elevation cancelled by user. Continuing in read-only / standard mode.' -Type Warning -Category 'Security'
        return [PSCustomObject]@{
            Elevated = $false
            Relaunched = $false
            Cancelled = $true
        }
    }

    $psArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$ScriptPath`"")
    foreach ($arg in $ArgumentList) {
        if (-not [string]::IsNullOrWhiteSpace($arg)) {
            $psArgs += "`"$arg`""
        }
    }

    Write-VivaLog -Message "Requesting UAC elevation for $ScriptPath" -Level 'INFO' -Category 'Security'
    Start-Process -FilePath 'powershell.exe' -ArgumentList ($psArgs -join ' ') -Verb RunAs | Out-Null

    return [PSCustomObject]@{
        Elevated = $false
        Relaunched = $true
        Cancelled = $false
    }
}

function Test-VivaProductKeyFormat {
    <#
    .SYNOPSIS
        Validates a 25-character Microsoft 5x5 product key format without exposing the key.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$ProductKey
    )

    $normalized = $ProductKey.Trim().ToUpperInvariant()

    # Standard 5x5 alphanumeric format
    if ($normalized -notmatch '^[A-Z0-9]{5}(-[A-Z0-9]{5}){4}$') {
        return [PSCustomObject]@{
            IsValid = $false
            IsStrictMicrosoftCharset = $false
            NormalizedKey = $null
            Reason = 'Product key must match the 25-character XXXXX-XXXXX-XXXXX-XXXXX-XXXXX format.'
        }
    }

    # Official Microsoft product key alphabet excludes A, E, I, L, O, S, U, Z, 0, 1, 5
    $strict = ($normalized -match '^[BCDFGHJKMPQRTVWXY2346789]{5}(-[BCDFGHJKMPQRTVWXY2346789]{5}){4}$')

    return [PSCustomObject]@{
        IsValid = $true
        IsStrictMicrosoftCharset = $strict
        NormalizedKey = $normalized
        Reason = if ($strict) { 'Valid Microsoft product key format.' } else { 'Valid 5x5 format (note: contains characters outside standard Microsoft key charset).' }
    }
}

function Test-VivaKmsHostFormat {
    <#
    .SYNOPSIS
        Validates an organizational KMS host name/IP and TCP port to prevent invalid or unsafe input.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$KmsHost,

        [int]$Port = 1688
    )

    $trimmedHost = $KmsHost.Trim()
    if ([string]::IsNullOrWhiteSpace($trimmedHost)) {
        return [PSCustomObject]@{
            IsValid = $false
            Host = $null
            Port = $Port
            Reason = 'KMS hostname or IP address cannot be empty.'
        }
    }

    if ($Port -lt 1 -or $Port -gt 65535) {
        return [PSCustomObject]@{
            IsValid = $false
            Host = $trimmedHost
            Port = $Port
            Reason = 'KMS port must be between 1 and 65535 (standard default is 1688).'
        }
    }

    # Reject shell metacharacters, spaces, quotes, and schemes
    if ($trimmedHost -match '[\s;&|`$<>\"''/\\]') {
        return [PSCustomObject]@{
            IsValid = $false
            Host = $null
            Port = $Port
            Reason = 'KMS host contains invalid characters.'
        }
    }

    $isIp = $false
    $parsedIp = $null
    if ([System.Net.IPAddress]::TryParse($trimmedHost, [ref]$parsedIp)) {
        $isIp = $true
    }

    $isHostname = ($trimmedHost -match '^(?=.{1,253}$)(?:[a-zA-Z0-9](?:[a-zA-Z0-9\-]{0,61}[a-zA-Z0-9])?\.)*[a-zA-Z0-9](?:[a-zA-Z0-9\-]{0,61}[a-zA-Z0-9])?$')

    if (-not $isIp -and -not $isHostname) {
        return [PSCustomObject]@{
            IsValid = $false
            Host = $null
            Port = $Port
            Reason = 'KMS host must be a valid FQDN, hostname, or IP address.'
        }
    }

    return [PSCustomObject]@{
        IsValid = $true
        Host = $trimmedHost
        Port = $Port
        Reason = 'Valid KMS host specification.'
    }
}

function Test-VivaHttpsUrl {
    <#
    .SYNOPSIS
        Validates that a URL is well-formed and uses HTTPS.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Url
    )

    $uri = $null
    if (-not [System.Uri]::TryCreate($Url, [System.UriKind]::Absolute, [ref]$uri)) {
        return $false
    }

    return ($uri.Scheme -eq [System.Uri]::UriSchemeHttps)
}

function Test-VivaAllowedReleaseUrl {
    <#
    .SYNOPSIS
        Validates that a release/manifest URL uses HTTPS, or HTTP strictly for loopback development addresses.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Url
    )

    $uri = $null
    if (-not [System.Uri]::TryCreate($Url, [System.UriKind]::Absolute, [ref]$uri)) {
        return $false
    }

    if ($uri.Scheme -eq [System.Uri]::UriSchemeHttps) {
        return $true
    }

    if ($uri.Scheme -eq [System.Uri]::UriSchemeHttp -and $uri.IsLoopback) {
        return $true
    }

    return $false
}

function Format-VivaByteSize {
    <#
    .SYNOPSIS
        Formats byte counts into human-readable units.
    #>
    [CmdletBinding()]
    param(
        [double]$Bytes
    )

    if ($Bytes -lt 0) { $Bytes = 0 }
    if ($Bytes -ge 1TB) { return ('{0:N2} TB' -f ($Bytes / 1TB)) }
    if ($Bytes -ge 1GB) { return ('{0:N2} GB' -f ($Bytes / 1GB)) }
    if ($Bytes -ge 1MB) { return ('{0:N2} MB' -f ($Bytes / 1MB)) }
    if ($Bytes -ge 1KB) { return ('{0:N2} KB' -f ($Bytes / 1KB)) }
    return ('{0:N0} B' -f $Bytes)
}

function Export-VivaDiagnosticReport {
    <#
    .SYNOPSIS
        Exports a sanitized local diagnostic bundle (JSON + summary log) for troubleshooting.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object]$DiagnosticData,

        [string]$OutputDirectory
    )

    $logDir = Get-VivaLogDirectory -CustomDirectory $OutputDirectory
    if (-not (Test-Path -LiteralPath $logDir)) {
        New-Item -Path $logDir -ItemType Directory -Force | Out-Null
    }

    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $jsonPath = Join-Path -Path $logDir -ChildPath "VivaDiagnosticReport-$stamp.json"

    $jsonRaw = $DiagnosticData | ConvertTo-Json -Depth 6
    $sanitizedJson = Protect-VivaSensitiveText -Text $jsonRaw
    Set-Content -LiteralPath $jsonPath -Value $sanitizedJson -Encoding UTF8

    Write-VivaLog -Message "Diagnostic report exported to $jsonPath" -Level 'SUCCESS' -Category 'Diagnostics'
    return $jsonPath
}

function Import-VivaModule {
    <#
    .SYNOPSIS
        Lazy-loads a VivaSystem Tools submodule only if not already loaded in the current session.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('Viva.SystemInfo', 'Viva.Licensing', 'Viva.Updater', 'Viva.UI')]
        [string]$ModuleName
    )

    if (-not (Get-Module -Name $ModuleName)) {
        $modulePath = Join-Path -Path $PSScriptRoot -ChildPath "$ModuleName.psm1"
        Import-Module -Name $modulePath -Scope Global -ErrorAction Stop
    }
}

Export-ModuleMember -Function @(
    'Get-VivaProjectRoot',
    'Get-VivaConfig',
    'Get-VivaLogDirectory',
    'Initialize-VivaLogging',
    'Protect-VivaSensitiveText',
    'Write-VivaLog',
    'Write-VivaStatus',
    'Test-VivaIsAdmin',
    'Confirm-VivaAction',
    'Request-VivaElevation',
    'Test-VivaProductKeyFormat',
    'Test-VivaKmsHostFormat',
    'Test-VivaHttpsUrl',
    'Test-VivaAllowedReleaseUrl',
    'Format-VivaByteSize',
    'Export-VivaDiagnosticReport',
    'Import-VivaModule'
)
