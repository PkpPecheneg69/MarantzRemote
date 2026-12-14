@echo off
setlocal
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0Construire_EXE.ps1"
if errorlevel 1 (
  echo.
  echo La creation de MarantzRemote.exe a echoue.
  pause
) else (
  echo.
  echo MarantzRemote.exe est pret.
  pause
)
endlocal
