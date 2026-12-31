<p align="center">
  <img src="/joseph.png" width="60%" alt="크리에이터 요셉" /><br />
  "전문 개발자가 아닌 바이브 코딩을 배우는 반백살 아저씨입니다."
</p>

<br />
<br />
<br />
<div align="center">
  <img src="icon_128x128.png">
  <h2>HDMI Monitor for Mac / Mac Mini</h2>
  <h1>이음(ieum)</h1>
  <span>Mac / MacBook에 HDMI 캡처보드를 연결한 후 Mac Mini의 화면을 보는 도구입니다. </span>
</div>


# 라이선스: 무료

# 필요장비: USB 연결 방식 HDMI 캡처보드

<img width="3030" height="1866" alt="Screenshot e8c0a21ef0e0f5101a0d9e590435203ca7bf96af 2026-06-14 22-40-30" src="https://github.com/user-attachments/assets/04a7164a-dfd2-4006-8e2d-8fc3768f798f" />

---

# 이음(ieum)

USB HDMI 캡처보드를 통해 다른 기기의 화면과 소리를 Mac에서 바로 볼 수 있는 macOS 모니터 앱.

맥미니, 게임 콘솔, Windows PC 같은 HDMI 출력 장치를 맥북 화면에 띄워 함께 작업하거나 확인할 때 사용할 수 있다.

## 주요 기능

- USB HDMI 캡처보드 영상 표시
- **Mac ↔ Mac Wi-Fi 실시간 화면·소리 공유 (송신/수신 모드 전환)**
- 비디오 입력 장치 선택 (USB 캡처보드 및 같은 Wi-Fi의 송신 Mac 통합 목록)
- 720p / 1080p / 4K, 30fps / 60fps 프리셋 (비압축 YUV / MJPEG 선택 및 스마트 포맷 매칭)
- 입력 영상 비율에 맞는 창 크기 자동 조정
- Fit / Fill 화면 모드 및 전체 화면 모드 (`Cmd+F` / 더블 클릭)
- 실시간 화면 색감 보정 (밝기, 명암비, 채도, 감마, 블랙 레벨 및 추천 프리셋)
- 캡처 이미지 저장
- H.264 + AAC MP4 영상 녹화 (저장 폴더 지정 및 오디오 동시 녹화)
- 오디오 입력 장치 선택
- 볼륨 조절 및 음소거
- 다크 테마 UI
- 후원 기능 (카카오뱅크 / 페이팔)

## 업데이트 내역

### v1.8.0 (2027-01-01)

- **메인 메뉴 `이음 소개` 및 개발자 메뉴 추가**: 앱 아이콘·이름·버전·소개를 담은 `AboutPanel`, 개발자 블로그(`https://blog.naver.com/josephk1010`), GitHub 저장소, 후원하기 메뉴 추가
- **메인 메뉴 `제어` 메뉴 추가**: 연결 장치 선택, 연결 대상 검색, 수신/송신모드 전환, 화질 변경, 화면 캡처, 영상 녹화 메뉴 추가
- **Windows 수신 뷰어 추가**: `windows-viewer/`에 기존 Mac `IEUM` TCP 프로토콜과 연동되는 Windows용 수신(뷰어) 앱 추가

### v1.7.1 (2027-01-01)

- **Wi-Fi 수신 모드 검색 모달 창 추가**: 수신 모드 전환 시 주변 Wi-Fi 송신 기기 검색 모달 창(`WiFiPeerSearchWindowController`)을 표시하고, `검색 시작` 버튼을 눌러 주변 기기를 검색한 뒤 목록에서 바로 연결할 수 있도록 개선

### v1.7.0 (2027-01-01)

- **시스템 환경설정 권한 유지 개선**: `Makefile`에서 설치된 `Developer ID Application` 서명 인증서를 자동 감지해 항상 동일한 Bundle ID·Team ID로 서명하도록 변경하여 앱 재설치/업데이트 후에도 권한 허용이 유지됨
- **앱 아이콘 라운드 및 투명 배경 처리**: `icons/icon.svg` 벡터 원본 기준으로 라운드 코너와 외부 투명 영역(RGBA)이 적용된 아이콘(`icon.png`, `icon_128x128.png`, `icon.icns`) 생성 및 `iconutil` 기반 패키징 개선
- **Wi-Fi 수신 모드 자동 검색 및 기기 선택 알림 추가**: 미연결 상태에서 주변 송신 기기를 자동 검색(네트워크 오류/절전 복귀 시 자동 재탐색 및 Bonjour 폴백)하고 알림 시트에서 대상 기기를 선택하면 즉시 연결되어 수신 시작

### v1.6.0 (2026-12-26)

- **Apple Developer ID 서명 및 공증(Notarization) 적용**: Hardened Runtime, Secure Timestamp 및 카메라·마이크 권한 Entitlements(`entitlements.plist`)를 적용해 Gatekeeper 경고 없이 바로 실행 가능
- **DMG 서명 및 공증 티켓 스테이플링**: Apple Silicon / Intel DMG 배포본에 서명, Apple 공증 및 스테이플링 검증 파이프라인(`Makefile`) 추가

### v1.5.1 (2026-12-05)

- **로그인 시 앱 자동 실행 옵션 추가**: macOS 기본 로그인 항목(`SMAppService`) 및 `LaunchAgents` 폴백을 지원해 재부팅/로그인 직후 자동으로 앱 실행 가능
- **자동 모드 전환 및 카운트다운 추가**: 실행 시 설정한 대기 시간(즉시 / 3초 / 5초 / 10초 / 15초) 후 자동으로 송신 모드(화면·소리 공유 자동 시작) 또는 수신 모드로 전환 (모드 선택 화면에서 `[지금 시작]` / `[취소]` 가능)
- **송신 모드 설정 기억 및 부팅 직후 자동 재시도**: 마지막으로 선택한 디스플레이, 화질 프리셋, 소리 공유 여부를 기억하고, 부팅 직후 Wi-Fi/디스플레이 초기화가 완료될 때까지 자동 재시도 후 공유 시작
- **수신 모드 주변 Wi-Fi 송신 Mac 자동 연결 및 재연결**: 수신 모드에서 활성 입력이 없을 때 같은 Wi-Fi 송신 Mac을 자동 연결하고, 연결이 끊어지면 재연결 대기 및 자동 복구

### v1.5.0 (2026-12-05)

- **Mac ↔ Mac Wi-Fi 실시간 화면·소리 공유 기능 추가**: `ScreenCaptureKit` 화면+시스템 오디오(48kHz 스테레오) 캡처, `VideoToolbox` 하드웨어 H.264 저지연 인코딩/디코딩, Bonjour(`_ieum-cast._tcp`) 자동 탐색 및 LAN IPv4 직접 연결
- **모드 선택 화면 및 즉시 전환**: 앱 실행 시 [수신 모드 / 송신 모드] 선택, 타이틀바 버튼 및 `Cmd+Shift+M`으로 언제든 전환
- **수신 모드 통합 연동**: USB HDMI 캡처보드와 같은 Wi-Fi 송신 Mac을 장치 목록에 함께 표시하며, Wi-Fi 수신 중에도 색감 보정·Fit/Fill·전체 화면·볼륨 조절·스크린샷 캡처·소리 포함 MP4 녹화 지원
- **화질 및 스트리밍 안정성 개선**: GOP 무결성 보장(혼잡 시 깨진 P-프레임 차단 및 즉시 IDR 키프레임 복구), CABAC·BT.709 고화질 프리셋(최대 25 Mbps), Zero-Copy IOSurface GPU 렌더링(`CALayer`), 앱 번들 ad-hoc 서명 및 `Info.plist` 바인딩 적용
- **패키징 개선**: 설치 앱 이름을 `이음.app`으로 간소화하고 DMG 파일명을 `ieum-v1.5.0-macOS-ARM.dmg` / `ieum-v1.5.0-macOS-intel.dmg` 형식으로 통일

### v1.4.0 (2026-12-05)

- 비디오 녹화 시작 시 저장 폴더 지정 다이얼로그(`NSOpenPanel`) 추가 및 마지막 선택 경로 자동 기억(`UserDefaults`)
- 비디오 녹화 시 오디오 동시 녹화 안정화: MP4 컨테이너 표준 AAC(48kHz, 스테레오, 128kbps) 인코딩 적용
- USB 캡처보드 및 외장/내장 오디오 입력 장치 매칭 로직 강화 (UID, 장치명, 비디오 장치명 연동)
- 녹화 시작 시점(`recordingStartTime`) 기준 오디오 타임스탬프 필터링으로 오디오-비디오 동기화 및 녹화 실패 방지

### v1.3.4 (긴급 핫픽스)

- 앱 실행 및 장치 권한 승인 직후 크래시(앱이 그냥 닫히는 현상) 완전 해결
  - `activeVideoMinFrameDuration` 강제 설정으로 인한 `NSInvalidArgumentException` 제거
  - `AVCaptureSession.sessionPreset = .inputPriority`를 적용하여 캡처 카드의 네이티브 포맷이 안전하게 유지되도록 수정
  - 프리뷰 레이어의 서브레이어 필터링 안정화

### v1.3.3

- 기본 프리셋을 1080p 60fps(화질 우선)로 상향하여 실행 즉시 저해상도(720p) 다운스케일로 인한 글자 뭉개짐 및 번짐 해결
- 비압축 YUV (텍스트/선명도 우선, 압축 왜곡 및 색번짐 0%) vs 고프레임 MJPEG 포맷 선택 옵션 분리 제공
- 스마트 포맷 매칭 알고리즘 도입: 1080p 60fps 미지원 캡처보드 연결 시 장치가 지원하는 최고 프레임(30fps 등)으로 자동 스마트 폴백
- 실제 연결된 영상 해상도, 프레임레이트, 코덱 정보(예: `1080p 30fps [비압축 YUV]`)를 상단 상태 표시줄 및 툴팁에 실시간 표시
- 프리뷰 레이어에 고품질 스케일링 필터(Linear Filtering) 적용으로 폰트 및 경계선 렌더링 선명도 향상

### v1.3.2

- 블랙 레벨(암부 뜸 보정) 슬라이더 추가 및 CIColorMatrix 하드웨어 바이어스 필터 탑재로 뜬 회색 완벽 억제
- 수동 슬라이더 조절(블랙레벨, 명암비, 밝기, 색감) 전용 이벤트 바인딩으로 수동 조절 불가 문제 완전 해결
- 프리뷰 뷰를 루트 CALayer + previewLayer 서브레이어 구조로 개편하여 GPU 필터링 100% 안정적 렌더링 보장
- 표준 YUV 4:2:2 비디오 레인지 포맷 최우선 적용으로 신호 미스매치로 인한 화면 들뜸 차단

### v1.3.1

- 감마(Gamma) 미세 조절 슬라이더 추가로 뜬 회색 및 물빠짐 색감 완벽 해결
- 원터치 추천 색감 프리셋 제공 (기본 원본, 색뜸 보정 Deep Black, 선명한 게임)
- 슬라이더 조작 반응성 대폭 개선 (60fps 무지연 실시간 반영, 비동기 디바운스 저장)
- Full Range 색상 포맷 우선 감지를 통한 블랙 레벨 압축/뜸 방지

### v1.3.0

- 화면 밝기 / 명암비 / 채도 실시간 하드웨어 가속 보정 기능 추가 (타이틀바 팝오버)
- 캡처보드 원본 색 공간(Native Color Space) 유지 적용을 통해 과도한 명암 뜸 및 색 왜곡 방지
- 스틸컷 캡처 시 화면 보정값 실시간 연동 저장
- 전체 화면 모드 지원 (단축키 `Cmd+F` 및 프리뷰 화면 더블 클릭)
- 전체 화면 전환 시 화면 종횡비 유지 및 매끄러운 화면 전환
- Intel(x86_64) 및 Apple Silicon(ARM) 전용 DMG 분리 빌드
- 코드 아키텍처 모듈화 (Models, Views, Audio, App 분리)
- CoreAudio C-API 메모리 안전성 강화 및 컴파일러 경고 해결
- 최신 macOS 카메라/오디오 디스커버리 API 호환성 개선

### v1.0.1 (2025-06-15)

- 영상 비율에 맞게 창 크기 자동 조정 — 상하좌우 검은 여백 제거
- 4K(UHD) 3840×2160 30fps / 60fps 프리셋 추가
- 영상 녹화 시 오디오 트랙 함께 저장
- 캡처보드 미연결 시 안내 화면 표시 (앱 로고 + 연결 안내)
- 캡처보드 연결 시 자동 감지 및 자동 연결
- 아이폰 연속성 카메라 자동 연결 및 목록 표시 차단
- 아이폰/아이패드 마이크 오디오 장치 목록에서 제외
- 후원 버튼 추가 (카카오뱅크 입금 / 페이팔 링크)

### v1.0.0

- 최초 릴리스

## 요구 사항

- macOS 13 이상
- UVC 방식 USB HDMI 캡처보드
- 오디오를 사용하려면 macOS 사운드 입력에서 캡처보드 오디오 장치가 인식되어야 함

## 설치

1. GitHub Releases에서 사용하는 Mac CPU에 맞는 DMG 파일 다운로드:
   - Apple Silicon (M1/M2/M3/M4 등): `ieum-v1.6.0-macOS-ARM.dmg`
   - Intel CPU: `ieum-v1.6.0-macOS-intel.dmg`
2. DMG 파일 열기
3. `이음.app`을 `Applications` 폴더로 드래그
4. `Applications` 폴더에서 `이음` 실행

처음 실행하면 카메라/마이크 권한을 허용해야 한다.

## 연결 방법

1. HDMI 출력 장치 → USB HDMI 캡처보드 HDMI 입력에 연결
2. 캡처보드 USB → Mac에 연결
3. 앱에서 비디오 입력 장치 선택
4. 소리가 필요하면 오디오 선택 메뉴에서 `USB Digital Audio` 같은 캡처보드 오디오 장치 선택

## 저장 위치

캡처 이미지:

```text
~/Pictures/ieum
```

녹화 영상:

녹화 시작 시 원하는 폴더 지정 가능 (기본값: `~/Movies/ieum`, 마지막 선택 경로 기억)

## 참고

- 화면 좌우 여백은 원본 장치의 출력 비율과 앱 창 비율이 다를 때 생길 수 있다.
- 원본 장치 출력 해상도를 `1920x1080` 또는 `1280x720`으로 맞추면 가장 안정적이다.
- 오디오가 들리지 않으면 macOS `시스템 설정 > 사운드 > 입력`에서 캡처보드 오디오 장치가 보이는지 확인해야 한다.

---

# ieum

A macOS monitor app for viewing video and audio from a USB HDMI capture card.

Use it to display HDMI devices such as a Mac mini, game console, or Windows PC directly on your MacBook screen.

## Features

- USB HDMI capture card video preview
- **Mac ↔ Mac Wi-Fi real-time screen & audio sharing (Sender / Receiver mode switching)**
- Video input device selection (unified list of USB capture cards and Wi-Fi sender Macs)
- 720p / 1080p / 4K and 30fps / 60fps presets (with Uncompressed YUV / MJPEG selection and smart format matching)
- Automatic window resizing to match input video aspect ratio
- Fit / Fill display modes and full-screen mode (`Cmd+F` / double-click)
- Real-time color adjustments (Brightness, Contrast, Saturation, Gamma, Black Level, and presets)
- Screenshot capture
- H.264 + AAC MP4 video recording with selectable save folder and simultaneous audio
- Audio input device selection
- Volume control and mute toggle
- Dark theme UI
- Donation support (KakaoBank / PayPal)

## Changelog

### v1.6.0 (2026-12-26)

- **Apple Developer ID Signing & Notarization**: Enabled Hardened Runtime, secure timestamps, and camera/microphone entitlements (`entitlements.plist`) so the app launches cleanly without Gatekeeper warnings
- **Signed & Stapled DMG Releases**: Added DMG code signing, Apple notarization, and stapler verification targets to `Makefile` for both Apple Silicon and Intel builds

### v1.5.1 (2026-12-05)

- **Launch at Login Option**: Added auto-launch on login using `SMAppService` with automatic `LaunchAgents` fallback
- **Auto Mode Switching & Countdown**: Automatically switches to Sender Mode (auto-starting screen & audio sharing) or Receiver Mode after a configurable delay (Immediate / 3s / 5s / 10s / 15s), with Start Now and Cancel controls
- **Sender Preferences & Boot Retry**: Remembers the last selected display, quality preset, and audio sharing option, and automatically retries if Wi-Fi or display initialization is still in progress after boot
- **Receiver Wi-Fi Auto-Connect & Auto-Reconnect**: Automatically connects to nearby Wi-Fi sender Macs (preferring the last connected host) and automatically reconnects if the sender restarts or drops

### v1.5.0 (2026-12-05)

- **Mac ↔ Mac Wi-Fi Real-Time Screen & Audio Sharing**: Screen and system audio (48kHz stereo) capture via `ScreenCaptureKit`, low-latency hardware H.264 encoding/decoding via `VideoToolbox`, Bonjour (`_ieum-cast._tcp`) auto-discovery, and direct LAN IPv4 TCP streaming
- **Startup Mode Selection & Instant Switching**: Choose between Receiver Mode and Sender Mode at launch, and switch anytime via the titlebar button or `Cmd+Shift+M`
- **Unified Receiver Integration**: Displays both USB HDMI capture cards and Wi-Fi sender Macs in one device menu; color adjustments, Fit/Fill, full-screen, volume/mute, screenshot capture, and MP4 recording with audio all work seamlessly over Wi-Fi
- **Quality & Streaming Stability Improvements**: Preserves H.264 GOP integrity (drops broken P-frames under congestion and requests immediate IDR keyframes), adds CABAC/BT.709 quality presets up to 25 Mbps, zero-copy IOSurface `CALayer` rendering, and ad-hoc bundle signing with bound `Info.plist`
- **Packaging Improvements**: Simplified installed app name to `이음.app` and standardized DMG filenames to `ieum-v1.5.0-macOS-ARM.dmg` / `ieum-v1.5.0-macOS-intel.dmg`

### v1.4.0 (2026-12-05)

- Added a save folder selection dialog (`NSOpenPanel`) when starting video recording and remembered the last selected path via `UserDefaults`
- Stabilized simultaneous audio recording with MP4-standard AAC encoding (48kHz, stereo, 128kbps)
- Strengthened audio input device matching for USB capture cards and external/built-in audio devices (via UID, device name, and video device name)
- Added audio presentation timestamp filtering against `recordingStartTime` to maintain A/V sync and prevent recording failures

### v1.3.4 (Hotfix)

- Fixed crash / sudden app termination upon launch or permission grant
  - Removed risky `activeVideoMinFrameDuration` property assignment causing `NSInvalidArgumentException` on external UVC devices
  - Configured `AVCaptureSession.sessionPreset = .inputPriority` to respect device native format
  - Stabilized preview layer filters

### v1.3.3

- Changed default preset to 1080p 60fps (Quality First) to eliminate blurry text and chroma bleed caused by low resolution (720p)
- Added dedicated Uncompressed YUV format options (0% compression distortion & zero color bleeding) alongside high-fps MJPEG
- Introduced smart format matching algorithm: automatically falls back to highest supported framerate (e.g. 30fps) if 60fps is unavailable
- Displays real active resolution, framerate, and codec format (e.g. `1080p 30fps [비압축 YUV]`) on titlebar status label and tooltip
- Applied high-quality linear interpolation filter to preview layer for crisp text and edges

### v1.3.2

- Added Black Level (Lift/Offset) slider with hardware CIColorMatrix filter to eliminate washed-out grey tones
- Fixed manual adjustment sliders (Black Level, Contrast, Brightness, Saturation) with dedicated event bindings
- Overhauled preview view architecture (root CALayer with previewLayer sublayer) for guaranteed 100% GPU filter compositing
- Restored standard YUV 4:2:2 Video Range priority to prevent signal range mismatch lift

### v1.3.1

- Added fine Gamma adjustment slider to eliminate washed-out/foggy greyish colors and restore deep blacks
- Added one-touch color presets (Standard, Deep Black correction, Vivid Gaming)
- Highly improved slider responsiveness (60fps lag-free live updates with debounced async save)
- Prioritized Full Range color formats to prevent black level clipping/crushing

### v1.3.0

- Added real-time hardware-accelerated brightness / contrast / saturation controls (titlebar popover)
- Preserved native color space to prevent contrast clipping and color distortion
- Applied real-time color adjustments to screenshot captures
- Added full-screen mode support (Shortcut `Cmd+F` and preview double-click)
- Smooth full-screen transitions while preserving video aspect ratio
- Separate DMG packaging for Intel (x86_64) and Apple Silicon (ARM)
- Modularized codebase architecture (Models, Views, Audio, App separation)
- Enhanced CoreAudio C-API memory safety and resolved compiler warnings
- Improved compatibility with latest macOS camera/audio discovery APIs

### v1.0.1 (2025-06-15)

- Auto window resize to match video aspect ratio — eliminates black letterbox/pillarbox bars
- Added 4K (UHD) 3840×2160 30fps / 60fps presets
- Audio track now included in video recordings
- Placeholder screen shown when no capture card is connected (logo + connection guide)
- Auto-detect and auto-connect when HDMI capture card is plugged in
- Blocked iPhone Continuity Camera from appearing in device list and auto-connecting
- Excluded iPhone/iPad microphones from audio device list
- Added donation button (KakaoBank / PayPal)

### v1.0.0

- Initial release

## Requirements

- macOS 13 or later
- UVC-compatible USB HDMI capture card
- For audio, the capture card must appear as an audio input device in macOS Sound settings

## Installation

1. Download the DMG corresponding to your Mac CPU from GitHub Releases:
   - Apple Silicon (M1/M2/M3/M4, etc.): `ieum-v1.6.0-macOS-ARM.dmg`
   - Intel CPU: `ieum-v1.6.0-macOS-intel.dmg`
2. Open the DMG file.
3. Drag `이음.app` into the `Applications` folder.
4. Launch `이음` from `Applications`.

Camera and microphone permissions are required on first launch.

## Setup

1. Connect your HDMI source device to the HDMI input of the USB HDMI capture card.
2. Connect the capture card to your Mac via USB.
3. Select the video input device in the app.
4. If audio is needed, select the capture card audio device, such as `USB Digital Audio`, from the audio menu.

## Output Locations

Screenshots:

```text
~/Pictures/ieum
```

Recordings:

Choose any save folder when starting recording (default: `~/Movies/ieum`, remembers last selected path)

## Notes

- Black side margins can appear when the source device aspect ratio differs from the app window ratio.
- Setting the source device output to `1920x1080` or `1280x720` is recommended.
- If audio does not play, check whether the capture card audio device appears in macOS `System Settings > Sound > Input`.
