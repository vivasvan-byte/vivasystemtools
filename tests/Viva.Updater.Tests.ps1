$root = Split-Path -Path $PSScriptRoot -Parent
Import-Module (Join-Path $root 'src\Modules\Viva.Common.psm1') -Force
Import-Module (Join-Path $root 'src\Modules\Viva.Updater.psm1') -Force

Describe 'Viva.Updater Module' {
    It 'compares semantic versions accurately' {
        Compare-VivaSemVer -CurrentVersion '1.0.0' -LatestVersion '1.0.0' | Should Be 0
        Compare-VivaSemVer -CurrentVersion '1.0.0' -LatestVersion '1.1.0' | Should Be -1
        Compare-VivaSemVer -CurrentVersion '2.0.0' -LatestVersion '1.9.5' | Should Be 1
    }

    It 'verifies matching SHA-256 checksums and rejects tampered files' {
        $tmpFile = Join-Path $env:TEMP ("VivaHashTest-" + [Guid]::NewGuid().ToString('N').Substring(0, 8) + '.txt')
        try {
            Set-Content -LiteralPath $tmpFile -Value 'VIVASVAN BYTE INTEGRITY TEST' -Encoding UTF8
            $expected = (Get-FileHash -LiteralPath $tmpFile -Algorithm SHA256).Hash

            $ok = Test-VivaFileSha256 -FilePath $tmpFile -ExpectedSha256 $expected
            $ok.IsMatch | Should Be $true

            $bad = Test-VivaFileSha256 -FilePath $tmpFile -ExpectedSha256 ('0' * 64)
            $bad.IsMatch | Should Be $false
        } finally {
            if (Test-Path -LiteralPath $tmpFile) {
                Remove-Item -LiteralPath $tmpFile -Force -ErrorAction SilentlyContinue
            }
        }
    }

    It 'blocks non-HTTPS update checks' {
        $res = Test-VivaUpdate -ManifestUrl 'http://insecure.example.com/manifest.json' -CurrentVersion '1.0.0'
        $res.Success | Should Be $false
        $res.Message | Should Match 'HTTPS'
    }
}
