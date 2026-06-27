@echo off
cd /d "%~dp0"
echo ================================================
echo   Steam Deals Console v8.0
echo   Make sure Steam store is accessible first!
echo ================================================
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Steam-Deals.ps1"
pause
