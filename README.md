<div align="center">
  <img src="icon_128x128.png" alt="ieum icon" />
  <h1>이음 (ieum)</h1>
  <p><strong>USB HDMI 캡처보드 모니터 &amp; Mac ↔ Mac / Mac ↔ Windows Wi-Fi 실시간 화면·소리 공유 도구</strong></p>
  <p><strong>USB HDMI Capture Monitor &amp; Real-Time Wi-Fi Screen/Audio Sharing for Mac &amp; Windows</strong></p>
  <p>
    <a href="https://github.com/creatorjosephkr/usb-monitor-ieum/releases/latest">최신 릴리즈 / Latest Release</a> ·
    <a href="https://blog.naver.com/josephk1010">개발자 블로그 / Blog</a> ·
    <a href="https://www.paypal.com/paypalme/tech1010?locale.x=ko_KR&country.x=KR">후원하기 / Donate</a>
  </p>
</div>

---

## 한국어

### 소개

**이음(ieum)**은 USB HDMI 캡처보드를 통해 외부 기기(Mac mini, Windows PC, 게임 콘솔 등)의 화면과 소리를 Mac에서 바로 보고 녹화할 수 있는 무료 macOS 앱입니다.
또한 같은 Wi-Fi 네트워크에서 **`IEUM` TCP 프로토콜(포트 `52525`, Bonjour `_ieum-cast._tcp`)**을 사용해 **Mac ↔ Mac** 및 **Mac ↔ Windows** 간 실시간 화면·소리 송수신을 지원합니다.

### 주요 기능

- **USB HDMI 캡처보드 모니터링**: 720p / 1080p / 4K, 30fps / 60fps 프리셋, 비압축 YUV / MJPEG 선택, 스마트 포맷 매칭
- **실시간 Wi-Fi 화면·소리 공유 (송신/수신 모드 전환)**
  - **Mac ↔ Mac**: `ScreenCaptureKit` 캡처, `VideoToolbox` 하드웨어 H.264 저지연 인코딩/디코딩, 48kHz 스테레오 오디오
  - **Mac ↔ Windows**: `windows-viewer/` 클라이언트를 통해 **수신(Mac → Windows)** 및 **송신(Windows → Mac)** 양방향 지원
- **메뉴 바 제어 (`제어` / `보기` / 앱 메뉴)**
  - `이음 소개` 패널(아이콘·이름·버전·소개), 개발자 블로그, GitHub 저장소, 후원하기
  - 연결 장치 선택, 연결 대상 검색, 수신/송신모드 전환, 화질 변경, 화면 캡처, 영상 녹화
  - 전체 화면 전환(`Cmd+F`), 모드 선택 화면(`Cmd+Shift+M`)
- **화면 보정 및 녹화**: 실시간 밝기/명암비/채도/감마/블랙 레벨 보정, Fit/Fill 모드, PNG 캡처(`~/Pictures/ieum`), H.264 + AAC MP4 녹화
- **편의 기능**: 로그인 시 자동 실행(`SMAppService`), 자동 모드 전환, 송신 설정 기억, Wi-Fi 자동 재연결
- **Apple 공증 배포**: Developer ID 서명 및 Hardened Runtime 적용

### 요구 사항

- **macOS 앱**: macOS 13 이상, UVC 방식 USB HDMI 캡처보드(HDMI 입력 사용 시)
- **Windows 클라이언트**: Windows 10/11, Python 3.10 이상 (`windows-viewer/run.bat` 실행 시 의존성 자동 설치)

### 설치 및 실행

#### macOS

1. [GitHub Releases](https://github.com/creatorjosephkr/usb-monitor-ieum/releases/latest)에서 CPU에 맞는 DMG를 다운로드합니다.
   - Apple Silicon: `ieum-v1.8.1-macOS-ARM.dmg`
   - Intel: `ieum-v1.8.1-macOS-intel.dmg`
2. DMG를 열고 `이음.app`을 `Applications` 폴더로 이동합니다.
3. 앱 실행 후 카메라·마이크·로컬 네트워크 권한을 허용합니다.

#### Windows (`windows-viewer/`)

1. [GitHub Releases](https://github.com/creatorjosephkr/usb-monitor-ieum/releases/latest)에서 `ieum-v1.8.1-windows-setup.exe`를 다운로드해 설치합니다.
2. `run.bat`을 더블클릭하면 가상환경 생성·패키지 설치 후 앱이 실행됩니다.
3. **수신 모드 (Mac → Windows)** 또는 **송신 모드 (Windows → Mac)** 탭을 선택해 사용합니다.
   - 단일 `.exe` 빌드가 필요하면 `build_exe.bat`을 실행합니다.

### 빌드 명령어 (개발용)

```bash
# macOS 테스트용 ARM 앱 빌드
make app-arm

# macOS 배포용 ARM + Intel DMG 빌드 및 서명
make dmg
```

---

## English

### Overview

**ieum** is a free macOS monitor app that lets you view and record video and audio from external HDMI devices (Mac mini, Windows PC, game consoles, etc.) through a USB HDMI capture card.
It also supports real-time screen and audio streaming over your local Wi-Fi network using the **`IEUM` TCP protocol (port `52525`, Bonjour `_ieum-cast._tcp`)** for both **Mac ↔ Mac** and **Mac ↔ Windows** workflows.

### Key Features

- **USB HDMI Capture Monitoring**: 720p / 1080p / 4K, 30fps / 60fps presets, Uncompressed YUV / MJPEG selection, and smart format matching
- **Real-Time Wi-Fi Screen & Audio Sharing (Sender / Receiver Modes)**
  - **Mac ↔ Mac**: `ScreenCaptureKit` capture, low-latency hardware H.264 encode/decode via `VideoToolbox`, and 48kHz stereo audio
  - **Mac ↔ Windows**: Full bidirectional support via `windows-viewer/` — **Receive (Mac → Windows)** and **Send (Windows → Mac)**
- **Menu Bar Controls (`Control` / `View` / App Menu)**
  - `About ieum` panel (icon, name, version, description), Developer Blog, GitHub Repository, and Donate links
  - Select Device, Search Targets, Switch Receiver/Sender Mode, Change Quality Preset, Capture Screenshot, and Start/Stop Recording
  - Toggle Full Screen (`Cmd+F`) and Mode Selection (`Cmd+Shift+M`)
- **Color Adjustment & Recording**: Real-time Brightness/Contrast/Saturation/Gamma/Black Level tuning, Fit/Fill modes, PNG screenshots (`~/Pictures/ieum`), and H.264 + AAC MP4 recording
- **Convenience**: Launch at login (`SMAppService`), auto mode switching, remembered sender settings, and Wi-Fi auto-reconnect
- **Signed macOS Builds**: Developer ID signed with Hardened Runtime

### Requirements

- **macOS App**: macOS 13 or later, UVC-compatible USB HDMI capture card (for HDMI input)
- **Windows Client**: Windows 10/11, Python 3.10 or later (`windows-viewer/run.bat` installs dependencies automatically)

### Installation & Usage

#### macOS

1. Download the matching DMG from [GitHub Releases](https://github.com/creatorjosephkr/usb-monitor-ieum/releases/latest):
   - Apple Silicon: `ieum-v1.8.1-macOS-ARM.dmg`
   - Intel: `ieum-v1.8.1-macOS-intel.dmg`
2. Open the DMG and drag `이음.app` into `Applications`.
3. Launch the app and grant Camera, Microphone, and Local Network permissions.

#### Windows (`windows-viewer/`)

1. Download and install `ieum-v1.8.1-windows-setup.exe` from [GitHub Releases](https://github.com/creatorjosephkr/usb-monitor-ieum/releases/latest).
2. Double-click `run.bat` to create a virtual environment, install dependencies, and launch the app.
3. Choose **Receive Mode (Mac → Windows)** or **Send Mode (Windows → Mac)** from the top tabs.
   - To build a standalone `.exe`, run `build_exe.bat`.

### Build Commands

```bash
# macOS ARM test app bundle
make app-arm

# macOS ARM + Intel signed DMGs
make dmg
```

---

## 라이선스 / License

무료 (Free to use).
