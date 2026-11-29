@echo off
rem Outil de controle : verifier.bat --aide
cd /d "%~dp0"
.venv\Scripts\python -m souffleur.check %*
