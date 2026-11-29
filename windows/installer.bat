@echo off
rem Installe Souffleur pour Windows dans un environnement Python a part (dossier .venv).
rem Installs Souffleur for Windows in its own Python environment (.venv folder).
cd /d "%~dp0"
where py >nul 2>nul || (echo Python 3.10 ou plus est necessaire : https://www.python.org/downloads/ & pause & exit /b 1)
py -3 -m venv .venv || (pause & exit /b 1)
.venv\Scripts\python -m pip install --upgrade pip
.venv\Scripts\python -m pip install -r requirements.txt || (pause & exit /b 1)
.venv\Scripts\python -m souffleur.check --init
echo.
echo Installe. Lance Souffleur avec souffleur.bat
pause
