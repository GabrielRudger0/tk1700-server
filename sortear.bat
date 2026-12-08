@echo off
REM Cria um mundo novo em duas etapas. NAO liga o servidor.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Ferramentas\novo_mundo.ps1"
set RESULTADO=%errorlevel%
echo.
if not %RESULTADO%==0 echo Algo deu errado. Veja a mensagem acima.
pause
