#requires -Version 5.1
Set-StrictMode -Version Latest

function Show-VivaBanner {
    <#
    .SYNOPSIS
        Renders the VIVASVAN BYTE ASCII header and live Windows/Office/Privilege status bar.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [object]$Snapshot,

        [string]$Subtitle = 'Main Control Center'
    )

    try { Clear-Host } catch { }

    $cfg = $Snapshot.Config
    $os = $Snapshot.OsInfo
    $winLic = $Snapshot.WindowsLicense
    $offLic = $Snapshot.OfficeLicense
    $isAdmin = $Snapshot.IsAdmin

    Write-Host ''
    Write-Host '  __     _____ _   _    _    ______     ___    _   _   ______   _______ _____ ' -ForegroundColor Cyan
    Write-Host '  \ \   / /_ _| | | |  / \  / ___\ \   / / \  | \ | | | __ ) \ / /_   _| ____|' -ForegroundColor Cyan
    Write-Host '   \ \ / / | || | | | / _ \ \___ \\ \ / / _ \ |  \| | |  _ \\ V /  | | |  _|  ' -ForegroundColor DarkCyan
    Write-Host '    \ V /  | || |_| |/ ___ \ ___) |\ V / ___ \| |\  | | |_) || |   | | | |___ ' -ForegroundColor DarkCyan
    Write-Host '     \_/  |___|\___//_/   \_\____/  \_/_/   \_\_| \_| |____/ |_|   |_| |_____|' -ForegroundColor Blue
    Write-Host ''
    Write-Host ("  {0}  |  v{1}  |  {2}" -f $cfg.productName, $cfg.version, $Subtitle) -ForegroundColor White
    Write-Host '  ===============================================================================' -ForegroundColor DarkGray

    $privText = if ($isAdmin) { '[ADMINISTRATOR]' } else { '[STANDARD USER - Some actions require UAC elevation]' }
    $privColor = if ($isAdmin) { 'Green' } else { 'Yellow' }
    Write-Host -NoNewline '  Privilege : ' -ForegroundColor Gray
    Write-Host $privText -ForegroundColor $privColor

    $osLine = "{0} ({1}) | Build {2} | {3}" -f $os.Caption, $os.DisplayVersion, $os.FullBuild, $os.Architecture
    Write-Host -NoNewline '  Windows   : ' -ForegroundColor Gray
    Write-Host $osLine -ForegroundColor White

    $winColor = if ($winLic.IsLicensed) { 'Green' } else { 'Yellow' }
    Write-Host -NoNewline '  Win Lic   : ' -ForegroundColor Gray
    Write-Host $winLic.Summary -ForegroundColor $winColor

    $offColor = if (-not $offLic.OfficeInfo.Installed) { 'DarkGray' } elseif ($offLic.IsLicensed) { 'Green' } else { 'Yellow' }
    Write-Host -NoNewline '  Office    : ' -ForegroundColor Gray
    Write-Host $offLic.Summary -ForegroundColor $offColor

    Write-Host '  ===============================================================================' -ForegroundColor DarkGray
    Write-Host ''
}

function Wait-VivaContinue {
    <#
    .SYNOPSIS
        Pauses for user acknowledgement before returning to the menu.
    #>
    [CmdletBinding()]
    param()

    Write-Host ''
    Read-Host '  Press [Enter] to continue' | Out-Null
}

function Read-VivaMenuChoice {
    <#
    .SYNOPSIS
        Reads a menu selection safely, treating EOF ($null) as exit ('0').
    #>
    [CmdletBinding()]
    param(
        [string]$Prompt = '  Select option'
    )

    $raw = Read-Host $Prompt
    if ($null -eq $raw) {
        return '0'
    }
    return $raw.Trim().ToUpperInvariant()
}

function Get-VivaSystemSnapshot {
    <#
    .SYNOPSIS
        Collects current OS, Windows license, Office license, and privilege state for header display.
    #>
    [CmdletBinding()]
    param(
        [switch]$Refresh
    )

    return [PSCustomObject]@{
        Config         = Get-VivaConfig -Refresh:$Refresh
        IsAdmin        = Test-VivaIsAdmin
        OsInfo         = Get-VivaOsInfo -Refresh:$Refresh
        WindowsLicense = Get-VivaWindowsLicenseStatus -Refresh:$Refresh
        OfficeLicense  = Get-VivaOfficeLicenseStatus -Refresh:$Refresh
        CapturedAt     = Get-Date
    }
}

function Show-VivaLicenseOverviewMenu {
    param([object]$Snapshot)

    Show-VivaBanner -Snapshot $Snapshot -Subtitle 'License & Digital Entitlement Status'

    $win = $Snapshot.WindowsLicense
    $dig = Get-VivaDigitalLicenseStatus
    $off = $Snapshot.OfficeLicense

    Write-Host '  --- WINDOWS LICENSING ---' -ForegroundColor Cyan
    if ($win.Products.Count -eq 0) {
        Write-VivaStatus -Message 'No Windows SoftwareLicensingProduct records returned.' -Type Warning -NoLog
    } else {
        foreach ($p in $win.Products) {
            $color = if ($p.IsLicensed) { 'Green' } else { 'Yellow' }
            Write-Host ("  Product      : {0}" -f $p.Name) -ForegroundColor White
            Write-Host ("  Status       : {0}" -f $p.LicenseStatusText) -ForegroundColor $color
            Write-Host ("  Channel      : {0}" -f $p.ProductKeyChannel) -ForegroundColor Gray
            Write-Host ("  Partial Key  : {0}" -f $p.PartialProductKey) -ForegroundColor Gray
            Write-Host ("  KMS Host     : {0}" -f $p.KmsServer) -ForegroundColor Gray
            if ($p.GracePeriodMinutes -gt 0 -and -not $p.IsLicensed) {
                $days = [math]::Round($p.GracePeriodMinutes / 1440, 1)
                Write-Host ("  Grace Left   : {0} days ({1} min)" -f $days, $p.GracePeriodMinutes) -ForegroundColor Yellow
            }
            Write-Host ''
        }
    }

    Write-Host '  --- DIGITAL LICENSE & FIRMWARE KEY ---' -ForegroundColor Cyan
    Write-Host ("  Digital License : {0}" -f $dig.EntitlementState) -ForegroundColor $(if ($dig.DigitalLicenseDetected) { 'Green' } else { 'Yellow' })
    Write-Host ("  UEFI/OA3x Key   : {0}" -f $(if ($dig.EmbeddedFirmwareKeyFound) { 'Present in Firmware' } else { 'Not Present / Empty' })) -ForegroundColor Gray
    Write-Host ("  Details         : {0}" -f $dig.Basis) -ForegroundColor Gray
    Write-Host ''

    Write-Host '  --- MICROSOFT OFFICE ---' -ForegroundColor Cyan
    Write-Host ("  Installed    : {0} ({1})" -f $off.OfficeInfo.Installed, $off.OfficeInfo.InstallType) -ForegroundColor White
    if ($off.OfficeInfo.Installed) {
        Write-Host ("  Version/Arch : {0} / {1}" -f $off.OfficeInfo.Version, $off.OfficeInfo.Platform) -ForegroundColor Gray
        if ($off.OfficeInfo.ProductReleaseIds.Count -gt 0) {
            Write-Host ("  Release IDs  : {0}" -f ($off.OfficeInfo.ProductReleaseIds -join ', ')) -ForegroundColor Gray
        }
    }
    foreach ($op in $off.Products) {
        Write-Host ("  * {0} | {1} | Channel: {2} | Key: ...{3}" -f $op.Name, $op.LicenseStatusText, $op.ProductKeyChannel, $op.PartialProductKey) -ForegroundColor $(if ($op.IsLicensed) { 'Green' } else { 'Yellow' })
    }

    Wait-VivaContinue
}

function Show-VivaKeyActivationMenu {
    param([object]$Snapshot, [string]$EntryScriptPath)

    $forceRefresh = $false
    while ($true) {
        $Snapshot = Get-VivaSystemSnapshot -Refresh:$forceRefresh
        $forceRefresh = $false
        Show-VivaBanner -Snapshot $Snapshot -Subtitle 'Genuine Product Key & Online Activation'

        Write-Host '  [1] Install Genuine Windows Product Key & Activate' -ForegroundColor White
        Write-Host '  [2] Install Genuine Office Product Key & Activate' -ForegroundColor White
        Write-Host '  [3] Trigger Official Windows Online Activation (slmgr /ato)' -ForegroundColor White
        Write-Host '  [4] Trigger Official Office Online Activation (ospp /act)' -ForegroundColor White
        Write-Host '  [B] Back to Main Menu   [R] Refresh   [0] Exit' -ForegroundColor DarkGray
        Write-Host ''

        $choice = Read-VivaMenuChoice -Prompt '  Select option'
        switch ($choice) {
            '1' {
                if (-not (Test-VivaIsAdmin)) {
                    $elev = Request-VivaElevation -ScriptPath $EntryScriptPath
                    if ($elev.Relaunched) { return 'EXIT' }
                    Wait-VivaContinue; continue
                }
                $key = Read-Host '  Enter genuine 25-char Windows Product Key (XXXXX-XXXXX-XXXXX-XXXXX-XXXXX)'
                $res = Install-VivaGenuineProductKey -ProductKey $key -Target 'Windows' -ActivateAfterInstall
                if ($res.Output.Count -gt 0) { $res.Output | ForEach-Object { Write-Host "    $_" -ForegroundColor Gray } }
                Wait-VivaContinue
            }
            '2' {
                if (-not (Test-VivaIsAdmin)) {
                    $elev = Request-VivaElevation -ScriptPath $EntryScriptPath
                    if ($elev.Relaunched) { return 'EXIT' }
                    Wait-VivaContinue; continue
                }
                $key = Read-Host '  Enter genuine 25-char Office Product Key (XXXXX-XXXXX-XXXXX-XXXXX-XXXXX)'
                $res = Install-VivaGenuineProductKey -ProductKey $key -Target 'Office' -ActivateAfterInstall
                if ($res.Output.Count -gt 0) { $res.Output | ForEach-Object { Write-Host "    $_" -ForegroundColor Gray } }
                Wait-VivaContinue
            }
            '3' {
                if (-not (Test-VivaIsAdmin)) {
                    $elev = Request-VivaElevation -ScriptPath $EntryScriptPath
                    if ($elev.Relaunched) { return 'EXIT' }
                    Wait-VivaContinue; continue
                }
                $res = Invoke-VivaOnlineActivation -Target 'Windows'
                if ($res.Output.Count -gt 0) { $res.Output | ForEach-Object { Write-Host "    $_" -ForegroundColor Gray } }
                Wait-VivaContinue
            }
            '4' {
                if (-not (Test-VivaIsAdmin)) {
                    $elev = Request-VivaElevation -ScriptPath $EntryScriptPath
                    if ($elev.Relaunched) { return 'EXIT' }
                    Wait-VivaContinue; continue
                }
                $res = Invoke-VivaOnlineActivation -Target 'Office'
                if ($res.Output.Count -gt 0) { $res.Output | ForEach-Object { Write-Host "    $_" -ForegroundColor Gray } }
                Wait-VivaContinue
            }
            'R' { $forceRefresh = $true; continue }
            'B' { return 'BACK' }
            '0' { return 'EXIT' }
            'Q' { return 'EXIT' }
            default { Write-VivaStatus -Message 'Invalid selection.' -Type Warning -NoLog; Start-Sleep -Milliseconds 700 }
        }
    }
}

function Show-VivaKmsMenu {
    param([object]$Snapshot, [string]$EntryScriptPath)

    $forceRefresh = $false
    while ($true) {
        $Snapshot = Get-VivaSystemSnapshot -Refresh:$forceRefresh
        $forceRefresh = $false
        Show-VivaBanner -Snapshot $Snapshot -Subtitle 'Official Organizational KMS Configuration'

        Write-Host '  NOTE: For authorized organizational / enterprise KMS servers only.' -ForegroundColor Yellow
        Write-Host ''
        Write-Host '  [1] Test TCP Reachability to KMS Host (Port 1688)' -ForegroundColor White
        Write-Host '  [2] Configure Windows KMS Host & Activate' -ForegroundColor White
        Write-Host '  [3] Configure Office KMS Host & Activate' -ForegroundColor White
        Write-Host '  [4] Clear Windows KMS Host Setting (Recovery / Reset)' -ForegroundColor White
        Write-Host '  [5] Clear Office KMS Host Setting (Recovery / Reset)' -ForegroundColor White
        Write-Host '  [B] Back to Main Menu   [R] Refresh   [0] Exit' -ForegroundColor DarkGray
        Write-Host ''

        $choice = Read-VivaMenuChoice -Prompt '  Select option'
        switch ($choice) {
            '1' {
                $kmsHost = Read-Host '  Enter organizational KMS hostname or IP'
                $portRaw = Read-Host '  Enter KMS TCP port [1688]'
                $port = if ([string]::IsNullOrWhiteSpace($portRaw)) { 1688 } else { [int]$portRaw }
                $test = Test-VivaKmsConnection -KmsHost $kmsHost -Port $port
                Write-VivaStatus -Message $test.Message -Type $(if ($test.Reachable) { 'Success' } else { 'Warning' })
                Wait-VivaContinue
            }
            '2' {
                if (-not (Test-VivaIsAdmin)) {
                    $elev = Request-VivaElevation -ScriptPath $EntryScriptPath
                    if ($elev.Relaunched) { return 'EXIT' }
                    Wait-VivaContinue; continue
                }
                $kmsHost = Read-Host '  Enter authorized organizational KMS hostname or IP'
                $portRaw = Read-Host '  Enter KMS TCP port [1688]'
                $port = if ([string]::IsNullOrWhiteSpace($portRaw)) { 1688 } else { [int]$portRaw }
                Set-VivaKmsServer -KmsHost $kmsHost -Port $port -Target 'Windows' -ActivateNow | Out-Null
                Wait-VivaContinue
            }
            '3' {
                if (-not (Test-VivaIsAdmin)) {
                    $elev = Request-VivaElevation -ScriptPath $EntryScriptPath
                    if ($elev.Relaunched) { return 'EXIT' }
                    Wait-VivaContinue; continue
                }
                $kmsHost = Read-Host '  Enter authorized organizational KMS hostname or IP'
                $portRaw = Read-Host '  Enter KMS TCP port [1688]'
                $port = if ([string]::IsNullOrWhiteSpace($portRaw)) { 1688 } else { [int]$portRaw }
                Set-VivaKmsServer -KmsHost $kmsHost -Port $port -Target 'Office' -ActivateNow | Out-Null
                Wait-VivaContinue
            }
            '4' {
                if (-not (Test-VivaIsAdmin)) {
                    $elev = Request-VivaElevation -ScriptPath $EntryScriptPath
                    if ($elev.Relaunched) { return 'EXIT' }
                    Wait-VivaContinue; continue
                }
                Clear-VivaKmsServer -Target 'Windows' | Out-Null
                Wait-VivaContinue
            }
            '5' {
                if (-not (Test-VivaIsAdmin)) {
                    $elev = Request-VivaElevation -ScriptPath $EntryScriptPath
                    if ($elev.Relaunched) { return 'EXIT' }
                    Wait-VivaContinue; continue
                }
                Clear-VivaKmsServer -Target 'Office' | Out-Null
                Wait-VivaContinue
            }
            'R' { $forceRefresh = $true; continue }
            'B' { return 'BACK' }
            '0' { return 'EXIT' }
            'Q' { return 'EXIT' }
            default { Write-VivaStatus -Message 'Invalid selection.' -Type Warning -NoLog; Start-Sleep -Milliseconds 700 }
        }
    }
}

function Show-VivaTroubleshootMenu {
    param([object]$Snapshot, [string]$EntryScriptPath)

    $forceRefresh = $false
    while ($true) {
        $Snapshot = Get-VivaSystemSnapshot -Refresh:$forceRefresh
        $forceRefresh = $false
        Show-VivaBanner -Snapshot $Snapshot -Subtitle 'Activation Troubleshooter'

        Write-Host '  [1] Run Full Activation Diagnostic Scan' -ForegroundColor White
        Write-Host '  [2] Lookup Activation Error Code (e.g. 0xC004F074)' -ForegroundColor White
        Write-Host '  [3] Restart Software Protection Service (sppsvc) [Admin]' -ForegroundColor White
        Write-Host '  [4] Resync System Clock via Windows Time (w32tm) [Admin]' -ForegroundColor White
        Write-Host '  [B] Back to Main Menu   [R] Refresh   [0] Exit' -ForegroundColor DarkGray
        Write-Host ''

        $choice = Read-VivaMenuChoice -Prompt '  Select option'
        switch ($choice) {
            '1' {
                $diag = Invoke-VivaActivationTroubleshoot
                Write-Host ''
                Write-Host '  Services:' -ForegroundColor Cyan
                foreach ($s in $diag.Services) {
                    Write-Host ("    {0,-16} : {1} ({2})" -f $s.Name, $s.Status, $s.StartType) -ForegroundColor $(if ($s.Exists) { 'White' } else { 'Red' })
                }
                Write-Host ("  Time Sync          : {0}" -f $diag.TimeSync) -ForegroundColor Gray
                Write-Host ("  Activation Server  : {0}" -f $(if ($diag.EndpointReachable) { 'Reachable (TCP 443)' } else { 'Unreachable / Offline' })) -ForegroundColor $(if ($diag.EndpointReachable) { 'Green' } else { 'Yellow' })
                Write-Host '  Recommendations:' -ForegroundColor Cyan
                foreach ($r in $diag.Recommendations) {
                    Write-Host "    - $r" -ForegroundColor White
                }
                if ($diag.RecentSppWarnings.Count -gt 0) {
                    Write-Host '  Recent SPP Warnings/Errors (7d):' -ForegroundColor Yellow
                    foreach ($ev in ($diag.RecentSppWarnings | Select-Object -First 3)) {
                        Write-Host ("    [{0}] ID {1}: {2}" -f $ev.TimeCreated, $ev.Id, $ev.Message) -ForegroundColor Gray
                    }
                }
                Wait-VivaContinue
            }
            '2' {
                $code = Read-Host '  Enter error code (e.g. 0xC004F074)'
                $info = Get-VivaActivationErrorInfo -ErrorCode $code
                Write-Host ''
                Write-Host ("  Code        : {0}" -f $info.Code) -ForegroundColor Cyan
                Write-Host ("  Summary     : {0}" -f $info.Summary) -ForegroundColor White
                Write-Host ("  Remediation : {0}" -f $info.Remediation) -ForegroundColor Green
                Wait-VivaContinue
            }
            '3' {
                if (-not (Test-VivaIsAdmin)) {
                    $elev = Request-VivaElevation -ScriptPath $EntryScriptPath
                    if ($elev.Relaunched) { return 'EXIT' }
                    Wait-VivaContinue; continue
                }
                if (Confirm-VivaAction -Prompt 'Restart sppsvc (Software Protection Service)?') {
                    try {
                        Restart-Service -Name 'sppsvc' -Force -ErrorAction Stop
                        Write-VivaStatus -Message 'sppsvc restarted successfully.' -Type Success -Category 'Troubleshoot'
                    } catch {
                        Write-VivaStatus -Message "Unable to restart sppsvc: $($_.Exception.Message)" -Type Warning -Category 'Troubleshoot'
                    }
                }
                Wait-VivaContinue
            }
            '4' {
                if (-not (Test-VivaIsAdmin)) {
                    $elev = Request-VivaElevation -ScriptPath $EntryScriptPath
                    if ($elev.Relaunched) { return 'EXIT' }
                    Wait-VivaContinue; continue
                }
                if (Confirm-VivaAction -Prompt 'Resynchronize Windows Time service (w32tm /resync)?') {
                    & w32tm.exe /resync | Out-Null
                    Write-VivaStatus -Message "w32tm /resync completed (Exit Code: $LASTEXITCODE)." -Type Info -Category 'Troubleshoot'
                }
                Wait-VivaContinue
            }
            'R' { $forceRefresh = $true; continue }
            'B' { return 'BACK' }
            '0' { return 'EXIT' }
            'Q' { return 'EXIT' }
            default { Write-VivaStatus -Message 'Invalid selection.' -Type Warning -NoLog; Start-Sleep -Milliseconds 700 }
        }
    }
}

function Show-VivaSystemRepairMenu {
    param([object]$Snapshot, [string]$EntryScriptPath)

    $forceRefresh = $false
    while ($true) {
        $Snapshot = Get-VivaSystemSnapshot -Refresh:$forceRefresh
        $forceRefresh = $false
        Show-VivaBanner -Snapshot $Snapshot -Subtitle 'Windows System Repair (SFC & DISM)'

        Write-Host '  [1] DISM CheckHealth (Fast, read-only corruption flag check)' -ForegroundColor White
        Write-Host '  [2] DISM ScanHealth (Deep component store scan)' -ForegroundColor White
        Write-Host '  [3] DISM RestoreHealth (Repair component store via Windows Update)' -ForegroundColor White
        Write-Host '  [4] SFC /scannow (Verify & repair protected system files)' -ForegroundColor White
        Write-Host '  [5] DISM StartComponentCleanup (Clean superseded WinSxS components)' -ForegroundColor White
        Write-Host '  [B] Back to Main Menu   [R] Refresh   [0] Exit' -ForegroundColor DarkGray
        Write-Host ''

        $choice = Read-VivaMenuChoice -Prompt '  Select option'
        $actionMap = @{
            '1' = 'CheckHealth'
            '2' = 'ScanHealth'
            '3' = 'RestoreHealth'
            '4' = 'SfcScan'
            '5' = 'ComponentCleanup'
        }

        if ($actionMap.ContainsKey($choice)) {
            if (-not (Test-VivaIsAdmin)) {
                $elev = Request-VivaElevation -ScriptPath $EntryScriptPath
                if ($elev.Relaunched) { return 'EXIT' }
                Wait-VivaContinue; continue
            }
            $res = Invoke-VivaSystemRepair -Action $actionMap[$choice]
            if ($res.Output.Count -gt 0) {
                $res.Output | Select-Object -Last 15 | ForEach-Object { Write-Host "    $_" -ForegroundColor Gray }
            }
            Wait-VivaContinue
        } elseif ($choice -eq 'R') {
            $forceRefresh = $true
            continue
        } elseif ($choice -eq 'B') {
            return 'BACK'
        } elseif ($choice -in @('0', 'Q')) {
            return 'EXIT'
        } else {
            Write-VivaStatus -Message 'Invalid selection.' -Type Warning -NoLog
            Start-Sleep -Milliseconds 700
        }
    }
}

function Show-VivaNetworkMenu {
    param([object]$Snapshot, [string]$EntryScriptPath)

    $forceRefresh = $false
    while ($true) {
        $Snapshot = Get-VivaSystemSnapshot -Refresh:$forceRefresh
        $forceRefresh = $false
        Show-VivaBanner -Snapshot $Snapshot -Subtitle 'Network Diagnostics & Repair'

        Write-Host '  [1] Run Network & Activation Endpoint Diagnostics' -ForegroundColor White
        Write-Host '  [2] Flush DNS Resolver Cache (ipconfig /flushdns)' -ForegroundColor White
        Write-Host '  [3] Release & Renew IP Address (DHCP)' -ForegroundColor White
        Write-Host '  [4] Reset Winsock Catalog (netsh winsock reset) [Admin]' -ForegroundColor White
        Write-Host '  [5] Reset TCP/IP Stack (netsh int ip reset) [Admin]' -ForegroundColor White
        Write-Host '  [6] Full Network Stack Reset (DNS + Winsock + TCP/IP) [Admin]' -ForegroundColor White
        Write-Host '  [B] Back to Main Menu   [R] Refresh   [0] Exit' -ForegroundColor DarkGray
        Write-Host ''

        $choice = Read-VivaMenuChoice -Prompt '  Select option'
        switch ($choice) {
            '1' {
                $net = Invoke-VivaNetworkDiagnostics
                Write-Host ''
                Write-Host ("  WinHTTP Proxy : {0}" -f $net.WinHttpProxy) -ForegroundColor Gray
                Write-Host ("  Remote Probe  : {0}" -f $net.ProbeSummary) -ForegroundColor $(if ($net.ActivationTcpOk) { 'Green' } else { 'Yellow' })
                Write-Host '  Active Adapters:' -ForegroundColor Cyan
                foreach ($a in $net.ActiveAdapters) {
                    Write-Host ("    * {0} ({1}) | IP: {2} | GW: {3} | DNS: {4}" -f $a.Name, $a.LinkSpeed, $a.IPv4Address, $a.Gateway, $a.DnsServers) -ForegroundColor White
                }
                Wait-VivaContinue
            }
            '2' { Invoke-VivaNetworkRepair -Action 'FlushDns' | Out-Null; Wait-VivaContinue }
            '3' { Invoke-VivaNetworkRepair -Action 'RenewIp' | Out-Null; Wait-VivaContinue }
            '4' {
                if (-not (Test-VivaIsAdmin)) { $e = Request-VivaElevation -ScriptPath $EntryScriptPath; if ($e.Relaunched) { return 'EXIT' }; Wait-VivaContinue; continue }
                Invoke-VivaNetworkRepair -Action 'ResetWinsock' | Out-Null; Wait-VivaContinue
            }
            '5' {
                if (-not (Test-VivaIsAdmin)) { $e = Request-VivaElevation -ScriptPath $EntryScriptPath; if ($e.Relaunched) { return 'EXIT' }; Wait-VivaContinue; continue }
                Invoke-VivaNetworkRepair -Action 'ResetTcpIp' | Out-Null; Wait-VivaContinue
            }
            '6' {
                if (-not (Test-VivaIsAdmin)) { $e = Request-VivaElevation -ScriptPath $EntryScriptPath; if ($e.Relaunched) { return 'EXIT' }; Wait-VivaContinue; continue }
                Invoke-VivaNetworkRepair -Action 'FullReset' | Out-Null; Wait-VivaContinue
            }
            'R' { $forceRefresh = $true; continue }
            'B' { return 'BACK' }
            '0' { return 'EXIT' }
            'Q' { return 'EXIT' }
            default { Write-VivaStatus -Message 'Invalid selection.' -Type Warning -NoLog; Start-Sleep -Milliseconds 700 }
        }
    }
}

function Show-VivaCleanupMenu {
    param([object]$Snapshot, [string]$EntryScriptPath)

    $forceRefresh = $false
    while ($true) {
        $Snapshot = Get-VivaSystemSnapshot -Refresh:$forceRefresh
        $forceRefresh = $false
        Show-VivaBanner -Snapshot $Snapshot -Subtitle 'Temporary File Cleanup'

        Write-Host '  [1] Preview Reclaimable Space (Safe Read-Only Scan)' -ForegroundColor White
        Write-Host '  [2] Clean User Temp Files (%TEMP%)' -ForegroundColor White
        Write-Host '  [3] Clean User Temp + Windows Temp [Admin]' -ForegroundColor White
        Write-Host '  [4] Clean User/Windows Temp + Windows Update Download Cache [Admin]' -ForegroundColor White
        Write-Host '  [B] Back to Main Menu   [R] Refresh   [0] Exit' -ForegroundColor DarkGray
        Write-Host ''

        $choice = Read-VivaMenuChoice -Prompt '  Select option'
        switch ($choice) {
            '1' {
                $preview = Get-VivaTempCleanupPreview -IncludeSystemTemp -IncludeWindowsUpdateCache
                Write-Host ''
                foreach ($t in $preview.Targets) {
                    Write-Host ("    {0,-32} : {1,8} files | {2}" -f $t.Name, $t.FileCount, $t.ReclaimableText) -ForegroundColor White
                }
                Write-Host ("  Total Reclaimable: {0} ({1} files)" -f $preview.TotalReclaimable, $preview.TotalFiles) -ForegroundColor Cyan
                Wait-VivaContinue
            }
            '2' { Invoke-VivaTempCleanup | Out-Null; Wait-VivaContinue }
            '3' {
                if (-not (Test-VivaIsAdmin)) { $e = Request-VivaElevation -ScriptPath $EntryScriptPath; if ($e.Relaunched) { return 'EXIT' }; Wait-VivaContinue; continue }
                Invoke-VivaTempCleanup -IncludeSystemTemp | Out-Null; Wait-VivaContinue
            }
            '4' {
                if (-not (Test-VivaIsAdmin)) { $e = Request-VivaElevation -ScriptPath $EntryScriptPath; if ($e.Relaunched) { return 'EXIT' }; Wait-VivaContinue; continue }
                Invoke-VivaTempCleanup -IncludeSystemTemp -IncludeWindowsUpdateCache | Out-Null; Wait-VivaContinue
            }
            'R' { $forceRefresh = $true; continue }
            'B' { return 'BACK' }
            '0' { return 'EXIT' }
            'Q' { return 'EXIT' }
            default { Write-VivaStatus -Message 'Invalid selection.' -Type Warning -NoLog; Start-Sleep -Milliseconds 700 }
        }
    }
}

function Show-VivaHardwareScreen {
    param([object]$Snapshot)

    Show-VivaBanner -Snapshot $Snapshot -Subtitle 'Hardware & System Information'
    $hw = Get-VivaHardwareInfo
    $os = Get-VivaOsInfo -IncludeExtendedCim

    Write-Host ("  System       : {0} {1} ({2})" -f $hw.Manufacturer, $hw.Model, $os.DomainOrWorkgroup) -ForegroundColor White
    Write-Host ("  Motherboard  : {0}" -f $hw.Motherboard) -ForegroundColor Gray
    Write-Host ("  BIOS / Boot  : {0} | Firmware: {1} | Secure Boot: {2}" -f $hw.BiosVersion, $hw.FirmwareType, $hw.SecureBoot) -ForegroundColor Gray
    Write-Host ("  TPM          : {0}" -f $hw.TPM) -ForegroundColor Gray
    Write-Host ("  Uptime       : {0}" -f $os.Uptime) -ForegroundColor Gray
    Write-Host ("  Memory       : {0} ({1} module(s), {2})" -f $hw.TotalMemory, $hw.MemoryModules, $hw.MemorySpeed) -ForegroundColor White
    Write-Host ("  Battery      : {0}" -f $hw.Battery) -ForegroundColor Gray
    Write-Host ''
    Write-Host '  Processors:' -ForegroundColor Cyan
    foreach ($c in $hw.Processors) {
        Write-Host ("    * {0} ({1}C / {2}T @ {3} MHz)" -f $c.Name, $c.Cores, $c.LogicalProcessors, $c.MaxClockMHz) -ForegroundColor White
    }
    Write-Host '  Graphics:' -ForegroundColor Cyan
    foreach ($g in $hw.Graphics) {
        Write-Host ("    * {0} (Driver {1}, VRAM {2})" -f $g.Name, $g.DriverVersion, $g.VideoMemory) -ForegroundColor White
    }
    Write-Host '  Fixed Drives:' -ForegroundColor Cyan
    foreach ($d in $hw.Drives) {
        Write-Host ("    * {0} [{1}] {2} | Total: {3} | Free: {4} ({5}%)" -f $d.Drive, $d.Label, $d.FileSystem, $d.TotalSize, $d.FreeSpace, $d.PercentFree) -ForegroundColor White
    }

    Wait-VivaContinue
}

function Show-VivaUpdatesAndLogsMenu {
    param([object]$Snapshot, [string]$EntryScriptPath)

    $forceRefresh = $false
    while ($true) {
        $Snapshot = Get-VivaSystemSnapshot -Refresh:$forceRefresh
        $forceRefresh = $false
        Show-VivaBanner -Snapshot $Snapshot -Subtitle 'Updates, Logs & Privilege Elevation'

        $logDir = Get-VivaLogDirectory
        Write-Host ("  Local Log Directory: {0}" -f $logDir) -ForegroundColor Gray
        Write-Host ''
        Write-Host '  [1] Check for VivaSystem Tools Updates (HTTPS + SHA-256)' -ForegroundColor White
        Write-Host '  [2] Export Sanitized Local Diagnostic Report (JSON)' -ForegroundColor White
        Write-Host '  [3] Open Local Logs Folder in Explorer' -ForegroundColor White
        Write-Host '  [4] Elevate Session to Administrator (UAC)' -ForegroundColor White
        Write-Host '  [B] Back to Main Menu   [R] Refresh   [0] Exit' -ForegroundColor DarkGray
        Write-Host ''

        $choice = Read-VivaMenuChoice -Prompt '  Select option'
        switch ($choice) {
            '1' {
                Import-VivaModule -ModuleName 'Viva.Updater'
                $upd = Test-VivaUpdate
                $type = if (-not $upd.Success) { 'Warning' } elseif ($upd.UpdateAvailable) { 'Info' } else { 'Success' }
                Write-VivaStatus -Message $upd.Message -Type $type
                if ($upd.UpdateAvailable) {
                    Write-Host ("    Download URL : {0}" -f $upd.DownloadUrl) -ForegroundColor Cyan
                    Write-Host ("    SHA-256      : {0}" -f $upd.Sha256) -ForegroundColor Gray
                }
                Wait-VivaContinue
            }
            '2' {
                $bundle = [PSCustomObject]@{
                    GeneratedAt    = (Get-Date).ToString('o')
                    AppVersion     = $Snapshot.Config.version
                    OsInfo         = $Snapshot.OsInfo
                    WindowsLicense = $Snapshot.WindowsLicense
                    DigitalLicense = (Get-VivaDigitalLicenseStatus)
                    OfficeLicense  = $Snapshot.OfficeLicense
                    Hardware       = (Get-VivaHardwareInfo)
                    Network        = (Invoke-VivaNetworkDiagnostics -SkipRemoteProbe)
                }
                $outFile = Export-VivaDiagnosticReport -DiagnosticData $bundle
                Write-VivaStatus -Message "Saved diagnostic report: $outFile" -Type Success
                Wait-VivaContinue
            }
            '3' {
                if (Test-Path -LiteralPath $logDir) {
                    Start-Process explorer.exe -ArgumentList "`"$logDir`""
                } else {
                    Write-VivaStatus -Message 'Log directory does not exist yet.' -Type Warning -NoLog
                }
                Wait-VivaContinue
            }
            '4' {
                $elev = Request-VivaElevation -ScriptPath $EntryScriptPath
                if ($elev.Relaunched) { return 'EXIT' }
                if ($elev.Elevated) { Write-VivaStatus -Message 'Session is already running as Administrator.' -Type Success -NoLog }
                Wait-VivaContinue
            }
            'R' { $forceRefresh = $true; continue }
            'B' { return 'BACK' }
            '0' { return 'EXIT' }
            'Q' { return 'EXIT' }
            default { Write-VivaStatus -Message 'Invalid selection.' -Type Warning -NoLog; Start-Sleep -Milliseconds 700 }
        }
    }
}

function Start-VivaInteractiveConsole {
    <#
    .SYNOPSIS
        Launches the main interactive VIVASVAN BYTE terminal dashboard.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$EntryScriptPath
    )

    $forceRefresh = $false
    while ($true) {
        $snapshot = Get-VivaSystemSnapshot -Refresh:$forceRefresh
        $forceRefresh = $false
        Show-VivaBanner -Snapshot $snapshot -Subtitle 'Main Menu'

        Write-Host '  [1] License & Digital Entitlement Overview (Windows & Office)' -ForegroundColor White
        Write-Host '  [2] Genuine Product Key Installation & Online Activation' -ForegroundColor White
        Write-Host '  [3] Organizational KMS Configuration (Enterprise Only)' -ForegroundColor White
        Write-Host '  [4] Windows Activation Troubleshooter & Error Lookup' -ForegroundColor White
        Write-Host '  [5] Windows System Integrity Repair (SFC & DISM)' -ForegroundColor White
        Write-Host '  [6] Network Diagnostics & Stack Repair' -ForegroundColor White
        Write-Host '  [7] Temporary File Cleanup' -ForegroundColor White
        Write-Host '  [8] Detailed Hardware & System Information' -ForegroundColor White
        Write-Host '  [9] Software Updates, Diagnostic Logs & UAC Elevation' -ForegroundColor White
        Write-Host ''
        Write-Host '  [R] Refresh Status   [0] Exit' -ForegroundColor DarkGray
        Write-Host ''

        $choice = Read-VivaMenuChoice -Prompt '  Enter selection'
        $navResult = 'BACK'

        switch ($choice) {
            '1' { Show-VivaLicenseOverviewMenu -Snapshot $snapshot }
            '2' { $navResult = Show-VivaKeyActivationMenu -Snapshot $snapshot -EntryScriptPath $EntryScriptPath }
            '3' { $navResult = Show-VivaKmsMenu -Snapshot $snapshot -EntryScriptPath $EntryScriptPath }
            '4' { $navResult = Show-VivaTroubleshootMenu -Snapshot $snapshot -EntryScriptPath $EntryScriptPath }
            '5' { $navResult = Show-VivaSystemRepairMenu -Snapshot $snapshot -EntryScriptPath $EntryScriptPath }
            '6' { $navResult = Show-VivaNetworkMenu -Snapshot $snapshot -EntryScriptPath $EntryScriptPath }
            '7' { $navResult = Show-VivaCleanupMenu -Snapshot $snapshot -EntryScriptPath $EntryScriptPath }
            '8' { Show-VivaHardwareScreen -Snapshot $snapshot }
            '9' { $navResult = Show-VivaUpdatesAndLogsMenu -Snapshot $snapshot -EntryScriptPath $EntryScriptPath }
            'R' { $forceRefresh = $true; continue }
            '0' { $navResult = 'EXIT' }
            'Q' { $navResult = 'EXIT' }
            default {
                Write-VivaStatus -Message 'Invalid option. Choose 1-9, R to refresh, or 0 to exit.' -Type Warning -NoLog
                Start-Sleep -Milliseconds 800
            }
        }

        if ($navResult -eq 'EXIT') {
            Write-Host ''
            Write-VivaStatus -Message 'Exiting VIVASVAN BYTE VivaSystem Tools. Goodbye.' -Type Info -Category 'App'
            break
        }
    }
}

Export-ModuleMember -Function @(
    'Show-VivaBanner',
    'Get-VivaSystemSnapshot',
    'Start-VivaInteractiveConsole'
)
