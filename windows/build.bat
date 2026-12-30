@echo off
setlocal
cd /d "%~dp0"
call npm ci
if errorlevel 1 exit /b 1
call npm run build
if errorlevel 1 exit /b 1
echo Installer: dist\LifeOS-Setup-1.3.17-x64.exe
pause
