$root = Split-Path -Path $PSScriptRoot -Parent
Import-Module (Join-Path $root 'src\Modules\Viva.Common.psm1') -Force
Import-Module (Join-Path $root 'src\Modules\Viva.Updater.psm1') -Force

Describe 'Website, Release Package, and Security Static Checks' {
    It 'contains all required repository documentation and entrypoints' {
        Test-Path -LiteralPath (Join-Path $root 'README.md') | Should Be $true
        Test-Path -LiteralPath (Join-Path $root 'LICENSE') | Should Be $true
        Test-Path -LiteralPath (Join-Path $root 'CHANGELOG.md') | Should Be $true
        Test-Path -LiteralPath (Join-Path $root 'AGENTS.md') | Should Be $true
        Test-Path -LiteralPath (Join-Path $root 'VivaSystemTools.bat') | Should Be $true
        Test-Path -LiteralPath (Join-Path $root 'src\VivaSystemTools.ps1') | Should Be $true
        Test-Path -LiteralPath (Join-Path $root 'scripts\get.ps1') | Should Be $true
    }

    It 'contains all Cloudflare Pages website files and required sections' {
        $siteDir = Join-Path $root 'site'
        Test-Path -LiteralPath (Join-Path $siteDir 'index.html') | Should Be $true
        Test-Path -LiteralPath (Join-Path $siteDir '404.html') | Should Be $true
        Test-Path -LiteralPath (Join-Path $siteDir '_headers') | Should Be $true
        Test-Path -LiteralPath (Join-Path $siteDir '_redirects') | Should Be $true
        Test-Path -LiteralPath (Join-Path $siteDir 'get.ps1') | Should Be $true
        Test-Path -LiteralPath (Join-Path $siteDir 'assets\config.js') | Should Be $true
        Test-Path -LiteralPath (Join-Path $siteDir 'assets\styles.css') | Should Be $true
        Test-Path -LiteralPath (Join-Path $siteDir 'assets\app.js') | Should Be $true

        $html = Get-Content -LiteralPath (Join-Path $siteDir 'index.html') -Raw -Encoding UTF8
        $html | Should Match 'VIVASVAN BYTE'
        $html | Should Match 'id="features"'
        $html | Should Match 'id="install"'
        $html | Should Match 'id="documentation"'
        $html | Should Match 'id="troubleshooting"'
        $html | Should Match 'id="security"'
        $html | Should Match 'id="changelog"'
        $html | Should Match 'github'
        $html | Should Match 'irm\s+.*\s*\|\s*iex'
        $html | Should Match 'Download, Inspect'
        $html | Should Match 'Recommended'
        $html | Should Match '-BaseUrl'

        $appJs = Get-Content -LiteralPath (Join-Path $siteDir 'assets\app.js') -Raw -Encoding UTF8
        $appJs | Should Match 'quickLaunchCmd'
        $appJs | Should Match '-BaseUrl'

        $css = Get-Content -LiteralPath (Join-Path $siteDir 'assets\styles.css') -Raw -Encoding UTF8
        $css | Should Not Match 'white-space:\s*nowrap'
        $css | Should Match '#FFFFFF'
        $css | Should Match '#F0F7FF'
        $css | Should Match '#DBEAFE'
        $css | Should Match '#2563EB'
        $css | Should Match '#1E293B'
        $css | Should Not Match 'linear-gradient|radial-gradient'
    }

    It 'has built valid release artifacts in dist and site/releases matching SHA-256' {
        $cfg = Get-VivaConfig
        $zipName = "VivaSystemTools-v$($cfg.version).zip"
        $distZip = Join-Path $root "dist\$zipName"
        $siteZip = Join-Path $root "site\releases\$zipName"
        $manifestPath = Join-Path $root 'site\releases\manifest.json'

        Test-Path -LiteralPath $distZip | Should Be $true
        Test-Path -LiteralPath $siteZip | Should Be $true
        Test-Path -LiteralPath $manifestPath | Should Be $true

        $manifest = Get-Content -LiteralPath $manifestPath -Raw -Encoding UTF8 | ConvertFrom-Json
        $manifest.version | Should Be $cfg.version
        $manifest.downloadPath | Should Be "/releases/$zipName"
        (Test-VivaFileSha256 -FilePath $distZip -ExpectedSha256 $manifest.sha256).IsMatch | Should Be $true
        (Test-VivaFileSha256 -FilePath $siteZip -ExpectedSha256 $manifest.sha256).IsMatch | Should Be $true
    }

    It 'rejects non-loopback HTTP URLs in get.ps1' {
        $getPs1 = Join-Path $root 'scripts\get.ps1'
        $threw = $false
        $errText = ''
        try {
            & $getPs1 -BaseUrl 'http://vivasystemtools.pages.dev' -VerifyOnly | Out-Null
        } catch {
            $threw = $true
            $errText = $_.Exception.Message
        }
        $threw | Should Be $true
        $errText | Should Match 'Security policy'
    }

    It 'respects Group Policy and never permanently alters system or user execution policy in get.ps1' {
        $getContent = Get-Content -LiteralPath (Join-Path $root 'scripts\get.ps1') -Raw -Encoding UTF8
        $getContent | Should Match 'MachinePolicy'
        $getContent | Should Match 'UserPolicy'
        $getContent | Should Not Match 'Set-ExecutionPolicy'
    }

    It 'parses all PowerShell scripts and modules with zero syntax errors' {
        $psFiles = Get-ChildItem -Path $root -Include *.ps1, *.psm1 -Recurse -File
        foreach ($f in $psFiles) {
            $tokens = $null
            $errors = $null
            [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors) | Out-Null
            $errors.Count | Should Be 0
        }
    }
}
