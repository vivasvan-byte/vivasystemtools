@echo off
setlocal EnableExtensions

title VIVASVAN BYTE - VivaSystem Tools

set "SCRIPT_DIR=%~dp0"
set "PS_ENTRY=%SCRIPT_DIR%src\VivaSystemTools.ps1"

if not exist "%PS_ENTRY%" (
    echo [X] Error: Entry script not found at "%PS_ENTRY%"
    pause
    exit /b 1
)

where powershell.exe >nul 2>&1
if errorlevel 1 (
    echo [X] Error: Windows PowerShell 5.1 or higher is required.
    pause
    exit /b 1
)

echo [*] Launching VIVASVAN BYTE - VivaSystem Tools...
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%PS_ENTRY%" %*
set "EXIT_CODE=%ERRORLEVEL%"

if not "%EXIT_CODE%"=="0" (
    echo [!] VivaSystem Tools exited with code %EXIT_CODE%.
    pause
)

exit /b %EXIT_CODE%
