$root = Split-Path -Path $PSScriptRoot -Parent
Import-Module (Join-Path $root 'src\Modules\Viva.Common.psm1') -Force

Describe 'Viva.Common Module' {
    It 'loads valid project configuration with VIVASVAN BYTE brand' {
        $cfg = Get-VivaConfig -Refresh
        $cfg.brand | Should Be 'VIVASVAN BYTE'
        $cfg.productName | Should Be 'VivaSystem Tools'
        $cfg.version | Should Not BeNullOrEmpty
        $cfg.security.allowTelemetry | Should Be $false
        $cfg.security.verifySha256 | Should Be $true
    }

    It 'masks 25-character product keys in logs and diagnostic output' {
        $raw = 'Installing key BCDFG-HJKMP-QRTVW-XY234-6789B for Windows'
        $masked = Protect-VivaSensitiveText -Text $raw
        $masked | Should Not Match 'BCDFG-HJKMP'
        $masked | Should Match '\*{5}-\*{5}-\*{5}-\*{5}-6789B'
    }

    It 'validates genuine 5x5 product key formats and rejects malformed keys' {
        $good = Test-VivaProductKeyFormat -ProductKey 'bcdfg-hjkmp-qrtvw-xy234-6789b'
        $good.IsValid | Should Be $true
        $good.IsStrictMicrosoftCharset | Should Be $true
        $good.NormalizedKey | Should Be 'BCDFG-HJKMP-QRTVW-XY234-6789B'

        $bad = Test-VivaProductKeyFormat -ProductKey 'INVALID-KEY'
        $bad.IsValid | Should Be $false

        $nonStrict = Test-VivaProductKeyFormat -ProductKey 'AAAAA-BBBBB-CCCCC-DDDDD-EEEEE'
        $nonStrict.IsValid | Should Be $true
        $nonStrict.IsStrictMicrosoftCharset | Should Be $false
    }

    It 'validates KMS hostnames and rejects shell injection characters' {
        (Test-VivaKmsHostFormat -KmsHost 'kms.corp.example.com' -Port 1688).IsValid | Should Be $true
        (Test-VivaKmsHostFormat -KmsHost '10.0.0.50' -Port 1688).IsValid | Should Be $true
        (Test-VivaKmsHostFormat -KmsHost 'kms.corp;whoami' -Port 1688).IsValid | Should Be $false
        (Test-VivaKmsHostFormat -KmsHost 'kms.corp' -Port 70000).IsValid | Should Be $false
    }

    It 'enforces HTTPS URLs and allows HTTP only for loopback development addresses' {
        Test-VivaHttpsUrl -Url 'https://vivasystemtools.pages.dev/releases/manifest.json' | Should Be $true
        Test-VivaHttpsUrl -Url 'http://vivasystemtools.pages.dev/releases/manifest.json' | Should Be $false
        Test-VivaHttpsUrl -Url 'not-a-url' | Should Be $false

        Test-VivaAllowedReleaseUrl -Url 'https://vivasystemtools.pages.dev/releases/manifest.json' | Should Be $true
        Test-VivaAllowedReleaseUrl -Url 'http://127.0.0.1:8788/releases/manifest.json' | Should Be $true
        Test-VivaAllowedReleaseUrl -Url 'http://localhost:8788/releases/manifest.json' | Should Be $true
        Test-VivaAllowedReleaseUrl -Url 'http://vivasystemtools.pages.dev/releases/manifest.json' | Should Be $false
        Test-VivaAllowedReleaseUrl -Url 'http://192.168.1.50:8788/releases/manifest.json' | Should Be $false
    }

    It 'formats byte sizes accurately' {
        Format-VivaByteSize -Bytes 512 | Should Be '512 B'
        Format-VivaByteSize -Bytes 2048 | Should Be '2.00 KB'
        Format-VivaByteSize -Bytes 1048576 | Should Be '1.00 MB'
    }

    It 'writes masked log entries and exports sanitized diagnostic JSON in an isolated directory' {
        $tempLogDir = Join-Path $env:TEMP ("VivaTestLogs-" + [Guid]::NewGuid().ToString('N').Substring(0, 8))
        try {
            $logPath = Initialize-VivaLogging -LogDirectory $tempLogDir
            Write-VivaLog -Message 'Test key BCDFG-HJKMP-QRTVW-XY234-6789B' -Level 'INFO' -Category 'Test' | Out-Null
            $content = Get-Content -LiteralPath $logPath -Raw
            $content | Should Match '\*{5}-\*{5}-\*{5}-\*{5}-6789B'
            $content | Should Not Match 'BCDFG-HJKMP'

            $jsonPath = Export-VivaDiagnosticReport -DiagnosticData @{ Key = 'BCDFG-HJKMP-QRTVW-XY234-6789B' } -OutputDirectory $tempLogDir
            Test-Path -LiteralPath $jsonPath | Should Be $true
            (Get-Content -LiteralPath $jsonPath -Raw) | Should Not Match 'BCDFG-HJKMP'
        } finally {
            if (Test-Path -LiteralPath $tempLogDir) {
                Remove-Item -LiteralPath $tempLogDir -Recurse -Force -ErrorAction SilentlyContinue
            }
            Initialize-VivaLogging | Out-Null
        }
    }
}
