@echo off
python "%~dp0engine.py" verify %*
if errorlevel 1 echo FAILED
pause
