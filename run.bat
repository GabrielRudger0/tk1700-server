@echo off
cd /d "%~dp0"
set "JAVA_TK=C:\Program Files\Eclipse Adoptium\jdk-17.0.21.10002-hotspot\bin\java.exe"
if not exist "%JAVA_TK%" set "JAVA_TK=java"
"%JAVA_TK%" @user_jvm_args.txt @libraries/net/minecraftforge/forge/1.20.1-47.4.29/win_args.txt %*
pause
