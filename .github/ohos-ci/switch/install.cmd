@echo off
python "%~dp0engine.py" install %*
if errorlevel 1 echo FAILED
pause
