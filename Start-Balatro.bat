@echo off
setlocal
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Balatro-Lite.ps1" -Action Start %*
set "rc=%errorlevel%"
pause
exit /b %rc%
