@echo off
rem Opens the SPCINGENE Builder GUI (installs tools, builds, launches the game).
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -File "%~dp0tools\SPCINGENE-Builder.ps1"
