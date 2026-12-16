@echo off
python "%~dp0engine.py" preview %*
if errorlevel 1 echo FAILED
pause

