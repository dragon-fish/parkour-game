@echo off
set HERE=%~dp0
cd /d "%~dp0..\.."
set PARKOUR_PLAYER_MODEL=df
start "" ".engine\Godot_v4.7.1-stable_win64.exe" --path . --log-file user://poc_one.log --script "%HERE%runner\one.gd"
