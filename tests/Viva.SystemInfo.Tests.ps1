$root = Split-Path -Path $PSScriptRoot -Parent
Import-Module (Join-Path $root 'src\Modules\Viva.Common.psm1') -Force
Import-Module (Join-Path $root 'src\Modules\Viva.SystemInfo.psm1') -Force

Describe 'Viva.SystemInfo Module (Non-Destructive)' {
    It 'detects Windows OS edition, build, and architecture' {
        $os = Get-VivaOsInfo
        $os.Caption | Should Not BeNullOrEmpty
        $os.BuildNumber | Should BeGreaterThan 10000
        $os.Architecture | Should Not BeNullOrEmpty
        $os.Family | Should Match '^Windows'
    }

    It 'collects local hardware, firmware, and drive inventory' {
        $hw = Get-VivaHardwareInfo
        $hw.Processors.Count | Should BeGreaterThan 0
        $hw.TotalMemory | Should Not BeNullOrEmpty
        $hw.Drives.Count | Should BeGreaterThan 0
        $hw.FirmwareType | Should Not BeNullOrEmpty
    }

    It 'runs local network diagnostics safely without modifying network state' {
        $net = Invoke-VivaNetworkDiagnostics -SkipRemoteProbe
        $net.WinHttpProxy | Should Not BeNullOrEmpty
        $net.ProbeSummary | Should Be 'Skipped'
    }

    It 'previews and cleans an isolated sandbox temp folder without touching real user temp' {
        $sandbox = Join-Path $env:TEMP ("VivaSandboxClean-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
        New-Item -Path $sandbox -ItemType Directory -Force | Out-Null
        try {
            Set-Content -LiteralPath (Join-Path $sandbox 'sample1.tmp') -Value ('A' * 1024)
            New-Item -Path (Join-Path $sandbox 'nested') -ItemType Directory -Force | Out-Null
            Set-Content -LiteralPath (Join-Path $sandbox 'nested\sample2.tmp') -Value ('B' * 2048)

            $preview = Get-VivaTempCleanupPreview -CustomPaths @($sandbox)
            $preview.TotalFiles | Should Be 2
            $preview.TotalBytes | Should BeGreaterThan 3000

            $clean = Invoke-VivaTempCleanup -CustomPaths @($sandbox) -Force
            $clean.Cancelled | Should Be $false
            $clean.DeletedFiles | Should BeGreaterThan 1
            @(Get-ChildItem -LiteralPath $sandbox -Recurse -File).Count | Should Be 0
        } finally {
            if (Test-Path -LiteralPath $sandbox) {
                Remove-Item -LiteralPath $sandbox -Recurse -Force -ErrorAction SilentlyContinue
            }
        }
    }
}
