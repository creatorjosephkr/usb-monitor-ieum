# 이음(ieum) Windows 뷰어

Mac의 **이음(ieum) 송신 모드** 화면과 소리(48kHz 스테레오)를 Windows PC에서 그대로 받아 보는 수신 전용 앱입니다.
기존 Mac 앱은 수정하지 않고 동일한 `IEUM` TCP 프로토콜(기본 포트 `52525`, Bonjour `_ieum-cast._tcp`)로 연동됩니다.

## 실행 방법

1. Windows에 **Python 3.10 이상** 설치
2. Mac에서 `이음` 앱을 **송신 모드**로 실행하고 화면 공유 시작
3. Windows에서 `windows-viewer\run.bat` 더블클릭
   - 같은 Wi-Fi 목록에 Mac이 뜨면 더블클릭해 연결
   - 목록에 안 뜨면 상단 입력란에 Mac IP 주소(예: `192.168.0.10:52525`) 입력 후 `연결` 클릭

## 단일 실행 파일(`.exe`) 빌드

`windows-viewer\build_exe.bat`을 실행하면 `dist\ieum-viewer.exe`가 생성됩니다.

## 단축키

- `F11` 또는 화면 더블클릭: 전체 화면 전환
- `ESC`: 전체 화면 종료
- `Ctrl+S`: 현재 화면 PNG 캡처 (`%USERPROFILE%\Pictures\ieum`)
