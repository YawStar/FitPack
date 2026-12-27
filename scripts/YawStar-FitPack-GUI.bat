@echo off
rem YawStar FitPack GUI launcher - double-click to run without a console window.
start "" powershell.exe -STA -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%~dp0YawStar-FitPack-GUI.ps1" %*
