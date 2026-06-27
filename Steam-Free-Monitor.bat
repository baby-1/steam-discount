@echo off
cd /d "%~dp0"
echo ================================================
echo   Steam Game Monitor v4.0
echo   Free + discounted games sorted by price
echo ================================================
echo.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Steam-Free-Monitor.ps1"
