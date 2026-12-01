@echo off
rem Full game, keyboard: Space = A/fire, Shift = B/back, A/D = move,
rem arrows = d-pad, Escape = Start/pause.
cd /d "%~dp0"
start "" siig.exe --game_data_root="%~dp0..\extracted" --license_mask=1 --mnk_mode=true
