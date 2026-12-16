@echo off
python "%~dp0engine.py" rollback %*
if errorlevel 1 echo FAILED
pause
