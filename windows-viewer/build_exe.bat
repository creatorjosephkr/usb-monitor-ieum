@echo off
chcp 65001 >nul
cd /d "%~dp0"

if not exist ".venv\Scripts\python.exe" (
    python -m venv .venv
)

call ".venv\Scripts\activate.bat"
pip install -r requirements.txt pyinstaller

pyinstaller --noconfirm --onefile --windowed ^
    --name "ieum-viewer" ^
    --icon "icon.ico" ^
    --add-data "icon.ico;." ^
    --add-data "icon.png;." ^
    --collect-all av ^
    ieum_viewer.py

echo.
echo [완료] dist\ieum-viewer.exe 생성됨
pause
