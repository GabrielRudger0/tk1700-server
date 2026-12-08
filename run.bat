@echo off
REM Forge requires a configured set of both JVM and program arguments.
REM Add custom JVM arguments to the user_jvm_args.txt
REM Add custom program arguments {such as nogui} to this file in the next line before the %* or
REM  pass them to this script directly
REM Apaga os logs da execucao anterior antes de iniciar (so os arquivos de log, nao os crash-reports).
del /q "%~dp0logs\*.log" "%~dp0logs\*.gz" >nul 2>&1
"C:\Program Files\Eclipse Adoptium\jdk-17.0.21.10002-hotspot\bin\java.exe" @user_jvm_args.txt @libraries/net/minecraftforge/forge/1.20.1-47.4.29/win_args.txt %*
pause
