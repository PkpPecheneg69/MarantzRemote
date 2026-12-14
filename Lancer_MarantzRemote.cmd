@echo off
setlocal
powershell.exe -NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0MarantzRemote.ps1"
if errorlevel 1 (
  echo.
  echo Marantz Remote s'est termine avec une erreur.
  pause
)
endlocal
