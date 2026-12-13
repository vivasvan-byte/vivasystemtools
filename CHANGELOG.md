# Changelog

All notable changes to **VIVASVAN BYTE — VivaSystem Tools** are documented in this file.

## [1.0.0] - 2026-12-13

### Added
- Native PowerShell 5.1+ modular architecture (`Viva.Common`, `Viva.SystemInfo`, `Viva.Licensing`, `Viva.Updater`, `Viva.UI`) and `VivaSystemTools.bat` entrypoint for Windows 10/11 x64.
- Interactive color-coded terminal UI with VIVASVAN BYTE ASCII branding, live Windows/Office/privilege status bar, number-based navigation, refresh, back, exit, and UAC elevation flow.
- Automatic OS, edition, architecture, Office (Click-to-Run & MSI), Windows license, Digital License, and UEFI OA3x firmware key detection.
- Genuine product key validation, masked logging, and official activation via `slmgr.vbs` / `ospp.vbs`.
- Authorized organizational KMS host TCP reachability check, configuration, and `/ckms` recovery.
- Windows activation troubleshooter (`sppsvc`, `LicenseManager`, `w32time`, activation endpoint check, SPP event log inspection, and error code catalog).
- System integrity repair (`DISM CheckHealth/ScanHealth/RestoreHealth/StartComponentCleanup` and `sfc /scannow`), network diagnostics/repair, safe temp cleanup with preview, and detailed hardware inventory.
- HTTPS + SHA-256 verified update checker (`Viva.Updater`) and official one-command launcher (`scripts/get.ps1`).
- Release packager (`scripts/Build-Release.ps1`), Pester test suite (`tests/`), and dark-themed Cloudflare Pages website (`site/`).
