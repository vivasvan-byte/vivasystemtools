# AGENTS.md — Repository Guide for Coding Agents

## Overview
This repository implements **VIVASVAN BYTE — VivaSystem Tools**, a lightweight, local-first Windows 10/11 x64 system management and genuine Microsoft licensing utility.

## Tech Stack & Compatibility
- **Runtime**: Windows PowerShell 5.1+ (strictly maintain 5.1 compatibility; do not require PowerShell 7-only syntax such as `??`, `?.`, or ternary `?:`).
- **Batch**: `VivaSystemTools.bat` wraps `src/VivaSystemTools.ps1` with `-NoProfile -ExecutionPolicy Bypass`.
- **Website**: Pure static HTML/CSS/vanilla JS in `site/` for Cloudflare Pages (no bundler, no external CDN assets so strict CSP passes).
- **Tests**: Pester 3.4.0 compatible (`tests/*.Tests.ps1`) + `scripts/Test-Project.ps1`. Note Pester 3.4 syntax uses `Should Be`, `Should Match`, `Should Throw` (not Pester v5 `Should -Be`).

## Strict Security & Compliance Rules
1. **Never** bypass Microsoft licensing, emulate KMS servers, tamper with `sppsvc`/licensing tokens, or include unauthorized keys.
2. **Never** disable Windows Defender, SmartScreen, Firewall, or telemetry/security settings.
3. **Always** mask 25-character product keys (`Protect-VivaSensitiveText`) before logging or exporting reports.
4. **Always** enforce HTTPS for remote manifest/package URLs and verify SHA-256 checksums before execution.
5. **Always** require explicit user confirmation before any system-modifying or destructive operation.
6. **Never** run destructive system operations (live `slmgr /ipk`, `DISM /RestoreHealth`, `netsh winsock reset`, or deleting real user `%TEMP%`) inside automated tests.

## Common Commands
- Run tests: `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\Test-Project.ps1`
- Build release & sync `site/releases/`: `powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\Build-Release.ps1`
- Non-interactive status check: `powershell -NoProfile -ExecutionPolicy Bypass -File .\src\VivaSystemTools.ps1 -Action Status -Json`
