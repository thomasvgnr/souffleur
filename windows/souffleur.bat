@echo off
rem Lance Souffleur sans fenetre de console. Starts Souffleur without a console window.
cd /d "%~dp0"
start "" .venv\Scripts\pythonw -m souffleur
