# 이음(ieum) Windows 클라이언트

Mac의 **이음(ieum)** 앱과 동일한 `IEUM` TCP 프로토콜(기본 포트 `52525`, Bonjour `_ieum-cast._tcp`)로 **수신(Mac → Windows)** 및 **송신(Windows → Mac)**을 모두 지원합니다.

## 실행 방법

1. Windows에 **Python 3.10 이상** 설치
2. `windows-viewer\run.bat` 더블클릭
3. 상단 탭에서 **수신 모드 (Mac → Windows)** 또는 **송신 모드 (Windows → Mac)** 선택
   - 수신 모드: 목록의 Mac 더블클릭 또는 IP 직접 입력 후 `연결`
   - 송신 모드: 모니터·화질 프리셋 선택 후 `공유 시작` (Mac 이음 수신 모드 목록에 자동 표시)

## 단일 실행 파일(`.exe`) 빌드

`windows-viewer\build_exe.bat`을 실행하면 `dist\ieum-viewer.exe`가 생성됩니다.

## 수신 모드 단축키

- `F11` 또는 화면 더블클릭: 전체 화면 전환
- `ESC`: 전체 화면 종료
- `Ctrl+S`: 현재 화면 PNG 캡처 (`%USERPROFILE%\Pictures\ieum`)
