@echo off
setlocal
title Sahil Tech - JMSC200A Master Toolkit (Portable)
color 0A

set "SCRIPT_DIR=%~dp0"
set "HELPER=%SCRIPT_DIR%scripts\sahil_tech_helper.ps1"
set "RAW_BASE=https://raw.githubusercontent.com/sahilrs581/SahilTech-jmsc200a-toolkit/main"

if not exist "%HELPER%" (
    echo [*] First-time setup: downloading scripts\sahil_tech_helper.ps1 from GitHub...
    if not exist "%SCRIPT_DIR%scripts" mkdir "%SCRIPT_DIR%scripts"
    if not exist "%SCRIPT_DIR%release" mkdir "%SCRIPT_DIR%release"
    powershell -NoProfile -ExecutionPolicy Bypass -Command "try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; Invoke-WebRequest -Uri '%RAW_BASE%/scripts/sahil_tech_helper.ps1' -OutFile '%HELPER%' -UseBasicParsing; if (-not (Test-Path '%SCRIPT_DIR%release\sha256sums.txt')) { Invoke-WebRequest -Uri '%RAW_BASE%/release/sha256sums.txt' -OutFile '%SCRIPT_DIR%release\sha256sums.txt' -UseBasicParsing } } catch { Write-Host ('[ERROR] ' + $_.Exception.Message); exit 1 }"
)

if not exist "%HELPER%" (
    echo [ERROR] Could not find or download scripts\sahil_tech_helper.ps1
    echo Please check your internet connection, or click Code -^> Download ZIP on GitHub and extract the full folder.
    pause
    exit /b 1
)

powershell -NoProfile -ExecutionPolicy Bypass -File "%HELPER%" -Action menu
set "RC=%ERRORLEVEL%"

if not "%RC%"=="0" (
    echo.
    echo [NOTE] Sahil Tech Toolkit exited with code %RC%.
    pause
)

endlocal
exit /b %RC%
