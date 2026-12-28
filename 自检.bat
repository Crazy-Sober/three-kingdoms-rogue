@echo off
setlocal
rem Run tests\sim.gd and tests\ui_sim.gd without opening a window.
rem PASS in both RESULT lines means OK. Send the whole window text to Claude if anything fails.
set GODOT=C:\Users\oyjyv\Desktop\Godot.exe
set LOG=%TEMP%\sgzz_selfcheck.log
cd /d "%~dp0."

echo ===== 1/2 rules tests\sim.gd =====
del "%LOG%" 2>nul
"%GODOT%" --headless --path . --log-file "%LOG%" -s tests/sim.gd
type "%LOG%"
echo.

echo ===== 2/2 ui tests\ui_sim.gd =====
del "%LOG%" 2>nul
"%GODOT%" --headless --path . --log-file "%LOG%" -s tests/ui_sim.gd
type "%LOG%"
echo.
echo ===== done: both RESULT lines must say PASS =====
pause
