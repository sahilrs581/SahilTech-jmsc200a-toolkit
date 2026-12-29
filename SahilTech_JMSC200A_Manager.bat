@echo off
setlocal
title Sahil Tech - JMSC200A Master Toolkit (Portable)
color 0A

set "SCRIPT_DIR=%~dp0"
set "HELPER=%SCRIPT_DIR%scripts\sahil_tech_helper.ps1"

if not exist "%HELPER%" (
    echo [ERROR] Missing scripts\sahil_tech_helper.ps1
    echo Make sure you extracted the entire Sahil Tech JMSC200A Master Toolkit folder.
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
