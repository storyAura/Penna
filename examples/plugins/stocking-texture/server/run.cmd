@echo off
rem Run the plugin with the stocking tool's own Python (its .venv has torch, SAM and the renderer).
rem Without it, fall back to any python so the plugin can still tell the user what is missing.
set "PY=%PENNA_SETTING_TOOL%\.venv\Scripts\python.exe"
if not exist "%PY%" set "PY=python"
"%PY%" -u "%~dp0main.py"
