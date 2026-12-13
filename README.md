# VIVASVAN BYTE — VivaSystem Tools

A lightweight, portable, independent Windows 10 and Windows 11 x64 system management, diagnostics, repair, and genuine Microsoft licensing utility built from scratch in native PowerShell and Batch.

---

## Core Features

- **System & OS Detection**: Automatic Windows 10/11 edition, DisplayVersion, build/UBR, architecture, and domain/workgroup detection.
- **Windows & Office Licensing**:
  - Microsoft Office installation detection (Click-to-Run, MSI, and `ospp.vbs`).
  - Windows and Office license status checking via CIM `SoftwareLicensingProduct`.
  - Digital license and firmware UEFI OA3x MSDM key detection.
  - Genuine 25-character product key installation and online activation via official `slmgr.vbs` / `ospp.vbs`.
  - Authorized organizational KMS host testing (`TCP 1688`), configuration, and recovery (`/ckms`).
  - Activation troubleshooter (`sppsvc`, `LicenseManager`, `w32time`, endpoint reachability, SPP event log scan, error code lookup).
- **Maintenance & Diagnostics**:
  - Windows system integrity repair via DISM (`CheckHealth`, `ScanHealth`, `RestoreHealth`, `StartComponentCleanup`) and `sfc /scannow`.
  - Network diagnostics (adapters, IP/DNS, WinHTTP proxy, endpoint probe) and user-confirmed stack repair (`FlushDns`, `RenewIp`, `ResetWinsock`, `ResetTcpIp`).
  - Safe temporary file cleanup with read-only space preview and graceful handling of locked files.
  - Detailed hardware inventory (CPU, RAM, GPU, motherboard, BIOS/UEFI, Secure Boot, TPM, drives, battery).
- **Security & Distribution**:
  - Zero telemetry, zero hidden services, no Windows Defender disabling.
  - Sensitive product keys masked in all local logs and exported diagnostic JSON reports.
  - HTTPS + SHA-256 verified update checker and one-command launcher (`scripts/get.ps1`).
  - Ready-to-deploy dark-themed documentation and release website in `site/` for Cloudflare Pages.

---

## Quick Start

### Option 1: Portable Local Execution (Recommended)

Double-click `VivaSystemTools.bat` or run from PowerShell:

```powershell
.\VivaSystemTools.bat
```

Or run non-interactive CLI actions:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\src\VivaSystemTools.ps1 -Action Status
powershell -NoProfile -ExecutionPolicy Bypass -File .\src\VivaSystemTools.ps1 -Action Info
powershell -NoProfile -ExecutionPolicy Bypass -File .\src\VivaSystemTools.ps1 -Action TempPreview
powershell -NoProfile -ExecutionPolicy Bypass -File .\src\VivaSystemTools.ps1 -Action ExportDiagnostics
```

### Option 2: Verified Download, Inspect & Launch (Recommended)

Download `get.ps1`, inspect its contents, then launch with `-BaseUrl` set to the active mirror (HTTPS in production; loopback `http://127.0.0.1:8788` is permitted for local development):

```powershell
$vivaGet = "$env:TEMP\viva-get.ps1"
Invoke-WebRequest "https://vivasystemtools.pages.dev/get.ps1" -OutFile $vivaGet -UseBasicParsing
Get-Content $vivaGet
powershell -NoProfile -ExecutionPolicy Bypass -File $vivaGet -BaseUrl "https://vivasystemtools.pages.dev"
```

### Option 3: Quick-Launch (Optional)

```powershell
irm "https://vivasystemtools.pages.dev/get.ps1" | iex
```

`get.ps1` automatically configures the base URL from the command invocation (supporting both localhost and production), retrieves `manifest.json`, downloads the release ZIP, verifies its SHA-256 checksum, and requests explicit user confirmation before extracting or running.

---

## Project Structure

```text
F:\VivaSystemTools\
├── VivaSystemTools.bat              # Native Batch launcher
├── config\viva-config.json          # Configurable URLs, version, and logging settings
├── src\
│   ├── VivaSystemTools.ps1          # Main CLI & TUI entrypoint
│   └── Modules\
│       ├── Viva.Common.psm1         # Config, logging, masking, validation, UAC elevation
│       ├── Viva.SystemInfo.psm1     # OS, hardware, SFC/DISM, network, temp cleanup
│       ├── Viva.Licensing.psm1      # Windows/Office licensing, KMS, troubleshooter
│       ├── Viva.Updater.psm1        # HTTPS update check & SHA-256 verification
│       └── Viva.UI.psm1             # VIVASVAN BYTE terminal UI
├── scripts\
│   ├── get.ps1                      # Official verified HTTPS + SHA-256 launcher
│   ├── Build-Release.ps1            # Builds ZIP, manifest.json, SHA256SUMS.txt, syncs site/
│   └── Test-Project.ps1             # Runs Pester suite & static integrity checks
├── tests\                           # Automated Pester test suite
├── site\                            # Cloudflare Pages static documentation & release site
└── dist\                            # Built release artifacts
```

---

## Testing & Building Releases

Run the automated test suite (safe, non-destructive):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\Test-Project.ps1
```

Build the release package and sync `site/releases/` (pass `-BaseUrl` for custom domains):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\Build-Release.ps1
```

---

## License

MIT License — Copyright (c) 2026 VIVASVAN BYTE. See [LICENSE](LICENSE).
