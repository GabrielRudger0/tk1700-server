@echo off
rem Gera dist\AtualizadorTK1700.exe (servidor) e dist\AtualizadorModpack.exe (modpack).
rem Precisa de Python 3.10+ (internet na primeira vez). Os icones saem de icones\gerar_icones.py.
cd /d "%~dp0"
python -m venv .venv_build
".venv_build\Scripts\python.exe" -m pip install -q pyinstaller pillow
".venv_build\Scripts\python.exe" icones\gerar_icones.py
".venv_build\Scripts\python.exe" -m PyInstaller --onefile --console --icon icones\servidor.ico --name AtualizadorTK1700 atualizador.py
".venv_build\Scripts\python.exe" -m PyInstaller --onefile --console --icon icones\modpack.ico --name AtualizadorModpack atualizador.py
echo.
echo Pronto: dist\AtualizadorTK1700.exe e dist\AtualizadorModpack.exe
pause
