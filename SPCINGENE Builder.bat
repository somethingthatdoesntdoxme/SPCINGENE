@echo off
rem Updates SPCINGENE from GitHub (quietly; skipped if offline), then opens the Builder GUI.
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0tools\Launch.ps1"
