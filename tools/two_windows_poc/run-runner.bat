@echo off
set HERE=%~dp0
cd /d "%~dp0..\.."
set PARKOUR_PLAYER_MODEL=df
powershell -NoProfile -Command "Start-Process -WindowStyle Hidden -FilePath '%CD%\.engine\Godot_v4.7.1-stable_win64.exe' -WorkingDirectory '%CD%' -ArgumentList '--path . --log-file user://poc_stage.log --script \"%HERE%runner\stage.gd\" -- %POC_ARGS%'"
