#requires -Version 5.1
<#
.SYNOPSIS
    Builds production release packages, manifest.json, SHA256SUMS.txt, and syncs website release assets.
#>
[CmdletBinding()]
param(
    [string]$BaseUrl
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$projectRoot = Split-Path -Path $PSScriptRoot -Parent
$configPath = Join-Path -Path $projectRoot -ChildPath 'config\viva-config.json'
$config = Get-Content -LiteralPath $configPath -Raw -Encoding UTF8 | ConvertFrom-Json

$version = [string]$config.version
if ([string]::IsNullOrWhiteSpace($BaseUrl)) {
    $BaseUrl = ([string]$config.urls.websiteBaseUrl).TrimEnd('/')
} else {
    $BaseUrl = $BaseUrl.TrimEnd('/')
}

$distDir = Join-Path -Path $projectRoot -ChildPath 'dist'
$siteReleasesDir = Join-Path -Path $projectRoot -ChildPath 'site\releases'
$stageDir = Join-Path -Path $distDir -ChildPath '_stage'

foreach ($dir in @($distDir, $siteReleasesDir)) {
    if (-not (Test-Path -LiteralPath $dir)) {
        New-Item -Path $dir -ItemType Directory -Force | Out-Null
    }
}

if (Test-Path -LiteralPath $stageDir) {
    Remove-Item -LiteralPath $stageDir -Recurse -Force
}
New-Item -Path $stageDir -ItemType Directory -Force | Out-Null

# Stage clean release payload
Copy-Item -LiteralPath (Join-Path $projectRoot 'VivaSystemTools.bat') -Destination $stageDir
Copy-Item -LiteralPath (Join-Path $projectRoot 'README.md') -Destination $stageDir
Copy-Item -LiteralPath (Join-Path $projectRoot 'LICENSE') -Destination $stageDir
Copy-Item -LiteralPath (Join-Path $projectRoot 'CHANGELOG.md') -Destination $stageDir
Copy-Item -LiteralPath (Join-Path $projectRoot 'src') -Destination (Join-Path $stageDir 'src') -Recurse

$stageConfigDir = Join-Path -Path $stageDir -ChildPath 'config'
New-Item -Path $stageConfigDir -ItemType Directory -Force | Out-Null
Copy-Item -LiteralPath $configPath -Destination (Join-Path $stageConfigDir 'viva-config.json')

$zipName = "VivaSystemTools-v$version.zip"
$zipPath = Join-Path -Path $distDir -ChildPath $zipName
if (Test-Path -LiteralPath $zipPath) {
    Remove-Item -LiteralPath $zipPath -Force
}

Compress-Archive -Path (Join-Path $stageDir '*') -DestinationPath $zipPath -CompressionLevel Optimal
Remove-Item -LiteralPath $stageDir -Recurse -Force

$zipHash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToUpperInvariant()
$zipSize = (Get-Item -LiteralPath $zipPath).Length

$manifest = [ordered]@{
    brand        = [string]$config.brand
    productName  = [string]$config.productName
    version      = $version
    channel      = [string]$config.releaseChannel
    releaseDate  = (Get-Date -Format 'yyyy-MM-dd')
    minOsBuild   = 10240
    architecture = 'x64'
    fileName     = $zipName
    sizeBytes    = $zipSize
    downloadPath = "/releases/$zipName"
    downloadUrl  = "$BaseUrl/releases/$zipName"
    sha256       = $zipHash
    releaseNotes = "VIVASVAN BYTE VivaSystem Tools v$version initial production release."
}

$utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$manifestPath = Join-Path -Path $distDir -ChildPath 'manifest.json'
[System.IO.File]::WriteAllText($manifestPath, ($manifest | ConvertTo-Json -Depth 4), $utf8NoBom)

# Copy standalone launcher script and record checksums
$getScriptSrc = Join-Path -Path $projectRoot -ChildPath 'scripts\get.ps1'
$getScriptSite = Join-Path -Path $projectRoot -ChildPath 'site\get.ps1'
Copy-Item -LiteralPath $getScriptSrc -Destination $getScriptSite -Force

$getHash = (Get-FileHash -LiteralPath $getScriptSrc -Algorithm SHA256).Hash.ToUpperInvariant()

$sumsContent = @(
    "$zipHash  $zipName",
    "$getHash  get.ps1"
) -join "`r`n"
$sumsPath = Join-Path -Path $distDir -ChildPath 'SHA256SUMS.txt'
[System.IO.File]::WriteAllText($sumsPath, $sumsContent, $utf8NoBom)

# Sync release artifacts into site/releases for Cloudflare Pages direct distribution
Copy-Item -LiteralPath $zipPath -Destination (Join-Path $siteReleasesDir $zipName) -Force
Copy-Item -LiteralPath $manifestPath -Destination (Join-Path $siteReleasesDir 'manifest.json') -Force
Copy-Item -LiteralPath $sumsPath -Destination (Join-Path $siteReleasesDir 'SHA256SUMS.txt') -Force

Write-Host "[+] Built release: $zipPath ($zipSize bytes)" -ForegroundColor Green
Write-Host "[+] SHA-256      : $zipHash" -ForegroundColor Cyan
Write-Host "[+] Synced to    : $siteReleasesDir and $getScriptSite" -ForegroundColor Green
