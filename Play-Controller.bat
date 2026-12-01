@echo off
rem Full game (licence unlocked), Xbox-style controller.
cd /d "%~dp0"
start "" siig.exe --game_data_root="%~dp0..\extracted" --license_mask=1
