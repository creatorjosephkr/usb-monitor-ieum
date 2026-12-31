@echo off
chcp 65001 >nul
cd /d "%~dp0"

if not exist ".venv\Scripts\python.exe" (
    echo [ieum] 가상환경 생성 중...
    python -m venv .venv
)

call ".venv\Scripts\activate.bat"
echo [ieum] 패키지 확인 및 설치 중...
python -m pip install --upgrade pip >nul
pip install -r requirements.txt

echo [ieum] Windows 뷰어 실행 중...
python ieum_viewer.py
