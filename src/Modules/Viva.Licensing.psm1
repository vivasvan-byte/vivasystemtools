#requires -Version 5.1
Set-StrictMode -Version Latest

$script:WindowsAppId = '55c92734-d682-4d71-983e-d6ec3f16059f'
$script:OfficeAppId  = '0ff1ce15-a989-479d-af46-f275c6370663'

$script:VivaSppSnapshotCache      = $null
$script:VivaWindowsLicenseCache   = $null
$script:VivaOfficeInfoCache       = $null
$script:VivaOfficeLicenseCache    = $null
$script:VivaDigitalLicenseCache   = $null

function Clear-VivaLicensingCache {
    <#
    .SYNOPSIS
        Clears cached Windows and Office licensing snapshots for the current session.
    #>
    [CmdletBinding()]
    param()

    $script:VivaSppSnapshotCache    = $null
    $script:VivaWindowsLicenseCache = $null
    $script:VivaOfficeInfoCache     = $null
    $script:VivaOfficeLicenseCache  = $null
    $script:VivaDigitalLicenseCache = $null
}

function Get-VivaSppSnapshot {
    <#
    .SYNOPSIS
        Queries SoftwareLicensingProduct (keyed entries) and SoftwareLicensingService once per session with timeout.
    #>
    [CmdletBinding()]
    param(
        [switch]$Refresh
    )

    if (-not $Refresh -and $null -ne $script:VivaSppSnapshotCache) {
        return $script:VivaSppSnapshotCache
    }

    $products = @()
    $service = $null
    $cimUnavailable = $false
    $props = @('ApplicationID', 'Name', 'Description', 'LicenseStatus', 'PartialProductKey', 'ProductKeyChannel', 'GracePeriodRemaining', 'KeyManagementServiceMachine', 'KeyManagementServicePort', 'LicenseFamily')

    try {
        $products = @(Get-CimInstance -ClassName SoftwareLicensingProduct -Filter 'PartialProductKey IS NOT NULL' -Property $props -OperationTimeoutSec 4 -ErrorAction Stop)
        $service = Get-CimInstance -ClassName SoftwareLicensingService -Property @('KeyManagementServiceMachine', 'KeyManagementServicePort', 'OA3xOriginalProductKey') -OperationTimeoutSec 4 -ErrorAction SilentlyContinue
        if (@($products | Where-Object { $_.ApplicationID -eq $script:WindowsAppId }).Count -eq 0) {
            $fallbackWin = Get-CimInstance -ClassName SoftwareLicensingProduct -Filter "ApplicationID='$($script:WindowsAppId)'" -Property $props -OperationTimeoutSec 4 -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($null -ne $fallbackWin) {
                $products += $fallbackWin
            }
        }
    } catch {
        $cimUnavailable = $true
        $products = @()
        $service = $null
    }

    $script:VivaSppSnapshotCache = [PSCustomObject]@{
        Products       = $products
        Service        = $service
        CimUnavailable = $cimUnavailable
    }
    return $script:VivaSppSnapshotCache
}

function ConvertFrom-VivaLicenseStatusCode {
    <#
    .SYNOPSIS
        Translates Microsoft SoftwareLicensingProduct LicenseStatus numeric codes into readable text.
    #>
    [CmdletBinding()]
    param(
        [int]$StatusCode
    )

    switch ($StatusCode) {
        0 { return 'Unlicensed' }
        1 { return 'Licensed' }
        2 { return 'Initial Grace Period (OOB)' }
        3 { return 'Additional Grace Period (OOT)' }
        4 { return 'Non-Genuine Grace Period' }
        5 { return 'Notification' }
        6 { return 'Extended Grace Period' }
        default { return "Unknown ($StatusCode)" }
    }
}

function Get-VivaWindowsLicenseStatus {
    <#
    .SYNOPSIS
        Queries local Windows licensing status via cached SoftwareLicensingProduct snapshot.
    #>
    [CmdletBinding()]
    param(
        [switch]$Refresh
    )

    if (-not $Refresh -and $null -ne $script:VivaWindowsLicenseCache) {
        return $script:VivaWindowsLicenseCache
    }

    $snapshot = Get-VivaSppSnapshot -Refresh:$Refresh
    $products = @($snapshot.Products | Where-Object { $_.ApplicationID -eq $script:WindowsAppId })
    $service = $snapshot.Service
    $cimUnavailable = $snapshot.CimUnavailable

    $items = @()
    foreach ($p in $products) {
        $statusText = ConvertFrom-VivaLicenseStatusCode -StatusCode ([int]$p.LicenseStatus)
        $kmsMachine = if ($null -ne $service -and -not [string]::IsNullOrWhiteSpace($service.KeyManagementServiceMachine)) {
            $port = if ($service.KeyManagementServicePort) { $service.KeyManagementServicePort } else { 1688 }
            "$($service.KeyManagementServiceMachine):$port"
        } elseif (-not [string]::IsNullOrWhiteSpace($p.KeyManagementServiceMachine)) {
            $port = if ($p.KeyManagementServicePort) { $p.KeyManagementServicePort } else { 1688 }
            "$($p.KeyManagementServiceMachine):$port"
        } else {
            'Not Configured'
        }

        $items += [PSCustomObject]@{
            Name                = [string]$p.Name
            Description         = [string]$p.Description
            LicenseStatusCode   = [int]$p.LicenseStatus
            LicenseStatusText   = $statusText
            IsLicensed          = ([int]$p.LicenseStatus -eq 1)
            PartialProductKey   = if ([string]::IsNullOrWhiteSpace($p.PartialProductKey)) { 'None' } else { [string]$p.PartialProductKey }
            ProductKeyChannel   = if ([string]::IsNullOrWhiteSpace($p.ProductKeyChannel)) { 'Unknown' } else { [string]$p.ProductKeyChannel }
            GracePeriodMinutes  = [int]$p.GracePeriodRemaining
            KmsServer           = $kmsMachine
            LicenseFamily       = [string]$p.LicenseFamily
        }
    }

    $primary = $items | Where-Object { $_.IsLicensed } | Select-Object -First 1
    if ($null -eq $primary) {
        $primary = $items | Select-Object -First 1
    }

    $result = [PSCustomObject]@{
        Primary        = $primary
        Products       = $items
        IsLicensed     = ($null -ne $primary -and $primary.IsLicensed)
        CimUnavailable = $cimUnavailable
        Summary        = if ($cimUnavailable) { 'Licensing CIM query unavailable in current session' } elseif ($null -ne $primary) { "$($primary.LicenseStatusText) ($($primary.ProductKeyChannel))" } else { 'No Windows license entry found' }
    }
    $script:VivaWindowsLicenseCache = $result
    return $result
}

function Resolve-VivaDigitalLicenseAssessment {
    <#
    .SYNOPSIS
        Evaluates digital license entitlement from licensing channel, activation state, and OA3x firmware key presence.
    #>
    [CmdletBinding()]
    param(
        [bool]$IsLicensed,
        [string]$Channel = 'Unknown',
        [bool]$Oa3Present = $false,
        [string]$LicenseStatusText = 'Unknown'
    )

    $digitalDetected = $false
    $entitlementState = 'Not Detected'
    $basis = 'No confirmed digital license or firmware OA3x entitlement detected.'

    if ($IsLicensed -and $Channel -eq 'OEM:DM') {
        $digitalDetected = $true
        $entitlementState = 'Confirmed (OEM:DM Firmware Digital License)'
        $basis = 'Licensed via OEM:DM channel (firmware-embedded digital entitlement).'
    } elseif ($Oa3Present -and $IsLicensed) {
        $digitalDetected = $true
        $entitlementState = 'Confirmed (OA3x Firmware + Licensed)'
        $basis = 'Firmware-embedded OA3x key present and Windows is licensed.'
    } elseif ($IsLicensed -and $Channel -eq 'OEM:NONSLP') {
        $entitlementState = 'OEM Non-SLP Product Key'
        $basis = 'Licensed via OEM:NONSLP product key channel (not confirmed as a digital entitlement).'
    } elseif ($IsLicensed -and $Channel -eq 'Retail') {
        $entitlementState = 'Unconfirmed (Retail Channel)'
        $basis = 'Licensed via Retail channel. Retail activation alone does not confirm digital entitlement (may be a Retail product key or a digital license); verify in Settings > System > Activation.'
    } elseif ($Oa3Present) {
        $entitlementState = 'Firmware Key Present (Not Licensed)'
        $basis = 'Firmware-embedded OA3x key detected in UEFI/ACPI MSDM table, though current OS status is not Licensed.'
    } elseif ($IsLicensed -and $Channel -match 'Volume') {
        $entitlementState = 'Organizational Volume License'
        $basis = "Licensed via organizational Volume channel ($Channel), not a consumer digital license."
    }

    return [PSCustomObject]@{
        DigitalLicenseDetected   = $digitalDetected
        EntitlementState         = $entitlementState
        EmbeddedFirmwareKeyFound = $Oa3Present
        Channel                  = $Channel
        LicenseStatus            = $LicenseStatusText
        Basis                    = $basis
    }
}

function Get-VivaDigitalLicenseStatus {
    <#
    .SYNOPSIS
        Detects Windows digital license indicators and firmware-embedded OA3x product key presence.
    #>
    [CmdletBinding()]
    param(
        [switch]$Refresh
    )

    if (-not $Refresh -and $null -ne $script:VivaDigitalLicenseCache) {
        return $script:VivaDigitalLicenseCache
    }

    $winLic = Get-VivaWindowsLicenseStatus -Refresh:$Refresh
    $snapshot = Get-VivaSppSnapshot
    $service = $snapshot.Service

    $oa3Present = $false
    if ($null -ne $service -and -not [string]::IsNullOrWhiteSpace($service.OA3xOriginalProductKey)) {
        $oa3Present = $true
    }

    $primary = $winLic.Primary
    $channel = if ($null -ne $primary) { $primary.ProductKeyChannel } else { 'Unknown' }
    $isLicensed = ($null -ne $primary -and $primary.IsLicensed)
    $licenseText = if ($null -ne $primary) { $primary.LicenseStatusText } else { 'Unknown' }

    $result = Resolve-VivaDigitalLicenseAssessment -IsLicensed $isLicensed -Channel $channel -Oa3Present $oa3Present -LicenseStatusText $licenseText
    $script:VivaDigitalLicenseCache = $result
    return $result
}

function Get-VivaOfficeInfo {
    <#
    .SYNOPSIS
        Detects local Microsoft Office installations (Click-to-Run and MSI) and ospp.vbs path.
    #>
    [CmdletBinding()]
    param(
        [switch]$Refresh
    )

    if (-not $Refresh -and $null -ne $script:VivaOfficeInfoCache) {
        return $script:VivaOfficeInfoCache
    }

    $c2rSubKeys = @(
        @{ Path = 'SOFTWARE\Microsoft\Office\ClickToRun\Configuration'; Platform = $null },
        @{ Path = 'SOFTWARE\WOW6432Node\Microsoft\Office\ClickToRun\Configuration'; Platform = 'x86' }
    )

    $installType = 'Not Detected'
    $releaseIds = @()
    $version = 'N/A'
    $platform = 'N/A'
    $installed = $false

    foreach ($entry in $c2rSubKeys) {
        $regKey = $null
        try {
            $regKey = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($entry.Path)
            if ($null -ne $regKey) {
                $relRaw = $regKey.GetValue('ProductReleaseIds')
                if (-not [string]::IsNullOrWhiteSpace($relRaw)) {
                    $installed = $true
                    $installType = 'Click-to-Run'
                    $releaseIds = @([string]$relRaw -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                    $vReport = $regKey.GetValue('VersionToReport')
                    $cReport = $regKey.GetValue('ClientVersionToReport')
                    if (-not [string]::IsNullOrWhiteSpace($vReport)) {
                        $version = [string]$vReport
                    } elseif (-not [string]::IsNullOrWhiteSpace($cReport)) {
                        $version = [string]$cReport
                    }
                    $platVal = $regKey.GetValue('Platform')
                    if (-not [string]::IsNullOrWhiteSpace($platVal)) {
                        $platform = [string]$platVal
                    } elseif ($null -ne $entry.Platform) {
                        $platform = $entry.Platform
                    }
                    break
                }
            }
        } catch {
            # Ignore inaccessible registry keys
        } finally {
            if ($null -ne $regKey) { $regKey.Dispose() }
        }
    }

    if (-not $installed) {
        foreach ($ver in @('16.0', '15.0', '14.0')) {
            foreach ($sub in @(
                @{ Path = "SOFTWARE\Microsoft\Office\$ver\Common\InstallRoot"; Arch = 'x64' },
                @{ Path = "SOFTWARE\WOW6432Node\Microsoft\Office\$ver\Common\InstallRoot"; Arch = 'x86' }
            )) {
                $regKey = $null
                try {
                    $regKey = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($sub.Path)
                    if ($null -ne $regKey) {
                        $pathVal = $regKey.GetValue('Path')
                        if (-not [string]::IsNullOrWhiteSpace($pathVal)) {
                            $installed = $true
                            $installType = "MSI (Office $ver)"
                            $version = $ver
                            $platform = $sub.Arch
                            break
                        }
                    }
                } catch {
                    # Ignore inaccessible registry keys
                } finally {
                    if ($null -ne $regKey) { $regKey.Dispose() }
                }
            }
            if ($installed) { break }
        }
    }

    $candidateOspp = @(
        (Join-Path -Path $env:ProgramFiles -ChildPath 'Microsoft Office\Office16\ospp.vbs'),
        (Join-Path -Path $env:ProgramFiles -ChildPath 'Microsoft Office\Office15\ospp.vbs'),
        (Join-Path -Path ${env:ProgramFiles(x86)} -ChildPath 'Microsoft Office\Office16\ospp.vbs'),
        (Join-Path -Path ${env:ProgramFiles(x86)} -ChildPath 'Microsoft Office\Office15\ospp.vbs')
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }

    $osppPath = $null
    foreach ($candidate in $candidateOspp) {
        if ([System.IO.File]::Exists($candidate)) {
            $osppPath = $candidate
            $installed = $true
            break
        }
    }

    $officeInfoResult = [PSCustomObject]@{
        Installed         = $installed
        InstallType       = $installType
        ProductReleaseIds = $releaseIds
        Version           = $version
        Platform          = $platform
        OsppPath          = $osppPath
    }
    $script:VivaOfficeInfoCache = $officeInfoResult
    return $officeInfoResult
}

function Get-VivaOfficeLicenseStatus {
    <#
    .SYNOPSIS
        Checks local Microsoft Office licensing status via cached SoftwareLicensingProduct snapshot.
    #>
    [CmdletBinding()]
    param(
        [switch]$Refresh
    )

    if (-not $Refresh -and $null -ne $script:VivaOfficeLicenseCache) {
        return $script:VivaOfficeLicenseCache
    }

    $officeInfo = Get-VivaOfficeInfo -Refresh:$Refresh
    $products = @()
    if ($officeInfo.Installed -or $null -ne $script:VivaSppSnapshotCache) {
        $snapshot = Get-VivaSppSnapshot -Refresh:$Refresh
        $products = @($snapshot.Products | Where-Object { $_.ApplicationID -eq $script:OfficeAppId -and -not [string]::IsNullOrWhiteSpace($_.PartialProductKey) })
    }

    $items = @()
    foreach ($p in $products) {
        $items += [PSCustomObject]@{
            Name               = [string]$p.Name
            Description        = [string]$p.Description
            LicenseStatusCode  = [int]$p.LicenseStatus
            LicenseStatusText  = ConvertFrom-VivaLicenseStatusCode -StatusCode ([int]$p.LicenseStatus)
            IsLicensed         = ([int]$p.LicenseStatus -eq 1)
            PartialProductKey  = [string]$p.PartialProductKey
            ProductKeyChannel  = if ([string]::IsNullOrWhiteSpace($p.ProductKeyChannel)) { 'Unknown' } else { [string]$p.ProductKeyChannel }
            GracePeriodMinutes = [int]$p.GracePeriodRemaining
        }
    }

    $licensedCount = @($items | Where-Object { $_.IsLicensed }).Count
    $summary = if (-not $officeInfo.Installed -and $items.Count -eq 0) {
        'Not Installed'
    } elseif ($licensedCount -gt 0) {
        "Installed ($($officeInfo.InstallType)) - Licensed"
    } elseif ($items.Count -gt 0) {
        "Installed ($($officeInfo.InstallType)) - $($items[0].LicenseStatusText)"
    } else {
        "Installed ($($officeInfo.InstallType)) - Subscription / No local SPP key"
    }

    $officeResult = [PSCustomObject]@{
        OfficeInfo    = $officeInfo
        Products      = $items
        IsLicensed    = ($licensedCount -gt 0)
        Summary       = $summary
    }
    $script:VivaOfficeLicenseCache = $officeResult
    return $officeResult
}

function Install-VivaGenuineProductKey {
    <#
    .SYNOPSIS
        Installs a genuine 25-character Microsoft product key for Windows or Office using official slmgr.vbs / ospp.vbs.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ProductKey,

        [ValidateSet('Windows', 'Office')]
        [string]$Target = 'Windows',

        [switch]$ActivateAfterInstall,

        [switch]$Force
    )

    $validation = Test-VivaProductKeyFormat -ProductKey $ProductKey
    if (-not $validation.IsValid) {
        Write-VivaStatus -Message $validation.Reason -Type Error -Category 'Licensing'
        return [PSCustomObject]@{ Success = $false; Message = $validation.Reason; Output = @() }
    }

    if (-not $validation.IsStrictMicrosoftCharset) {
        Write-VivaStatus -Message $validation.Reason -Type Warning -Category 'Licensing'
    }

    if (-not (Test-VivaIsAdmin)) {
        Write-VivaStatus -Message 'Administrator privileges are required to install a product key.' -Type Error -Category 'Licensing'
        return [PSCustomObject]@{ Success = $false; Message = 'Administrator privileges required.'; Output = @() }
    }

    $masked = Protect-VivaSensitiveText -Text $validation.NormalizedKey
    $confirmed = Confirm-VivaAction -Prompt "Install genuine $Target product key ($masked)?" -Force:$Force
    if (-not $confirmed) {
        Write-VivaStatus -Message 'Product key installation cancelled by user.' -Type Warning -Category 'Licensing'
        return [PSCustomObject]@{ Success = $false; Message = 'Cancelled by user.'; Output = @() }
    }

    if ($Target -eq 'Windows') {
        $scriptPath = Join-Path -Path $env:WINDIR -ChildPath 'System32\slmgr.vbs'
        $scriptArgs = @('//nologo', $scriptPath, '/ipk', $validation.NormalizedKey)
    } else {
        $office = Get-VivaOfficeInfo
        if ([string]::IsNullOrWhiteSpace($office.OsppPath)) {
            $msg = 'Office ospp.vbs script not found. Ensure Microsoft Office (Volume/MSI/C2R with OSPP) is installed.'
            Write-VivaStatus -Message $msg -Type Error -Category 'Licensing'
            return [PSCustomObject]@{ Success = $false; Message = $msg; Output = @() }
        }
        $scriptArgs = @('//nologo', $office.OsppPath, "/inpkey:$($validation.NormalizedKey)")
    }

    if (-not $PSCmdlet.ShouldProcess("$Target ($masked)", 'Install genuine product key')) {
        return [PSCustomObject]@{ Success = $true; Message = 'WhatIf: key installation skipped.'; Output = @() }
    }

    Write-VivaLog -Message "Installing $Target product key ($masked) via official Microsoft licensing script." -Level 'INFO' -Category 'Licensing'
    $output = @(& cscript.exe @scriptArgs 2>&1 | ForEach-Object { [string]$_ })
    $exitCode = $LASTEXITCODE

    if ($exitCode -ne 0) {
        $errMsg = "Product key installation returned exit code $exitCode."
        Write-VivaStatus -Message $errMsg -Type Error -Category 'Licensing'
        return [PSCustomObject]@{ Success = $false; Message = $errMsg; Output = $output }
    }

    Clear-VivaLicensingCache
    Write-VivaStatus -Message "$Target product key ($masked) installed successfully." -Type Success -Category 'Licensing'

    if ($ActivateAfterInstall) {
        $actResult = Invoke-VivaOnlineActivation -Target $Target -Force:$Force
        return [PSCustomObject]@{
            Success = $actResult.Success
            Message = "$($Target) key installed. $($actResult.Message)"
            Output  = @($output + $actResult.Output)
        }
    }

    return [PSCustomObject]@{ Success = $true; Message = "$Target product key installed."; Output = $output }
}

function Invoke-VivaOnlineActivation {
    <#
    .SYNOPSIS
        Triggers official online genuine activation via slmgr.vbs /ato or ospp.vbs /act.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [ValidateSet('Windows', 'Office')]
        [string]$Target = 'Windows',

        [switch]$Force
    )

    if (-not (Test-VivaIsAdmin)) {
        Write-VivaStatus -Message 'Administrator privileges are required to activate.' -Type Error -Category 'Licensing'
        return [PSCustomObject]@{ Success = $false; Message = 'Administrator privileges required.'; Output = @() }
    }

    $confirmed = Confirm-VivaAction -Prompt "Trigger official online activation for $Target?" -Force:$Force
    if (-not $confirmed) {
        return [PSCustomObject]@{ Success = $false; Message = 'Cancelled by user.'; Output = @() }
    }

    if ($Target -eq 'Windows') {
        $scriptArgs = @('//nologo', (Join-Path -Path $env:WINDIR -ChildPath 'System32\slmgr.vbs'), '/ato')
    } else {
        $office = Get-VivaOfficeInfo
        if ([string]::IsNullOrWhiteSpace($office.OsppPath)) {
            return [PSCustomObject]@{ Success = $false; Message = 'Office ospp.vbs not found.'; Output = @() }
        }
        $scriptArgs = @('//nologo', $office.OsppPath, '/act')
    }

    if (-not $PSCmdlet.ShouldProcess($Target, 'Invoke official Microsoft online activation')) {
        return [PSCustomObject]@{ Success = $true; Message = 'WhatIf: activation skipped.'; Output = @() }
    }

    Write-VivaStatus -Message "Contacting Microsoft activation service for $Target..." -Type Info -Category 'Licensing'
    $output = @(& cscript.exe @scriptArgs 2>&1 | ForEach-Object { [string]$_ })
    $exitCode = $LASTEXITCODE
    $joined = ($output -join ' ')

    $ok = ($exitCode -eq 0 -and ($joined -match 'successfully' -or $joined -notmatch 'Error'))
    Clear-VivaLicensingCache
    Write-VivaStatus -Message $(if ($ok) { "$Target activation command completed." } else { "$Target activation reported issues (Exit Code: $exitCode)." }) -Type $(if ($ok) { 'Success' } else { 'Warning' }) -Category 'Licensing'

    return [PSCustomObject]@{
        Success  = $ok
        ExitCode = $exitCode
        Message  = ($output | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }) -join ' | '
        Output   = $output
    }
}

function Test-VivaKmsConnection {
    <#
    .SYNOPSIS
        Tests TCP reachability to an authorized organizational KMS host (default port 1688).
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$KmsHost,

        [int]$Port = 1688,

        [int]$TimeoutMs = 3000
    )

    $validation = Test-VivaKmsHostFormat -KmsHost $KmsHost -Port $Port
    if (-not $validation.IsValid) {
        return [PSCustomObject]@{
            Reachable = $false
            Host      = $KmsHost
            Port      = $Port
            Message   = $validation.Reason
        }
    }

    $reachable = $false
    $msg = ''
    try {
        $client = New-Object System.Net.Sockets.TcpClient
        $async = $client.BeginConnect($validation.Host, $validation.Port, $null, $null)
        $waited = $async.AsyncWaitHandle.WaitOne($TimeoutMs, $false)
        if ($waited -and $client.Connected) {
            $client.EndConnect($async)
            $reachable = $true
            $msg = "TCP connection to $($validation.Host):$($validation.Port) succeeded."
        } else {
            $msg = "Timed out connecting to $($validation.Host):$($validation.Port)."
        }
        $client.Close()
    } catch {
        $msg = "Connection failed to $($validation.Host):$($validation.Port): $($_.Exception.Message)"
    }

    return [PSCustomObject]@{
        Reachable = $reachable
        Host      = $validation.Host
        Port      = $validation.Port
        Message   = $msg
    }
}

function Set-VivaKmsServer {
    <#
    .SYNOPSIS
        Configures an official organizational KMS host for Windows or Office volume licensing.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [string]$KmsHost,

        [int]$Port = 1688,

        [ValidateSet('Windows', 'Office')]
        [string]$Target = 'Windows',

        [switch]$ActivateNow,

        [switch]$Force
    )

    $validation = Test-VivaKmsHostFormat -KmsHost $KmsHost -Port $Port
    if (-not $validation.IsValid) {
        Write-VivaStatus -Message $validation.Reason -Type Error -Category 'KMS'
        return [PSCustomObject]@{ Success = $false; Message = $validation.Reason }
    }

    if (-not (Test-VivaIsAdmin)) {
        Write-VivaStatus -Message 'Administrator privileges are required to configure KMS.' -Type Error -Category 'KMS'
        return [PSCustomObject]@{ Success = $false; Message = 'Administrator privileges required.' }
    }

    $confirmed = Confirm-VivaAction -Prompt "Configure authorized organizational KMS host '$($validation.Host):$($validation.Port)' for $Target?" -Force:$Force
    if (-not $confirmed) {
        return [PSCustomObject]@{ Success = $false; Message = 'Cancelled by user.' }
    }

    if (-not $PSCmdlet.ShouldProcess("$($validation.Host):$($validation.Port)", "Configure $Target KMS host")) {
        return [PSCustomObject]@{ Success = $true; Message = 'WhatIf: KMS configuration skipped.' }
    }

    if ($Target -eq 'Windows') {
        $slmgr = Join-Path -Path $env:WINDIR -ChildPath 'System32\slmgr.vbs'
        $out = @(& cscript.exe //nologo $slmgr /skms "$($validation.Host):$($validation.Port)" 2>&1)
        $code = $LASTEXITCODE
    } else {
        $office = Get-VivaOfficeInfo
        if ([string]::IsNullOrWhiteSpace($office.OsppPath)) {
            return [PSCustomObject]@{ Success = $false; Message = 'Office ospp.vbs not found.' }
        }
        $out1 = @(& cscript.exe //nologo $office.OsppPath "/sethst:$($validation.Host)" 2>&1)
        $out2 = @(& cscript.exe //nologo $office.OsppPath "/setprt:$($validation.Port)" 2>&1)
        $out = $out1 + $out2
        $code = $LASTEXITCODE
    }

    if ($code -ne 0) {
        Write-VivaStatus -Message "KMS host configuration returned exit code $code." -Type Error -Category 'KMS'
        return [PSCustomObject]@{ Success = $false; Message = ($out -join ' | ') }
    }

    Clear-VivaLicensingCache
    Write-VivaStatus -Message "Configured $Target KMS host: $($validation.Host):$($validation.Port)." -Type Success -Category 'KMS'

    if ($ActivateNow) {
        return (Invoke-VivaOnlineActivation -Target $Target -Force:$Force)
    }

    return [PSCustomObject]@{ Success = $true; Message = "KMS host set to $($validation.Host):$($validation.Port)." }
}

function Clear-VivaKmsServer {
    <#
    .SYNOPSIS
        Clears configured KMS host settings for recovery back to default discovery.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [ValidateSet('Windows', 'Office')]
        [string]$Target = 'Windows',

        [switch]$Force
    )

    if (-not (Test-VivaIsAdmin)) {
        Write-VivaStatus -Message 'Administrator privileges are required to clear KMS settings.' -Type Error -Category 'KMS'
        return [PSCustomObject]@{ Success = $false; Message = 'Administrator privileges required.' }
    }

    $confirmed = Confirm-VivaAction -Prompt "Clear configured KMS host for $Target (recovery to default)?" -Force:$Force
    if (-not $confirmed) {
        return [PSCustomObject]@{ Success = $false; Message = 'Cancelled by user.' }
    }

    if (-not $PSCmdlet.ShouldProcess($Target, 'Clear KMS host configuration')) {
        return [PSCustomObject]@{ Success = $true; Message = 'WhatIf: KMS clear skipped.' }
    }

    if ($Target -eq 'Windows') {
        $slmgr = Join-Path -Path $env:WINDIR -ChildPath 'System32\slmgr.vbs'
        & cscript.exe //nologo $slmgr /ckms | Out-Null
    } else {
        $office = Get-VivaOfficeInfo
        if ([string]::IsNullOrWhiteSpace($office.OsppPath)) {
            return [PSCustomObject]@{ Success = $false; Message = 'Office ospp.vbs not found.' }
        }
        & cscript.exe //nologo $office.OsppPath /remhst | Out-Null
    }

    Clear-VivaLicensingCache
    Write-VivaStatus -Message "Cleared $Target KMS host setting." -Type Success -Category 'KMS'
    return [PSCustomObject]@{ Success = $true; Message = "Cleared $Target KMS host setting." }
}

function Get-VivaActivationErrorInfo {
    <#
    .SYNOPSIS
        Explains common official Microsoft Windows/Office activation error codes and remediation steps.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$ErrorCode
    )

    $normalized = $ErrorCode.Trim().ToUpperInvariant()
    if (-not $normalized.StartsWith('0X')) {
        $normalized = "0X$normalized"
    }

    $catalog = @{
        '0XC004F074' = @{
            Summary     = 'No Key Management Service (KMS) could be contacted.'
            Remediation = 'Verify corporate VPN/network connectivity to your organization KMS host (TCP 1688), or install a genuine Retail/MAK key if not on an organizational volume license.'
        }
        '0XC004C003' = @{
            Summary     = 'The activation server determined the specified product key is blocked or invalid for this edition.'
            Remediation = 'Confirm the product key matches the installed Windows edition (Home vs Pro) and purchase a valid license from Microsoft or an authorized partner.'
        }
        '0XC004F050' = @{
            Summary     = 'The Software Licensing Service reported that the product key is invalid.'
            Remediation = 'Double-check all 25 characters and ensure the key corresponds to the installed Windows/Office version and edition.'
        }
        '0XC004F034' = @{
            Summary     = 'The license could not be found or is invalid.'
            Remediation = 'Ensure internet connectivity to Microsoft activation servers and run official online activation (slmgr /ato) or Settings > Activation > Troubleshoot.'
        }
        '0XC004F025' = @{
            Summary     = 'Access denied: requested action requires elevated privileges.'
            Remediation = 'Re-run VivaSystem Tools as Administrator via UAC elevation.'
        }
        '0X8007007B' = @{
            Summary     = 'DNS name does not exist / syntax error when locating KMS host.'
            Remediation = 'Check DNS suffix or organizational KMS host configuration, or clear stale KMS settings (/ckms) if using a Retail/Digital license.'
        }
        '0X8007232B' = @{
            Summary     = 'DNS name does not exist (_vlmcs._tcp SRV record not found).'
            Remediation = 'Connect to your organization network or specify your authorized KMS server hostname, or install a genuine Retail product key.'
        }
        '0X803F7001' = @{
            Summary     = 'No valid digital license or matching hardware entitlement found.'
            Remediation = 'Sign in with the Microsoft account linked to your digital license, or enter a genuine 25-character product key.'
        }
        '0XC004C008' = @{
            Summary     = 'Activation server determined the product key has exceeded its unlock/activation limit.'
            Remediation = 'Use Microsoft phone activation (slui 4) or contact Microsoft Support to transfer an eligible Retail license.'
        }
    }

    if ($catalog.ContainsKey($normalized)) {
        $entry = $catalog[$normalized]
        return [PSCustomObject]@{
            Code        = $normalized
            Known       = $true
            Summary     = $entry.Summary
            Remediation = $entry.Remediation
        }
    }

    return [PSCustomObject]@{
        Code        = $normalized
        Known       = $false
        Summary     = 'Unrecognized or uncommon licensing error code.'
        Remediation = 'Check local diagnostic logs, verify system time/DNS, and run SFC/DISM or Windows Activation Troubleshooter.'
    }
}

function Invoke-VivaActivationTroubleshoot {
    <#
    .SYNOPSIS
        Diagnoses Software Protection service, time sync, licensing state, and recent licensing events.
    #>
    [CmdletBinding()]
    param(
        [switch]$SkipNetworkCheck
    )

    Write-VivaLog -Message 'Running Windows activation diagnostics.' -Level 'INFO' -Category 'Troubleshoot'

    $servicesToCheck = @('sppsvc', 'LicenseManager', 'w32time')
    $serviceStatus = @()
    foreach ($svcName in $servicesToCheck) {
        $svc = Get-Service -Name $svcName -ErrorAction SilentlyContinue
        $serviceStatus += [PSCustomObject]@{
            Name      = $svcName
            Exists    = ($null -ne $svc)
            Status    = if ($null -ne $svc) { [string]$svc.Status } else { 'Missing' }
            StartType = if ($null -ne $svc) { [string]$svc.StartType } else { 'N/A' }
        }
    }

    $winLicense = Get-VivaWindowsLicenseStatus
    $digital = Get-VivaDigitalLicenseStatus

    $timeSyncStatus = 'Unknown'
    try {
        $w32Out = (& w32tm.exe /query /status 2>&1) -join "`n"
        if ($w32Out -match 'Source:\s*(.+)') {
            $timeSyncStatus = "Source: $($Matches[1].Trim())"
        } else {
            $timeSyncStatus = 'Queried (check local time accuracy)'
        }
    } catch {
        $timeSyncStatus = 'Unable to query w32tm'
    }

    $endpointReachable = $null
    if (-not $SkipNetworkCheck) {
        $netDiag = Invoke-VivaNetworkDiagnostics
        $endpointReachable = $netDiag.ActivationTcpOk
    }

    $recentEvents = @()
    try {
        $since = (Get-Date).AddDays(-7)
        $events = @(Get-WinEvent -FilterHashtable @{ LogName = 'Application'; ProviderName = 'Microsoft-Windows-Security-SPP'; StartTime = $since } -MaxEvents 10 -ErrorAction SilentlyContinue)
        foreach ($ev in $events) {
            if ($ev.LevelDisplayName -in @('Error', 'Warning')) {
                $recentEvents += [PSCustomObject]@{
                    TimeCreated = $ev.TimeCreated
                    Id          = $ev.Id
                    Level       = $ev.LevelDisplayName
                    Message     = (($ev.Message -replace '\s+', ' ').Trim())
                }
            }
        }
    } catch {
        # Event log access may be restricted or empty
    }

    $recommendations = @()
    if (-not $winLicense.IsLicensed) {
        $recommendations += 'Windows is not currently in Licensed state. Verify edition match and run official activation (slmgr /ato) or install a genuine product key.'
    }
    if ($null -ne $winLicense.Primary -and $winLicense.Primary.KmsServer -ne 'Not Configured' -and $winLicense.Primary.ProductKeyChannel -notmatch 'Volume') {
        $recommendations += 'A KMS server is configured alongside a non-Volume channel; consider clearing stale KMS configuration if using a Retail/Digital license.'
    }
    if ($endpointReachable -eq $false) {
        $recommendations += 'Microsoft activation endpoint (activation.sls.microsoft.com:443) could not be reached. Check internet, DNS, firewall, or proxy.'
    }
    if ($recommendations.Count -eq 0) {
        $recommendations += 'No critical activation blockers detected locally.'
    }

    return [PSCustomObject]@{
        Services          = $serviceStatus
        WindowsLicense    = $winLicense
        DigitalLicense    = $digital
        TimeSync          = $timeSyncStatus
        EndpointReachable = $endpointReachable
        RecentSppWarnings = $recentEvents
        Recommendations   = $recommendations
    }
}

Export-ModuleMember -Function @(
    'ConvertFrom-VivaLicenseStatusCode',
    'Clear-VivaLicensingCache',
    'Get-VivaWindowsLicenseStatus',
    'Resolve-VivaDigitalLicenseAssessment',
    'Get-VivaDigitalLicenseStatus',
    'Get-VivaOfficeInfo',
    'Get-VivaOfficeLicenseStatus',
    'Install-VivaGenuineProductKey',
    'Invoke-VivaOnlineActivation',
    'Test-VivaKmsConnection',
    'Set-VivaKmsServer',
    'Clear-VivaKmsServer',
    'Get-VivaActivationErrorInfo',
    'Invoke-VivaActivationTroubleshoot'
)
