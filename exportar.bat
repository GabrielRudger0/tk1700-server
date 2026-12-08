@echo off
REM Gera os pacotes do servidor e dos jogadores na pasta Exportar.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Ferramentas\exportar.ps1"
pause
