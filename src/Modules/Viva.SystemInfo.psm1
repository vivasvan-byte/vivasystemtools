#requires -Version 5.1
Set-StrictMode -Version Latest

$script:VivaOsInfoCache = $null

function Get-VivaOsInfo {
    <#
    .SYNOPSIS
        Detects Windows version, edition, build, UBR, architecture, and support status.
        Uses fast registry/.NET detection by default and caches results during the session.
    #>
    [CmdletBinding()]
    param(
        [switch]$IncludeExtendedCim,
        [switch]$Refresh
    )

    if (-not $Refresh -and $null -ne $script:VivaOsInfoCache) {
        if (-not $IncludeExtendedCim -or $script:VivaOsInfoCache.ExtendedCimLoaded) {
            return $script:VivaOsInfoCache
        }
    }

    $os = $null
    $cs = $null
    $extendedLoaded = $false
    if ($IncludeExtendedCim) {
        try {
            $os = Get-CimInstance -ClassName Win32_OperatingSystem -OperationTimeoutSec 4 -ErrorAction Stop
            $cs = Get-CimInstance -ClassName Win32_ComputerSystem -OperationTimeoutSec 4 -ErrorAction SilentlyContinue
            $extendedLoaded = $true
        } catch {
            $os = $null
        }
    }

    $regKey = $null
    $regProductName = $null
    $regDisplayVersion = $null
    $regReleaseId = $null
    $regEditionId = $null
    $regBuildNumber = $null
    $regUbr = $null
    try {
        $regKey = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey('SOFTWARE\Microsoft\Windows NT\CurrentVersion')
        if ($null -ne $regKey) {
            $regProductName = $regKey.GetValue('ProductName')
            $regDisplayVersion = $regKey.GetValue('DisplayVersion')
            $regReleaseId = $regKey.GetValue('ReleaseId')
            $regEditionId = $regKey.GetValue('EditionID')
            $regBuildNumber = $regKey.GetValue('CurrentBuildNumber')
            $regUbr = $regKey.GetValue('UBR')
        }
    } catch {
        # Fallback below
    } finally {
        if ($null -ne $regKey) { $regKey.Dispose() }
    }

    $buildNumber = 0
    if ($null -ne $os -and -not [string]::IsNullOrWhiteSpace($os.BuildNumber)) {
        [int]::TryParse([string]$os.BuildNumber, [ref]$buildNumber) | Out-Null
    } elseif (-not [string]::IsNullOrWhiteSpace($regBuildNumber)) {
        [int]::TryParse([string]$regBuildNumber, [ref]$buildNumber) | Out-Null
    } else {
        $buildNumber = [System.Environment]::OSVersion.Version.Build
    }

    $ubr = if ($null -ne $regUbr) { [string]$regUbr } else { '0' }
    $displayVersion = if (-not [string]::IsNullOrWhiteSpace($regDisplayVersion)) {
        [string]$regDisplayVersion
    } elseif (-not [string]::IsNullOrWhiteSpace($regReleaseId)) {
        [string]$regReleaseId
    } else {
        'N/A'
    }

    $editionId = if (-not [string]::IsNullOrWhiteSpace($regEditionId)) {
        [string]$regEditionId
    } else {
        'Unknown'
    }

    $family = if ($buildNumber -ge 22000) {
        'Windows 11'
    } elseif ($buildNumber -ge 10240) {
        'Windows 10'
    } else {
        'Windows (Legacy)'
    }

    $is64Bit = ([System.Environment]::Is64BitOperatingSystem)
    $arch = if ($null -ne $os -and -not [string]::IsNullOrWhiteSpace($os.OSArchitecture)) {
        [string]$os.OSArchitecture
    } elseif ($is64Bit) {
        '64-bit'
    } else {
        '32-bit'
    }
    $isSupported = (($buildNumber -ge 10240) -and $is64Bit)

    $lastBoot = if ($null -ne $os -and $null -ne $os.LastBootUpTime) {
        $os.LastBootUpTime
    } else {
        (Get-Date).AddMilliseconds(-[double][System.Environment]::TickCount)
    }
    $uptime = (Get-Date) - $lastBoot
    $uptimeText = '{0}d {1}h {2}m' -f [int]$uptime.TotalDays, $uptime.Hours, $uptime.Minutes

    $caption = if ($null -ne $os -and -not [string]::IsNullOrWhiteSpace($os.Caption)) {
        ($os.Caption -replace '^Microsoft\s+', '').Trim()
    } elseif (-not [string]::IsNullOrWhiteSpace($regProductName)) {
        $baseName = ([string]$regProductName -replace '^Microsoft\s+', '').Trim()
        if ($buildNumber -ge 22000) { $baseName -replace 'Windows 10', 'Windows 11' } else { $baseName }
    } else {
        "$family $editionId"
    }

    $versionStr = if ($null -ne $os -and -not [string]::IsNullOrWhiteSpace($os.Version)) {
        [string]$os.Version
    } else {
        "10.0.$buildNumber"
    }

    $domainRole = if ($null -ne $cs) {
        if ($cs.PartOfDomain) { "Domain: $($cs.Domain)" } else { "Workgroup: $($cs.Workgroup)" }
    } elseif (-not [string]::IsNullOrWhiteSpace($env:USERDOMAIN)) {
        "Domain/Workgroup: $env:USERDOMAIN"
    } else {
        'Unknown'
    }

    $result = [PSCustomObject]@{
        Caption            = $caption
        Family             = $family
        EditionID          = $editionId
        DisplayVersion     = $displayVersion
        Version            = $versionStr
        BuildNumber        = $buildNumber
        FullBuild          = "$buildNumber.$ubr"
        Architecture       = $arch
        Is64Bit            = $is64Bit
        IsSupportedTarget  = $isSupported
        ComputerName       = if ($null -ne $os -and -not [string]::IsNullOrWhiteSpace($os.CSName)) { [string]$os.CSName } else { [System.Environment]::MachineName }
        DomainOrWorkgroup  = $domainRole
        InstallDate        = if ($null -ne $os) { $os.InstallDate } else { $null }
        LastBootUpTime     = $lastBoot
        Uptime             = $uptimeText
        ExtendedCimLoaded  = $extendedLoaded
    }

    $script:VivaOsInfoCache = $result
    return $result
}

function Get-VivaHardwareInfo {
    <#
    .SYNOPSIS
        Collects detailed local hardware, firmware, security, and storage information.
    #>
    [CmdletBinding()]
    param()

    $cpuList = @()
    $cs = $null
    $memModules = @()
    $gpus = @()
    $board = $null
    $bios = $null
    $disks = @()
    $batteries = @()

    try {
        $cpuList = @(Get-CimInstance -ClassName Win32_Processor -OperationTimeoutSec 4 -ErrorAction Stop)
        $cs = Get-CimInstance -ClassName Win32_ComputerSystem -OperationTimeoutSec 4 -ErrorAction SilentlyContinue
        $memModules = @(Get-CimInstance -ClassName Win32_PhysicalMemory -OperationTimeoutSec 4 -ErrorAction SilentlyContinue)
        $gpus = @(Get-CimInstance -ClassName Win32_VideoController -OperationTimeoutSec 4 -ErrorAction SilentlyContinue)
        $board = Get-CimInstance -ClassName Win32_BaseBoard -OperationTimeoutSec 4 -ErrorAction SilentlyContinue
        $bios = Get-CimInstance -ClassName Win32_BIOS -OperationTimeoutSec 4 -ErrorAction SilentlyContinue
        $disks = @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType=3' -OperationTimeoutSec 4 -ErrorAction SilentlyContinue)
        $batteries = @(Get-CimInstance -ClassName Win32_Battery -OperationTimeoutSec 4 -ErrorAction SilentlyContinue)
    } catch {
        $cpuList = @()
    }

    $secureBootStatus = 'Not Supported / Legacy BIOS'
    $firmwareType = 'BIOS / Unknown'
    try {
        $sb = Confirm-SecureBootUEFI -ErrorAction Stop
        $firmwareType = 'UEFI'
        $secureBootStatus = if ($sb) { 'Enabled' } else { 'Disabled' }
    } catch [System.PlatformNotSupportedException] {
        $firmwareType = 'Legacy BIOS'
        $secureBootStatus = 'Not Applicable (Legacy BIOS)'
    } catch {
        if ($env:firmware_type -eq 'UEFI') {
            $firmwareType = 'UEFI'
            $secureBootStatus = 'Requires Elevation / Check Failed'
        } else {
            $firmwareType = 'Unknown / Restricted'
            $secureBootStatus = 'Requires Elevation / Restricted'
        }
    }

    $tpmStatus = 'Not Detected / Unknown'
    try {
        $tpm = Get-CimInstance -Namespace 'Root\CIMv2\Security\MicrosoftTpm' -ClassName Win32_Tpm -ErrorAction Stop
        if ($null -ne $tpm) {
            $tpmStatus = "Present (Enabled: $($tpm.IsEnabled_InitialValue), Activated: $($tpm.IsActivated_InitialValue), Spec: $($tpm.SpecVersion))"
        }
    } catch {
        $tpmStatus = 'Requires Elevation or Restricted'
    }

    $totalRamBytes = if ($null -ne $cs) { [double]$cs.TotalPhysicalMemory } else { 0 }
    $ramSpeed = if ($memModules.Count -gt 0 -and $memModules[0].Speed) { "$($memModules[0].Speed) MHz" } else { 'N/A' }

    $cpuInfo = @()
    if ($cpuList.Count -gt 0) {
        $cpuInfo = @($cpuList | ForEach-Object {
            [PSCustomObject]@{
                Name              = ($_.Name -replace '\s+', ' ').Trim()
                Cores             = $_.NumberOfCores
                LogicalProcessors = $_.NumberOfLogicalProcessors
                MaxClockMHz       = $_.MaxClockSpeed
            }
        })
    } else {
        $cpuReg = Get-ItemProperty -Path 'HKLM:\HARDWARE\DESCRIPTION\System\CentralProcessor\0' -ErrorAction SilentlyContinue
        $cpuInfo = @([PSCustomObject]@{
            Name              = if ($null -ne $cpuReg -and $cpuReg.ProcessorNameString) { ($cpuReg.ProcessorNameString -replace '\s+', ' ').Trim() } else { 'x64 Processor' }
            Cores             = [System.Environment]::ProcessorCount
            LogicalProcessors = [System.Environment]::ProcessorCount
            MaxClockMHz       = if ($null -ne $cpuReg -and $cpuReg.'~MHz') { $cpuReg.'~MHz' } else { 0 }
        })
    }

    $gpuInfo = @($gpus | ForEach-Object {
        [PSCustomObject]@{
            Name          = [string]$_.Name
            DriverVersion = [string]$_.DriverVersion
            VideoMemory   = if ($_.AdapterRAM -gt 0) { Format-VivaByteSize -Bytes ([double]$_.AdapterRAM) } else { 'Shared / N/A' }
        }
    })

    $diskInfo = @()
    if ($disks.Count -gt 0) {
        $diskInfo = @($disks | ForEach-Object {
            $size = [double]$_.Size
            $free = [double]$_.FreeSpace
            $pctFree = if ($size -gt 0) { [math]::Round(($free / $size) * 100, 1) } else { 0 }
            [PSCustomObject]@{
                Drive       = [string]$_.DeviceID
                Label       = if ([string]::IsNullOrWhiteSpace($_.VolumeName)) { 'Local Disk' } else { [string]$_.VolumeName }
                FileSystem  = [string]$_.FileSystem
                TotalSize   = Format-VivaByteSize -Bytes $size
                FreeSpace   = Format-VivaByteSize -Bytes $free
                PercentFree = $pctFree
            }
        })
    } else {
        $diskInfo = @([System.IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady } | ForEach-Object {
            $size = [double]$_.TotalSize
            $free = [double]$_.AvailableFreeSpace
            $pctFree = if ($size -gt 0) { [math]::Round(($free / $size) * 100, 1) } else { 0 }
            [PSCustomObject]@{
                Drive       = $_.Name.TrimEnd('\')
                Label       = if ([string]::IsNullOrWhiteSpace($_.VolumeLabel)) { 'Local Disk' } else { [string]$_.VolumeLabel }
                FileSystem  = [string]$_.DriveFormat
                TotalSize   = Format-VivaByteSize -Bytes $size
                FreeSpace   = Format-VivaByteSize -Bytes $free
                PercentFree = $pctFree
            }
        })
    }

    $biosReg = Get-ItemProperty -Path 'HKLM:\HARDWARE\DESCRIPTION\System\BIOS' -ErrorAction SilentlyContinue

    $batterySummary = if ($batteries.Count -gt 0) {
        $b = $batteries[0]
        "Charge: $($b.EstimatedChargeRemaining)% (Status: $($b.BatteryStatus))"
    } else {
        'Desktop / No Battery'
    }

    return [PSCustomObject]@{
        Manufacturer   = if ($null -ne $cs) { [string]$cs.Manufacturer } elseif ($null -ne $biosReg -and $biosReg.SystemManufacturer) { [string]$biosReg.SystemManufacturer } else { 'Unknown' }
        Model          = if ($null -ne $cs) { [string]$cs.Model } elseif ($null -ne $biosReg -and $biosReg.SystemProductName) { [string]$biosReg.SystemProductName } else { 'Unknown' }
        Motherboard    = if ($null -ne $board) { "$($board.Manufacturer) $($board.Product)".Trim() } elseif ($null -ne $biosReg) { "$($biosReg.BaseBoardManufacturer) $($biosReg.BaseBoardProduct)".Trim() } else { 'Unknown' }
        BiosVersion    = if ($null -ne $bios) { "$($bios.SMBIOSBIOSVersion) ($($bios.ReleaseDate))" } elseif ($null -ne $biosReg) { "$($biosReg.BIOSVersion) ($($biosReg.BIOSReleaseDate))" } else { 'Unknown' }
        FirmwareType   = $firmwareType
        SecureBoot     = $secureBootStatus
        TPM            = $tpmStatus
        Processors     = @($cpuInfo)
        TotalMemory    = if ($totalRamBytes -gt 0) { Format-VivaByteSize -Bytes $totalRamBytes } else { 'Unavailable (CIM Restricted)' }
        MemoryModules  = $memModules.Count
        MemorySpeed    = $ramSpeed
        Graphics       = @($gpuInfo)
        Drives         = @($diskInfo)
        Battery        = $batterySummary
    }
}

function Invoke-VivaSystemRepair {
    <#
    .SYNOPSIS
        Executes Windows DISM and SFC system integrity checks and repairs.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('CheckHealth', 'ScanHealth', 'RestoreHealth', 'SfcScan', 'ComponentCleanup')]
        [string]$Action,

        [switch]$Force
    )

    $requiresAdmin = $true
    if ($requiresAdmin -and -not (Test-VivaIsAdmin)) {
        Write-VivaStatus -Message "Administrator privileges are required to run $Action." -Type Error -Category 'Repair'
        return [PSCustomObject]@{
            Action   = $Action
            Success  = $false
            ExitCode = -1
            Message  = 'Administrator privileges required.'
            Output   = @()
        }
    }

    $modifyingActions = @('RestoreHealth', 'SfcScan', 'ComponentCleanup')
    if ($Action -in $modifyingActions) {
        $confirmed = Confirm-VivaAction -Prompt "Proceed with Windows system repair action '$Action'?" -Force:$Force
        if (-not $confirmed) {
            Write-VivaStatus -Message "System repair action '$Action' cancelled by user." -Type Warning -Category 'Repair'
            return [PSCustomObject]@{
                Action   = $Action
                Success  = $false
                ExitCode = 0
                Message  = 'Cancelled by user.'
                Output   = @()
            }
        }
    }

    $exe = 'dism.exe'
    $args = @()
    switch ($Action) {
        'CheckHealth'      { $args = @('/Online', '/Cleanup-Image', '/CheckHealth') }
        'ScanHealth'       { $args = @('/Online', '/Cleanup-Image', '/ScanHealth') }
        'RestoreHealth'    { $args = @('/Online', '/Cleanup-Image', '/RestoreHealth') }
        'ComponentCleanup' { $args = @('/Online', '/Cleanup-Image', '/StartComponentCleanup') }
        'SfcScan'          { $exe = 'sfc.exe'; $args = @('/scannow') }
    }

    if (-not $PSCmdlet.ShouldProcess("$exe $($args -join ' ')", 'Execute Windows system repair command')) {
        return [PSCustomObject]@{
            Action   = $Action
            Success  = $true
            ExitCode = 0
            Message  = 'WhatIf: command skipped.'
            Output   = @()
        }
    }

    Write-VivaStatus -Message "Running $exe $($args -join ' ') (this may take several minutes)..." -Type Info -Category 'Repair'

    $outputLines = @()
    $exitCode = 0
    try {
        $outputLines = & $exe @args 2>&1 | ForEach-Object { ([string]$_).TrimEnd("`0") }
        $exitCode = $LASTEXITCODE
    } catch {
        Write-VivaStatus -Message "Failed running ${exe}: $($_.Exception.Message)" -Type Error -Category 'Repair'
        return [PSCustomObject]@{
            Action   = $Action
            Success  = $false
            ExitCode = -1
            Message  = $_.Exception.Message
            Output   = @()
        }
    }

    $success = ($exitCode -eq 0)
    $summaryMsg = if ($success) { "$Action completed successfully (Exit Code: 0)." } else { "$Action finished with Exit Code $exitCode." }
    Write-VivaStatus -Message $summaryMsg -Type $(if ($success) { 'Success' } else { 'Warning' }) -Category 'Repair'

    return [PSCustomObject]@{
        Action   = $Action
        Success  = $success
        ExitCode = $exitCode
        Message  = $summaryMsg
        Output   = @($outputLines | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    }
}

function Invoke-VivaNetworkDiagnostics {
    <#
    .SYNOPSIS
        Performs non-destructive local network, DNS, proxy, and activation endpoint reachability diagnostics.
    #>
    [CmdletBinding()]
    param(
        [switch]$SkipRemoteProbe
    )

    Write-VivaLog -Message 'Starting local network diagnostics.' -Level 'INFO' -Category 'Network'

    $adapters = @()
    try {
        $adapters = @(Get-NetAdapter -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' } | ForEach-Object {
            $ip4 = @(Get-NetIPAddress -InterfaceIndex $_.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue)
            $dns = @(Get-DnsClientServerAddress -InterfaceIndex $_.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue)
            $gw = @(Get-NetRoute -InterfaceIndex $_.ifIndex -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue)
            [PSCustomObject]@{
                Name         = [string]$_.Name
                Description  = [string]$_.InterfaceDescription
                LinkSpeed    = [string]$_.LinkSpeed
                IPv4Address  = if ($ip4.Count -gt 0) { ($ip4.IPAddress -join ', ') } else { 'None' }
                Gateway      = if ($gw.Count -gt 0) { ($gw.NextHop -join ', ') } else { 'None' }
                DnsServers   = if ($dns.Count -gt 0 -and $dns[0].ServerAddresses) { ($dns[0].ServerAddresses -join ', ') } else { 'None' }
            }
        })
    } catch {
        Write-VivaLog -Message "Get-NetAdapter failed: $($_.Exception.Message)" -Level 'WARN' -Category 'Network'
    }

    $winHttpProxy = 'Direct access (no proxy)'
    try {
        $proxyOut = (& netsh winhttp show proxy 2>&1) -join "`n"
        if ($proxyOut -match 'Proxy Server\(s\)\s*:\s*(.+)') {
            $winHttpProxy = $Matches[1].Trim()
        }
    } catch {
        $winHttpProxy = 'Unable to query'
    }

    $dnsResolutionOk = $false
    $slsTcpOk = $false
    $probeMessage = 'Skipped'

    if (-not $SkipRemoteProbe) {
        try {
            $resolved = Resolve-DnsName -Name 'activation.sls.microsoft.com' -Type A -ErrorAction Stop
            if ($null -ne $resolved) {
                $dnsResolutionOk = $true
            }
        } catch {
            $dnsResolutionOk = $false
        }

        try {
            $client = New-Object System.Net.Sockets.TcpClient
            $async = $client.BeginConnect('activation.sls.microsoft.com', 443, $null, $null)
            $connected = $async.AsyncWaitHandle.WaitOne(3000, $false)
            if ($connected -and $client.Connected) {
                $client.EndConnect($async)
                $slsTcpOk = $true
            }
            $client.Close()
        } catch {
            $slsTcpOk = $false
        }

        $probeMessage = if ($dnsResolutionOk -and $slsTcpOk) {
            'Microsoft activation endpoint reachable (DNS + TCP 443 OK).'
        } elseif ($dnsResolutionOk) {
            'DNS resolves Microsoft activation endpoint, but TCP 443 connection timed out or was blocked.'
        } else {
            'Unable to resolve Microsoft activation endpoint (offline or DNS issue).'
        }
    }

    return [PSCustomObject]@{
        ActiveAdapters   = $adapters
        WinHttpProxy     = $winHttpProxy
        DnsResolutionOk  = $dnsResolutionOk
        ActivationTcpOk  = $slsTcpOk
        ProbeSummary     = $probeMessage
    }
}

function Invoke-VivaNetworkRepair {
    <#
    .SYNOPSIS
        Executes safe, user-confirmed Windows network stack repair actions.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [Parameter(Mandatory = $true)]
        [ValidateSet('FlushDns', 'RenewIp', 'ResetWinsock', 'ResetTcpIp', 'FullReset')]
        [string]$Action,

        [switch]$Force
    )

    $adminActions = @('ResetWinsock', 'ResetTcpIp', 'FullReset')
    if (($Action -in $adminActions) -and -not (Test-VivaIsAdmin)) {
        Write-VivaStatus -Message "Administrator privileges are required for $Action." -Type Error -Category 'Network'
        return [PSCustomObject]@{
            Action         = $Action
            Success        = $false
            RebootRequired = $false
            Message        = 'Administrator privileges required.'
        }
    }

    $confirmed = Confirm-VivaAction -Prompt "Proceed with network repair action '$Action'?" -Force:$Force
    if (-not $confirmed) {
        Write-VivaStatus -Message "Network repair action '$Action' cancelled by user." -Type Warning -Category 'Network'
        return [PSCustomObject]@{
            Action         = $Action
            Success        = $false
            RebootRequired = $false
            Message        = 'Cancelled by user.'
        }
    }

    if (-not $PSCmdlet.ShouldProcess($Action, 'Run Windows network repair command')) {
        return [PSCustomObject]@{
            Action         = $Action
            Success        = $true
            RebootRequired = $false
            Message        = 'WhatIf: network repair skipped.'
        }
    }

    $rebootRequired = $false
    $stepsRun = @()

    try {
        switch ($Action) {
            'FlushDns' {
                & ipconfig.exe /flushdns | Out-Null
                $stepsRun += 'Flushed DNS resolver cache'
            }
            'RenewIp' {
                & ipconfig.exe /release | Out-Null
                & ipconfig.exe /renew | Out-Null
                $stepsRun += 'Released and renewed DHCP leases'
            }
            'ResetWinsock' {
                & netsh.exe winsock reset | Out-Null
                $stepsRun += 'Reset Winsock catalog'
                $rebootRequired = $true
            }
            'ResetTcpIp' {
                & netsh.exe int ip reset | Out-Null
                $stepsRun += 'Reset TCP/IP stack'
                $rebootRequired = $true
            }
            'FullReset' {
                & ipconfig.exe /flushdns | Out-Null
                & netsh.exe winsock reset | Out-Null
                & netsh.exe int ip reset | Out-Null
                $stepsRun += 'Flushed DNS, reset Winsock, and reset TCP/IP stack'
                $rebootRequired = $true
            }
        }

        $msg = ($stepsRun -join '; ') + $(if ($rebootRequired) { ' (System restart recommended).' } else { '.' })
        Write-VivaStatus -Message $msg -Type Success -Category 'Network'
        return [PSCustomObject]@{
            Action         = $Action
            Success        = $true
            RebootRequired = $rebootRequired
            Message        = $msg
        }
    } catch {
        Write-VivaStatus -Message "Network repair failed: $($_.Exception.Message)" -Type Error -Category 'Network'
        return [PSCustomObject]@{
            Action         = $Action
            Success        = $false
            RebootRequired = $false
            Message        = $_.Exception.Message
        }
    }
}

function Get-VivaTempCleanupTargets {
    <#
    .SYNOPSIS
        Returns standard Windows temporary cleanup target directories.
    #>
    [CmdletBinding()]
    param(
        [switch]$IncludeSystemTemp,
        [switch]$IncludeWindowsUpdateCache
    )

    $targets = @()
    if (-not [string]::IsNullOrWhiteSpace($env:TEMP)) {
        $targets += [PSCustomObject]@{ Name = 'User Temp'; Path = $env:TEMP; RequiresAdmin = $false }
    }
    if ($IncludeSystemTemp -and -not [string]::IsNullOrWhiteSpace($env:WINDIR)) {
        $targets += [PSCustomObject]@{ Name = 'Windows Temp'; Path = (Join-Path -Path $env:WINDIR -ChildPath 'Temp'); RequiresAdmin = $true }
    }
    if ($IncludeWindowsUpdateCache -and -not [string]::IsNullOrWhiteSpace($env:WINDIR)) {
        $targets += [PSCustomObject]@{ Name = 'Windows Update Download Cache'; Path = (Join-Path -Path $env:WINDIR -ChildPath 'SoftwareDistribution\Download'); RequiresAdmin = $true }
    }

    return $targets
}

function Get-VivaTempCleanupPreview {
    <#
    .SYNOPSIS
        Non-destructively scans cleanup targets and calculates reclaimable bytes.
    #>
    [CmdletBinding()]
    param(
        [string[]]$CustomPaths,
        [switch]$IncludeSystemTemp,
        [switch]$IncludeWindowsUpdateCache
    )

    $targets = @()
    if ($null -ne $CustomPaths -and $CustomPaths.Count -gt 0) {
        foreach ($p in $CustomPaths) {
            $targets += [PSCustomObject]@{ Name = 'Custom Path'; Path = $p; RequiresAdmin = $false }
        }
    } else {
        $targets = Get-VivaTempCleanupTargets -IncludeSystemTemp:$IncludeSystemTemp -IncludeWindowsUpdateCache:$IncludeWindowsUpdateCache
    }

    $results = @()
    [double]$totalBytes = 0
    [int]$totalFiles = 0

    foreach ($t in $targets) {
        if (-not (Test-Path -LiteralPath $t.Path)) {
            $results += [PSCustomObject]@{
                Name           = $t.Name
                Path           = $t.Path
                Exists         = $false
                FileCount      = 0
                ReclaimableBytes = 0
                ReclaimableText  = '0 B'
            }
            continue
        }

        $files = @(Get-ChildItem -LiteralPath $t.Path -Recurse -File -Force -ErrorAction SilentlyContinue)
        [double]$bytes = 0
        foreach ($f in $files) {
            $bytes += [double]$f.Length
        }
        $totalBytes += $bytes
        $totalFiles += $files.Count

        $results += [PSCustomObject]@{
            Name             = $t.Name
            Path             = $t.Path
            Exists           = $true
            FileCount        = $files.Count
            ReclaimableBytes = $bytes
            ReclaimableText  = Format-VivaByteSize -Bytes $bytes
        }
    }

    return [PSCustomObject]@{
        Targets          = $results
        TotalFiles       = $totalFiles
        TotalBytes       = $totalBytes
        TotalReclaimable = Format-VivaByteSize -Bytes $totalBytes
    }
}

function Invoke-VivaTempCleanup {
    <#
    .SYNOPSIS
        Safely removes temporary files inside specified targets, skipping in-use locked files.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [string[]]$CustomPaths,
        [switch]$IncludeSystemTemp,
        [switch]$IncludeWindowsUpdateCache,
        [switch]$Force
    )

    $preview = Get-VivaTempCleanupPreview -CustomPaths $CustomPaths -IncludeSystemTemp:$IncludeSystemTemp -IncludeWindowsUpdateCache:$IncludeWindowsUpdateCache

    if ($preview.TotalFiles -eq 0) {
        Write-VivaStatus -Message 'No temporary files found to clean.' -Type Info -Category 'Cleanup'
        return [PSCustomObject]@{
            DeletedFiles = 0
            SkippedFiles = 0
            FreedBytes   = 0
            FreedText    = '0 B'
            Cancelled    = $false
        }
    }

    $confirmed = Confirm-VivaAction -Prompt "Delete $($preview.TotalFiles) temporary files (~$($preview.TotalReclaimable))?" -Force:$Force
    if (-not $confirmed) {
        Write-VivaStatus -Message 'Temporary file cleanup cancelled by user.' -Type Warning -Category 'Cleanup'
        return [PSCustomObject]@{
            DeletedFiles = 0
            SkippedFiles = 0
            FreedBytes   = 0
            FreedText    = '0 B'
            Cancelled    = $true
        }
    }

    [int]$deleted = 0
    [int]$skipped = 0
    [double]$freed = 0

    foreach ($target in $preview.Targets) {
        if (-not $target.Exists) { continue }

        $items = @(Get-ChildItem -LiteralPath $target.Path -Force -ErrorAction SilentlyContinue)
        foreach ($item in $items) {
            if (-not $PSCmdlet.ShouldProcess($item.FullName, 'Remove temporary item')) {
                continue
            }

            try {
                if ($item.PSIsContainer) {
                    $subFiles = @(Get-ChildItem -LiteralPath $item.FullName -Recurse -File -Force -ErrorAction SilentlyContinue)
                    [double]$dirBytes = 0
                    foreach ($sf in $subFiles) { $dirBytes += [double]$sf.Length }
                    Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop
                    $deleted += [math]::Max(1, $subFiles.Count)
                    $freed += $dirBytes
                } else {
                    $len = [double]$item.Length
                    Remove-Item -LiteralPath $item.FullName -Force -ErrorAction Stop
                    $deleted++
                    $freed += $len
                }
            } catch {
                $skipped++
            }
        }
    }

    $freedText = Format-VivaByteSize -Bytes $freed
    Write-VivaStatus -Message "Cleanup finished: removed $deleted items ($freedText freed, $skipped in-use items skipped)." -Type Success -Category 'Cleanup'

    return [PSCustomObject]@{
        DeletedFiles = $deleted
        SkippedFiles = $skipped
        FreedBytes   = $freed
        FreedText    = $freedText
        Cancelled    = $false
    }
}

Export-ModuleMember -Function @(
    'Get-VivaOsInfo',
    'Get-VivaHardwareInfo',
    'Invoke-VivaSystemRepair',
    'Invoke-VivaNetworkDiagnostics',
    'Invoke-VivaNetworkRepair',
    'Get-VivaTempCleanupTargets',
    'Get-VivaTempCleanupPreview',
    'Invoke-VivaTempCleanup'
)
