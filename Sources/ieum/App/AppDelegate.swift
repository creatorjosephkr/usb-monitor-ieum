import AppKit
import AudioToolbox
import AVFoundation
import CoreAudio
import CoreImage
import WebKit

private enum AppMode {
    case modeSelection
    case receiver
    case sender
}

private enum ReceiverSource {
    case usb(AVCaptureDevice)
    case wifi(WiFiCastPeer)
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate,
    AVCaptureVideoDataOutputSampleBufferDelegate,
    AVCaptureAudioDataOutputSampleBufferDelegate {
    private let githubLatestReleaseURL = URL(string: "https://api.github.com/repos/creatorjosephkr/usb-monitor-ieum/releases/latest")!
    private let developerBlogURL = URL(string: "https://blog.naver.com/josephk1010")!
    private let githubRepoURL = URL(string: "https://github.com/creatorjosephkr/usb-monitor-ieum")!
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "ieum.capture-session")
    private let videoOutputQueue = DispatchQueue(label: "ieum.video-output")
    private let frameQueue = DispatchQueue(label: "ieum.latest-frame")
    private let ciContext = CIContext()
    private var currentInput: AVCaptureDeviceInput?
    private var latestPixelBuffer: CVPixelBuffer?
    private var devices: [AVCaptureDevice] = []
    private var wifiPeers: [WiFiCastPeer] = []
    private var receiverSources: [ReceiverSource] = []
    private var audioDevices: [CoreAudioInputDevice] = []
    private var selectedAudioDeviceID: String?
    private var lastSavedDirectory: URL?
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioDataOutput = AVCaptureAudioDataOutput()      // AVCapture 오디오 캡처
    private let audioDataQueue = DispatchQueue(label: "ieum.audio-data-output")
    private let audioMonitor = CoreAudioMonitor()
    private let wifiBrowser = WiFiCastBrowser()
    private var wifiReceiver: WiFiCastReceiver?
    private let wifiAudioPlayer = WiFiAudioPlayer()
    private var activeWiFiPeer: WiFiCastPeer?
    private var wifiVideoWidth: Int32 = 0
    private var wifiVideoHeight: Int32 = 0
    private var appMode: AppMode = .modeSelection
    private var didCheckReceiverPermissions = false
    private var autoStartTimer: Timer?
    private var autoStartRemainingSeconds: Int = 0
    private var pendingAutoStartMode: AutoStartMode = .none
    private var wifiReconnectTimer: Timer?
    private var wifiDiscoveryTimer: Timer?
    private var wifiPeerSearchController: WiFiPeerSearchWindowController?
    private var isWiFiReconnecting = false
    private var lastWiFiBrowserRestartTime: Date = .distantPast
    private var assetWriter: AVAssetWriter?
    private var assetWriterInput: AVAssetWriterInput?             // 비디오 트랙
    private var assetWriterAudioInput: AVAssetWriterInput?        // 오디오 트랙
    private var currentAudioCaptureInput: AVCaptureDeviceInput?   // 오디오 캡처 입력
    private var recordingURL: URL?
    private var recordingStartTime: CMTime?
    private var isRecording = false
    private var isAudioMuted = false
    private var volumeLevel: Double = 5
    private var recordingBlinkTimer: Timer?
    private var needsAspectRatioUpdate = true  // 첫 프레임에서 비율 자동 감지
    private var currentColorAdjustment: ColorAdjustment = .load()
    private let colorTuneButton = NSButton(image: NSImage.colorTuneIcon(), target: nil, action: nil)
    private var colorAdjustmentPopover: NSPopover?

    private let window = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 1280, height: 754),
        styleMask: [.titled, .closable, .miniaturizable, .resizable],
        backing: .buffered,
        defer: false
    )

    private let previewView = CapturePreviewView(frame: .zero)
    private let placeholderView = WKWebView()               // 캡처보드 미연결 안내 화면
    private let modeSelectionView = ModeSelectionView(frame: .zero)
    private let wifiSenderView = WiFiSenderView(frame: .zero)
    private let devicePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let deviceMenu = NSMenu(title: "연결 장치 선택")
    private let presetMenu = NSMenu(title: "화질 변경")
    private let controlMenu = NSMenu(title: "제어")
    private var menuCaptureItem: NSMenuItem?
    private var menuRecordItem: NSMenuItem?
    private let presetPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let statusLabel = NSTextField(labelWithString: "캡처보드를 선택해")
    private let captureStatusLabel = NSTextField(labelWithString: "")
    private let captureButton = NSButton(image: NSImage.cameraIcon(), target: nil, action: nil)
    private let openCaptureFolderButton = NSButton(image: NSImage.folderOpenIcon(), target: nil, action: nil)
    private let recordingIndicator = RecordingIndicatorView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
    private let videoButton = NSButton(image: NSImage.videoIcon(), target: nil, action: nil)
    private let stopRecordingButton = NSButton(title: "녹화중단", target: nil, action: nil)
    private let fitButton = NSButton(title: "Fit", target: nil, action: nil)
    private let fillButton = NSButton(title: "Fill", target: nil, action: nil)
    private let audioControlButton = NSPopUpButton(frame: .zero, pullsDown: true)
    private let volumeButton = NSButton(image: NSImage.volumeIcon(), target: nil, action: nil)
    private let volumeSlider = NSSlider(value: 5, minValue: 0, maxValue: 10, target: nil, action: nil)
    private let modeSwitchButton = NSButton(image: NSImage.modeSwitchIcon(), target: nil, action: nil)
    private let sponSeparator = NSBox()
    private let sponButton = NSButton(image: NSImage.sponIcon(), target: nil, action: nil)
    private let quitSeparator = NSBox()
    private let quitButton = NSButton(image: NSImage.powerIcon(), target: nil, action: nil)

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupMainMenu()
        configureWindow()
        configureControls()
        configureWiFiBrowser()
        previewView.updateColorAdjustment(currentColorAdjustment)
        switchMode(to: .modeSelection)
        scheduleAutoStartIfNeeded()
        checkForUpdates()
        observeDeviceConnections()
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // 앱 메뉴
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "이음 소개", action: #selector(showAbout), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "개발자 블로그", action: #selector(openDeveloperBlog), keyEquivalent: "")
        appMenu.addItem(withTitle: "개발자 GitHub 저장소", action: #selector(openGitHubRepo), keyEquivalent: "")
        appMenu.addItem(withTitle: "개발자 후원하기", action: #selector(showDonation), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "이음(ieum) 종료", action: #selector(quitApp), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // 보기(View) 메뉴 - 전체 화면 토글 (Cmd+F) 및 모드 전환 (Cmd+Shift+M)
        let viewMenuItem = NSMenuItem()
        let viewMenu = NSMenu(title: "보기")
        let fullScreenItem = NSMenuItem(
            title: "전체 화면 전환",
            action: #selector(toggleFullScreen),
            keyEquivalent: "f"
        )
        fullScreenItem.keyEquivalentModifierMask = [.command]
        viewMenu.addItem(fullScreenItem)

        let modeSelectionItem = NSMenuItem(
            title: "모드 선택 화면",
            action: #selector(showModeSelectionScreen),
            keyEquivalent: "m"
        )
        modeSelectionItem.keyEquivalentModifierMask = [.command, .shift]
        viewMenu.addItem(modeSelectionItem)

        viewMenuItem.submenu = viewMenu
        mainMenu.addItem(viewMenuItem)

        // 제어(Control) 메뉴
        let controlMenuItem = NSMenuItem()
        controlMenu.delegate = self

        let deviceSelectItem = NSMenuItem(title: "연결 장치 선택", action: nil, keyEquivalent: "")
        deviceMenu.delegate = self
        deviceSelectItem.submenu = deviceMenu
        controlMenu.addItem(deviceSelectItem)

        let searchTargetsItem = NSMenuItem(
            title: "연결 대상 검색",
            action: #selector(searchTargetsFromMenu),
            keyEquivalent: ""
        )
        controlMenu.addItem(searchTargetsItem)

        let toggleModeItem = NSMenuItem(
            title: "수신/송신모드 전환",
            action: #selector(toggleReceiverSenderMode),
            keyEquivalent: ""
        )
        controlMenu.addItem(toggleModeItem)

        controlMenu.addItem(NSMenuItem.separator())

        let presetSelectItem = NSMenuItem(title: "화질 변경", action: nil, keyEquivalent: "")
        presetMenu.delegate = self
        presetSelectItem.submenu = presetMenu
        controlMenu.addItem(presetSelectItem)

        controlMenu.addItem(NSMenuItem.separator())

        let captureItem = NSMenuItem(
            title: "화면 캡처",
            action: #selector(captureFrame),
            keyEquivalent: ""
        )
        controlMenu.addItem(captureItem)
        menuCaptureItem = captureItem

        let recordItem = NSMenuItem(
            title: "영상 녹화",
            action: #selector(toggleRecordingFromMenu),
            keyEquivalent: ""
        )
        controlMenu.addItem(recordItem)
        menuRecordItem = recordItem

        controlMenuItem.submenu = controlMenu
        mainMenu.addItem(controlMenuItem)

        NSApp.mainMenu = mainMenu
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === deviceMenu {
            deviceMenu.removeAllItems()
            if receiverSources.isEmpty {
                let emptyItem = NSMenuItem(title: "연결 가능한 장치 없음", action: nil, keyEquivalent: "")
                emptyItem.isEnabled = false
                deviceMenu.addItem(emptyItem)
                return
            }
            let selectedPopupIndex = devicePopup.indexOfSelectedItem
            for (index, source) in receiverSources.enumerated() {
                let title: String
                switch source {
                case .usb(let device):
                    title = device.localizedName
                case .wifi(let peer):
                    title = peer.displayTitle
                }
                let item = NSMenuItem(
                    title: title,
                    action: #selector(selectDeviceFromMenu(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.tag = index
                item.state = (selectedPopupIndex == index + 1) ? .on : .off
                deviceMenu.addItem(item)
            }
        } else if menu === presetMenu {
            presetMenu.removeAllItems()
            let selectedIndex = presetPopup.indexOfSelectedItem
            let isUSBMode = activeWiFiPeer == nil
            for (index, preset) in CapturePreset.all.enumerated() {
                let item = NSMenuItem(
                    title: preset.title,
                    action: #selector(selectPresetFromMenu(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.tag = index
                item.state = (selectedIndex == index) ? .on : .off
                item.isEnabled = isUSBMode
                presetMenu.addItem(item)
            }
        } else if menu === controlMenu {
            menuCaptureItem?.isEnabled = isSourceActive
            menuRecordItem?.title = isRecording ? "녹화 중단" : "영상 녹화"
            menuRecordItem?.isEnabled = isRecording || isSourceActive
        }
    }

    @objc private func selectDeviceFromMenu(_ sender: NSMenuItem) {
        let targetPopupIndex = sender.tag + 1
        guard targetPopupIndex > 0, targetPopupIndex < devicePopup.numberOfItems else {
            return
        }
        if appMode != .receiver {
            switchMode(to: .receiver)
        }
        devicePopup.selectItem(at: targetPopupIndex)
        deviceSelectionChanged()
    }

    @objc private func selectPresetFromMenu(_ sender: NSMenuItem) {
        guard activeWiFiPeer == nil, sender.tag >= 0, sender.tag < presetPopup.numberOfItems else {
            return
        }
        presetPopup.selectItem(at: sender.tag)
        presetSelectionChanged()
    }

    @objc private func searchTargetsFromMenu() {
        if appMode != .receiver {
            switchMode(to: .receiver)
        }
        presentWiFiPeerSearchModal()
    }

    @objc private func toggleReceiverSenderMode() {
        switch appMode {
        case .receiver:
            switchMode(to: .sender)
        case .sender, .modeSelection:
            switchMode(to: .receiver)
        }
    }

    @objc private func toggleRecordingFromMenu() {
        if isRecording {
            stopRecording()
        } else {
            startRecording()
        }
    }

    @objc private func toggleFullScreen() {
        window.toggleFullScreen(nil)
    }

    @objc private func showModeSelectionScreen() {
        switchMode(to: .modeSelection)
    }

    private func observeDeviceConnections() {
        let nc = NotificationCenter.default

        // 장치 연결 감지 — DiscoverySession 생성 없이 직접 추가
        nc.addObserver(
            forName: .AVCaptureDeviceWasConnected,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self,
                  let device = note.object as? AVCaptureDevice,
                  device.hasMediaType(.video),
                  self.isHDMICaptureDevice(device) else { return }

            guard !self.devices.contains(where: { $0.uniqueID == device.uniqueID }) else { return }
            self.devices.append(device)

            if self.appMode == .receiver {
                self.hideCaptureFolderButton()
                self.reloadAudioDevices()
                self.reloadReceiverPopup()
            }
        }

        // 장치 해제 감지 — DiscoverySession 생성 없이 직접 제거
        nc.addObserver(
            forName: .AVCaptureDeviceWasDisconnected,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let self,
                  let device = note.object as? AVCaptureDevice,
                  device.hasMediaType(.video),
                  self.isHDMICaptureDevice(device) else { return }

            let wasActiveUSB = (self.currentInput?.device.uniqueID == device.uniqueID)
            self.devices.removeAll { $0.uniqueID == device.uniqueID }
            if wasActiveUSB {
                self.stopRecordingIfNeeded()
                self.stopUSBCapture()
            }
            if self.appMode == .receiver {
                self.reloadReceiverPopup()
            }
        }

        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, self.appMode == .receiver, self.activeWiFiPeer == nil else { return }
            self.lastWiFiBrowserRestartTime = Date()
            self.wifiBrowser.start()
        }
    }

    /// HDMI 캡처보드인지 판별 (아이폰/아이패드 연속성 카메라 제외)
    private func isHDMICaptureDevice(_ device: AVCaptureDevice) -> Bool {
        if #available(macOS 14.0, *) {
            if device.deviceType == .continuityCamera { return false }
        }
        guard device.deviceType == .externalUnknown else { return false }
        let modelID = device.modelID.lowercased()
        if modelID.hasPrefix("iphone") || modelID.hasPrefix("ipad") { return false }
        let name = device.localizedName.lowercased()
        if name.contains("iphone") || name.contains("ipad") { return false }
        return true
    }

    private func reloadReceiverPopup() {
        receiverSources = devices.map { .usb($0) } + wifiPeers.map { .wifi($0) }
        devicePopup.removeAllItems()

        guard !receiverSources.isEmpty else {
            if activeWiFiPeer != nil {
                disconnectWiFiPeer()
            }
            devicePopup.addItem(withTitle: "연결 가능한 장치 없음")
            devicePopup.item(at: 0)?.isEnabled = false
            placeholderView.isHidden = false
            placeholderView.reload()
            statusLabel.stringValue = "캡처보드 또는 Wi-Fi 송신 대기 중"
            return
        }

        devicePopup.addItem(withTitle: "연결할 장치 선택")
        devicePopup.item(at: 0)?.isEnabled = false
        for source in receiverSources {
            switch source {
            case .usb(let device):
                devicePopup.addItem(withTitle: device.localizedName)
            case .wifi(let peer):
                devicePopup.addItem(withTitle: peer.displayTitle)
            }
        }

        if let activeWiFiPeer {
            if let idx = receiverSources.firstIndex(where: {
                if case .wifi(let peer) = $0 { return peer.id == activeWiFiPeer.id }
                return false
            }) {
                devicePopup.selectItem(at: idx + 1)
                placeholderView.isHidden = true
                return
            } else {
                disconnectWiFiPeer()
            }
        }

        if let currentUSB = currentInput?.device,
           let idx = receiverSources.firstIndex(where: {
               if case .usb(let device) = $0 { return device.uniqueID == currentUSB.uniqueID }
               return false
           }) {
            devicePopup.selectItem(at: idx + 1)
            placeholderView.isHidden = true
            return
        }

        if isWiFiReconnecting,
           AutoStartSettings.shared.autoConnectWiFiReceiver,
           !session.isRunning,
           !wifiPeers.isEmpty {
            let preferredName = AutoStartSettings.shared.lastWiFiPeerName
            if let preferredName,
               let targetPeer = wifiPeers.first(where: { $0.name == preferredName }),
               let idx = receiverSources.firstIndex(where: {
                   if case .wifi(let peer) = $0 { return peer.id == targetPeer.id }
                   return false
               }) {
                isWiFiReconnecting = false
                devicePopup.selectItem(at: idx + 1)
                placeholderView.isHidden = true
                startSelectedReceiverSource()
                return
            }
        }

        if !session.isRunning && activeWiFiPeer == nil && !wifiPeers.isEmpty {
            devicePopup.selectItem(at: 0)
            placeholderView.isHidden = false
            statusLabel.stringValue = "주변 Wi-Fi 송신 기기 \(wifiPeers.count)대 발견"
            wifiPeerSearchController?.updatePeers(wifiPeers)
            return
        }

        if receiverSources.count == 1 {
            devicePopup.selectItem(at: 1)
            placeholderView.isHidden = true
            startSelectedReceiverSource()
        } else {
            devicePopup.selectItem(at: 0)
            placeholderView.isHidden = false
            statusLabel.stringValue = "캡처보드 또는 Wi-Fi 장치를 선택해"
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    private func configureWindow() {
        window.title = "이음(ieum)"
        window.titleVisibility = .hidden
        window.appearance = NSAppearance(named: .darkAqua)
        window.center()
        window.minSize = NSSize(width: 640, height: 360)
        window.contentAspectRatio = NSSize(width: 16, height: 9)  // 기본값; 영상 연결 후 자동 갱신됨
        window.collectionBehavior = [.fullScreenPrimary]

        let contentView = NSView()
        window.contentView = contentView

        previewView.translatesAutoresizingMaskIntoConstraints = false
        previewView.previewLayer.session = session
        contentView.addSubview(previewView)

        // 안내 화면 (WKWebView) — 캡처보드 미연결 시 표시
        placeholderView.translatesAutoresizingMaskIntoConstraints = false
        placeholderView.isHidden = true
        placeholderView.layer?.backgroundColor = NSColor(white: 0.05, alpha: 1).cgColor
        if let url = Bundle.module.url(forResource: "placeholder", withExtension: "html") {
            // allowingReadAccessTo: Resources 상위까지 허용 → icons/ 폴더 접근 가능
            let resourcesDir = url.deletingLastPathComponent()
            placeholderView.loadFileURL(url, allowingReadAccessTo: resourcesDir)
        }
        contentView.addSubview(placeholderView)

        wifiSenderView.translatesAutoresizingMaskIntoConstraints = false
        wifiSenderView.isHidden = true
        wifiSenderView.onSwitchToReceiver = { [weak self] in
            self?.switchMode(to: .receiver)
        }
        wifiSenderView.onShowModeSelection = { [weak self] in
            self?.switchMode(to: .modeSelection)
        }
        wifiSenderView.onAutomationSettingsChanged = { [weak self] in
            self?.modeSelectionView.reloadSettingsUI()
        }
        contentView.addSubview(wifiSenderView)

        modeSelectionView.translatesAutoresizingMaskIntoConstraints = false
        modeSelectionView.isHidden = false
        modeSelectionView.onSelectReceiver = { [weak self] in
            self?.cancelAutoStartTimer()
            self?.switchMode(to: .receiver)
        }
        modeSelectionView.onSelectSender = { [weak self] in
            self?.cancelAutoStartTimer()
            self?.switchMode(to: .sender)
        }
        modeSelectionView.onCancelAutoStart = { [weak self] in
            self?.cancelAutoStartTimer()
        }
        modeSelectionView.onStartAutoStartNow = { [weak self] in
            guard let self else { return }
            let mode = self.pendingAutoStartMode
            self.cancelAutoStartTimer()
            self.executeAutoStart(mode: mode)
        }
        modeSelectionView.onSettingsChanged = { [weak self] in
            self?.wifiSenderView.reloadSettingsUI()
        }
        contentView.addSubview(modeSelectionView)

        NSLayoutConstraint.activate([
            previewView.topAnchor.constraint(equalTo: contentView.topAnchor),
            previewView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            previewView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            previewView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            placeholderView.topAnchor.constraint(equalTo: contentView.topAnchor),
            placeholderView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            placeholderView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            placeholderView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            wifiSenderView.topAnchor.constraint(equalTo: contentView.topAnchor),
            wifiSenderView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            wifiSenderView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            wifiSenderView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor),

            modeSelectionView.topAnchor.constraint(equalTo: contentView.topAnchor),
            modeSelectionView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            modeSelectionView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            modeSelectionView.bottomAnchor.constraint(equalTo: contentView.bottomAnchor)
        ])

        configureTitlebarControls()
        window.makeKeyAndOrderFront(nil)
    }

    private func configureWiFiBrowser() {
        wifiBrowser.onPeersChanged = { [weak self] peers in
            guard let self else { return }
            self.wifiPeers = peers
            self.wifiPeerSearchController?.updatePeers(peers)
            if self.appMode == .receiver {
                self.reloadReceiverPopup()
            }
        }
    }

    private func scheduleAutoStartIfNeeded() {
        let mode = AutoStartSettings.shared.autoStartMode
        guard mode != .none else { return }

        let delay = AutoStartSettings.shared.autoStartDelaySeconds
        if delay <= 0 {
            executeAutoStart(mode: mode)
            return
        }

        cancelAutoStartTimer()
        pendingAutoStartMode = mode
        autoStartRemainingSeconds = delay
        modeSelectionView.showCountdown(mode: mode, remainingSeconds: autoStartRemainingSeconds)

        autoStartTimer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.autoStartRemainingSeconds -= 1
            if self.autoStartRemainingSeconds <= 0 {
                let targetMode = self.pendingAutoStartMode
                self.cancelAutoStartTimer()
                self.executeAutoStart(mode: targetMode)
            } else {
                self.modeSelectionView.showCountdown(mode: self.pendingAutoStartMode, remainingSeconds: self.autoStartRemainingSeconds)
            }
        }
    }

    private func executeAutoStart(mode: AutoStartMode) {
        switch mode {
        case .sender:
            switchMode(to: .sender, autoStartSender: true)
        case .receiver:
            switchMode(to: .receiver)
        case .none:
            break
        }
    }

    private func cancelAutoStartTimer() {
        autoStartTimer?.invalidate()
        autoStartTimer = nil
        pendingAutoStartMode = .none
        autoStartRemainingSeconds = 0
        modeSelectionView.hideCountdown()
    }

    private func switchMode(to mode: AppMode, autoStartSender: Bool = false) {
        if mode != .modeSelection {
            cancelAutoStartTimer()
        }

        if appMode == .receiver && mode != .receiver {
            stopWiFiReconnectTimer()
            stopWiFiDiscoveryTimer()
            dismissWiFiPeerSearchModal()
            isWiFiReconnecting = false
            stopRecordingIfNeeded()
            disconnectWiFiPeer()
            stopUSBCapture()
            wifiBrowser.stop()
            wifiPeers = []
            hideCaptureFolderButton()
            hideRecordingControls()
        } else if appMode == .sender && mode != .sender {
            wifiSenderView.stopSharingIfNeeded()
        }

        appMode = mode

        let receiverToolbarControls: [NSView] = [
            captureButton,
            videoButton,
            devicePopup,
            fitButton,
            fillButton,
            colorTuneButton,
            presetPopup,
            audioControlButton,
            volumeButton,
            volumeSlider,
            statusLabel
        ]

        let isReceiver = (mode == .receiver)
        for control in receiverToolbarControls {
            control.isHidden = !isReceiver
        }
        if !isReceiver {
            captureStatusLabel.isHidden = true
            openCaptureFolderButton.isHidden = true
            recordingIndicator.isHidden = true
            stopRecordingButton.isHidden = true
        }

        modeSelectionView.isHidden = (mode != .modeSelection)
        wifiSenderView.isHidden = (mode != .sender)
        previewView.isHidden = !isReceiver

        switch mode {
        case .modeSelection:
            placeholderView.isHidden = true
            modeSwitchButton.isHidden = true
            modeSelectionView.reloadSettingsUI()
            window.title = "이음(ieum)"
        case .receiver:
            modeSwitchButton.isHidden = false
            modeSwitchButton.toolTip = "모드 선택 화면 (Cmd+Shift+M)"
            window.title = "이음(ieum) — 수신 모드"
            isWiFiReconnecting = false
            lastWiFiBrowserRestartTime = Date()
            if !didCheckReceiverPermissions {
                didCheckReceiverPermissions = true
                checkCameraPermission()
            } else {
                reloadDevices()
            }
            presentWiFiPeerSearchModal()
        case .sender:
            placeholderView.isHidden = true
            modeSwitchButton.isHidden = false
            modeSwitchButton.toolTip = "모드 선택 화면 (Cmd+Shift+M)"
            window.title = "이음(ieum) — 송신 모드"
            wifiSenderView.reloadSettingsUI()
            wifiSenderView.refreshDisplays(autoStart: autoStartSender)
        }
    }

    private func checkForUpdates() {
        URLSession.shared.dataTask(with: githubLatestReleaseURL) { [weak self] data, _, error in
            guard error == nil,
                  let data,
                  let release = try? JSONDecoder().decode(GitHubRelease.self, from: data),
                  self?.isNewerVersion(release.tagName) == true else {
                return
            }

            DispatchQueue.main.async {
                self?.showUpdateAlert(for: release)
            }
        }.resume()
    }

    private func isNewerVersion(_ latestTag: String) -> Bool {
        let currentVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.0.0"
        return normalizedVersion(latestTag).compare(
            normalizedVersion(currentVersion),
            options: .numeric
        ) == .orderedDescending
    }

    private func normalizedVersion(_ version: String) -> String {
        version
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "v", with: "")
    }

    private func showUpdateAlert(for release: GitHubRelease) {
        let alert = NSAlert()
        alert.messageText = "새 버전이 있어"
        alert.informativeText = "최신 버전 \(release.tagName)을 다운로드할 수 있음."
        alert.alertStyle = .informational
        alert.addButton(withTitle: "다운로드")
        alert.addButton(withTitle: "나중에")

        guard alert.runModal() == .alertFirstButtonReturn else {
            return
        }

        NSWorkspace.shared.open(release.htmlURL)
    }

    private func makeHeaderControls() -> NSView {
        devicePopup.widthAnchor.constraint(equalToConstant: 220).isActive = true
        presetPopup.widthAnchor.constraint(equalToConstant: 230).isActive = true
        statusLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 220).isActive = true
        statusLabel.lineBreakMode = .byTruncatingTail
        captureStatusLabel.isHidden = true
        sponSeparator.boxType = .separator
        sponSeparator.widthAnchor.constraint(equalToConstant: 1).isActive = true
        sponSeparator.heightAnchor.constraint(equalToConstant: 18).isActive = true

        quitSeparator.boxType = .separator
        quitSeparator.widthAnchor.constraint(equalToConstant: 1).isActive = true
        quitSeparator.heightAnchor.constraint(equalToConstant: 18).isActive = true

        let stackView = NSStackView(views: [
            captureStatusLabel,
            openCaptureFolderButton,
            captureButton,
            videoButton,
            recordingIndicator,
            stopRecordingButton,
            devicePopup,
            fitButton,
            fillButton,
            colorTuneButton,
            presetPopup,
            audioControlButton,
            volumeButton,
            volumeSlider,
            statusLabel,
            modeSwitchButton,
            sponSeparator,
            sponButton,
            quitSeparator,
            quitButton
        ])
        stackView.orientation = .horizontal
        stackView.alignment = .centerY
        stackView.spacing = 8
        stackView.setCustomSpacing(16, after: videoButton)
        stackView.setCustomSpacing(14, after: statusLabel)
        stackView.setCustomSpacing(8, after: sponSeparator)
        stackView.setCustomSpacing(14, after: quitSeparator)
        stackView.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 8)
        return stackView
    }

    private func makeBrandControls() -> NSView {
        let iconView = NSImageView(image: NSImage.appIcon())
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.widthAnchor.constraint(equalToConstant: 20).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 20).isActive = true

        let nameLabel = NSTextField(labelWithString: "이음(ieum)")
        nameLabel.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)

        let stackView = NSStackView(views: [iconView, nameLabel])
        stackView.orientation = .horizontal
        stackView.alignment = .centerY
        stackView.spacing = 7
        stackView.edgeInsets = NSEdgeInsets(top: 0, left: 8, bottom: 0, right: 0)
        return stackView
    }

    private func configureTitlebarControls() {
        guard let titlebarView = window.standardWindowButton(.closeButton)?.superview else {
            return
        }

        let brandControls = makeBrandControls()
        let headerControls = makeHeaderControls()
        brandControls.translatesAutoresizingMaskIntoConstraints = false
        headerControls.translatesAutoresizingMaskIntoConstraints = false

        titlebarView.addSubview(brandControls)
        titlebarView.addSubview(headerControls)

        NSLayoutConstraint.activate([
            brandControls.leadingAnchor.constraint(equalTo: titlebarView.leadingAnchor, constant: 80),
            brandControls.centerYAnchor.constraint(equalTo: titlebarView.centerYAnchor),

            headerControls.trailingAnchor.constraint(equalTo: titlebarView.trailingAnchor, constant: -10),
            headerControls.centerYAnchor.constraint(equalTo: titlebarView.centerYAnchor),
            headerControls.leadingAnchor.constraint(greaterThanOrEqualTo: brandControls.trailingAnchor, constant: 18)
        ])
    }

    private func configureControls() {
        captureStatusLabel.lineBreakMode = .byTruncatingTail
        captureStatusLabel.widthAnchor.constraint(lessThanOrEqualToConstant: 90).isActive = true

        captureButton.target = self
        captureButton.action = #selector(captureFrame)
        captureButton.isBordered = false
        captureButton.bezelStyle = .shadowlessSquare
        captureButton.imagePosition = .imageOnly
        captureButton.imageScaling = .scaleProportionallyDown
        captureButton.widthAnchor.constraint(equalToConstant: 20).isActive = true
        captureButton.heightAnchor.constraint(equalToConstant: 20).isActive = true
        captureButton.toolTip = "캡처"

        videoButton.target = self
        videoButton.action = #selector(startRecording)
        videoButton.isBordered = false
        videoButton.bezelStyle = .shadowlessSquare
        videoButton.imagePosition = .imageOnly
        videoButton.imageScaling = .scaleProportionallyDown
        videoButton.widthAnchor.constraint(equalToConstant: 20).isActive = true
        videoButton.heightAnchor.constraint(equalToConstant: 20).isActive = true
        videoButton.toolTip = "녹화 시작"

        recordingIndicator.widthAnchor.constraint(equalToConstant: 10).isActive = true
        recordingIndicator.heightAnchor.constraint(equalToConstant: 10).isActive = true
        recordingIndicator.isHidden = true

        stopRecordingButton.target = self
        stopRecordingButton.action = #selector(stopRecording)
        stopRecordingButton.isBordered = false
        stopRecordingButton.bezelStyle = .shadowlessSquare
        stopRecordingButton.isHidden = true

        openCaptureFolderButton.target = self
        openCaptureFolderButton.action = #selector(openCaptureFolder)
        openCaptureFolderButton.isBordered = false
        openCaptureFolderButton.bezelStyle = .shadowlessSquare
        openCaptureFolderButton.imagePosition = .imageOnly
        openCaptureFolderButton.imageScaling = .scaleProportionallyDown
        openCaptureFolderButton.widthAnchor.constraint(equalToConstant: 20).isActive = true
        openCaptureFolderButton.heightAnchor.constraint(equalToConstant: 20).isActive = true
        openCaptureFolderButton.toolTip = "저장 폴더 열기"
        openCaptureFolderButton.isHidden = true

        devicePopup.target = self
        devicePopup.action = #selector(deviceSelectionChanged)
        devicePopup.isBordered = false
        devicePopup.bezelStyle = .shadowlessSquare

        presetPopup.addItems(withTitles: CapturePreset.all.map(\.title))
        presetPopup.target = self
        presetPopup.action = #selector(presetSelectionChanged)
        presetPopup.isBordered = false
        presetPopup.bezelStyle = .shadowlessSquare

        audioControlButton.addItem(withTitle: "")
        audioControlButton.item(at: 0)?.image = NSImage.audioControlIcon()
        audioControlButton.target = self
        audioControlButton.action = #selector(audioDeviceSelectionChanged)
        audioControlButton.isBordered = false
        audioControlButton.bezelStyle = .shadowlessSquare
        audioControlButton.imagePosition = .imageOnly
        audioControlButton.widthAnchor.constraint(equalToConstant: 28).isActive = true
        audioControlButton.heightAnchor.constraint(equalToConstant: 20).isActive = true
        audioControlButton.toolTip = "오디오 장치 선택"

        fitButton.target = self
        fitButton.action = #selector(useFitMode)
        fitButton.setButtonType(.toggle)
        fitButton.state = .on
        fitButton.isBordered = false
        fitButton.bezelStyle = .shadowlessSquare

        fillButton.target = self
        fillButton.action = #selector(useFillMode)
        fillButton.setButtonType(.toggle)
        fillButton.isBordered = false
        fillButton.bezelStyle = .shadowlessSquare

        colorTuneButton.target = self
        colorTuneButton.action = #selector(showColorAdjustmentPopover)
        colorTuneButton.isBordered = false
        colorTuneButton.bezelStyle = .shadowlessSquare
        colorTuneButton.imagePosition = .imageOnly
        colorTuneButton.imageScaling = .scaleProportionallyDown
        colorTuneButton.widthAnchor.constraint(equalToConstant: 20).isActive = true
        colorTuneButton.heightAnchor.constraint(equalToConstant: 20).isActive = true
        colorTuneButton.toolTip = "화면 밝기/명암비/색감 보정"

        volumeButton.target = self
        volumeButton.action = #selector(toggleAudio)
        volumeButton.isBordered = false
        volumeButton.bezelStyle = .shadowlessSquare
        volumeButton.imagePosition = .imageOnly
        volumeButton.imageScaling = .scaleProportionallyDown
        volumeButton.widthAnchor.constraint(equalToConstant: 20).isActive = true
        volumeButton.heightAnchor.constraint(equalToConstant: 20).isActive = true
        volumeButton.toolTip = "소리 켜기/끄기"

        volumeSlider.target = self
        volumeSlider.action = #selector(volumeChanged)
        volumeSlider.numberOfTickMarks = 11
        volumeSlider.allowsTickMarkValuesOnly = false
        volumeSlider.widthAnchor.constraint(equalToConstant: 80).isActive = true

        modeSwitchButton.target = self
        modeSwitchButton.action = #selector(showModeSelectionScreen)
        modeSwitchButton.isBordered = false
        modeSwitchButton.bezelStyle = .shadowlessSquare
        modeSwitchButton.imagePosition = .imageOnly
        modeSwitchButton.imageScaling = .scaleProportionallyDown
        modeSwitchButton.widthAnchor.constraint(equalToConstant: 22).isActive = true
        modeSwitchButton.heightAnchor.constraint(equalToConstant: 20).isActive = true
        modeSwitchButton.toolTip = "모드 선택 화면 (Cmd+Shift+M)"

        sponButton.target = self
        sponButton.action = #selector(showDonation)
        sponButton.isBordered = false
        sponButton.bezelStyle = .shadowlessSquare
        sponButton.imagePosition = .imageOnly
        sponButton.imageScaling = .scaleProportionallyDown
        sponButton.widthAnchor.constraint(equalToConstant: 20).isActive = true
        sponButton.heightAnchor.constraint(equalToConstant: 20).isActive = true
        sponButton.toolTip = "개발자 후원"

        quitButton.target = self
        quitButton.action = #selector(quitApp)
        quitButton.isBordered = false
        quitButton.bezelStyle = .shadowlessSquare
        quitButton.imagePosition = .imageOnly
        quitButton.toolTip = "완전종료"
    }

    private func checkCameraPermission() {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            checkAudioPermission()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    if granted {
                        self?.checkAudioPermission()
                    } else {
                        self?.showPermissionMessage()
                    }
                }
            }
        default:
            showPermissionMessage()
        }
    }

    private func checkAudioPermission() {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized, .denied, .restricted:
            reloadDevices()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .audio) { [weak self] _ in
                DispatchQueue.main.async {
                    self?.reloadDevices()
                }
            }
        @unknown default:
            reloadDevices()
        }
    }

    private func showPermissionMessage() {
        devices = []
        reloadReceiverPopup()
        if wifiPeers.isEmpty {
            statusLabel.stringValue = "카메라 권한 필요 (Wi-Fi 수신은 가능)"
        }
    }

    private func reloadDevices() {
        if AVCaptureDevice.authorizationStatus(for: .video) == .authorized {
            // 외부 캡처 장치만 탐색 — 내장 카메라/연속성 카메라 제외
            let discovery = AVCaptureDevice.DiscoverySession(
                deviceTypes: [.externalUnknown],
                mediaType: .video,
                position: .unspecified
            )
            devices = discovery.devices.filter { isHDMICaptureDevice($0) }
        } else {
            devices = []
        }

        reloadAudioDevices()
        reloadReceiverPopup()
    }

    private func reloadAudioDevices() {
        audioDevices = CoreAudioInputDevice.all()
        audioControlButton.removeAllItems()
        audioControlButton.addItem(withTitle: "")
        audioControlButton.item(at: 0)?.image = NSImage.audioControlIcon()

        guard !audioDevices.isEmpty else {
            selectedAudioDeviceID = nil
            audioControlButton.addItem(withTitle: "오디오 없음")
            audioControlButton.item(at: 1)?.isEnabled = false
            audioControlButton.isEnabled = false
            return
        }

        audioControlButton.isEnabled = true

        if let selectedAudioDeviceID,
           audioDevices.contains(where: { $0.uid == selectedAudioDeviceID }) {
        } else if let preferredIndex = audioDevices.firstIndex(where: {
            let name = $0.name.lowercased()
            return name.contains("macrosilicon") || name.contains("usb") || name.contains("digital") || name.contains("audio")
        }) {
            selectedAudioDeviceID = audioDevices[preferredIndex].uid
        } else {
            selectedAudioDeviceID = audioDevices.first?.uid
        }

        for audioDevice in audioDevices {
            audioControlButton.addItem(withTitle: audioDevice.displayName)
            audioControlButton.lastItem?.representedObject = audioDevice.uid
        }

        audioControlButton.selectItem(at: 0)
    }

    @objc private func deviceSelectionChanged() {
        let popupIndex = devicePopup.indexOfSelectedItem
        // 인덱스 0 = "선택하세요" 항목 → 아무것도 안 함
        guard popupIndex > 0 else {
            placeholderView.isHidden = false
            return
        }
        placeholderView.isHidden = true
        hideCaptureFolderButton()
        stopRecordingIfNeeded()
        startSelectedReceiverSource()
    }

    @objc private func presetSelectionChanged() {
        guard activeWiFiPeer == nil else { return }
        hideCaptureFolderButton()
        stopRecordingIfNeeded()
        startSelectedReceiverSource()
    }

    @objc private func audioDeviceSelectionChanged() {
        guard activeWiFiPeer == nil else { return }
        guard let uniqueID = audioControlButton.selectedItem?.representedObject as? String else {
            return
        }

        selectedAudioDeviceID = uniqueID
        hideCaptureFolderButton()
        startSelectedReceiverSource()
    }

    @objc private func useFitMode() {
        hideCaptureFolderButton()
        previewView.setVideoGravity(.resizeAspect)
        fitButton.state = .on
        fillButton.state = .off
    }

    @objc private func useFillMode() {
        hideCaptureFolderButton()
        previewView.setVideoGravity(.resizeAspectFill)
        fitButton.state = .off
        fillButton.state = .on
    }

    @objc private func toggleAudio() {
        isAudioMuted.toggle()
        applyAudioVolume()
    }

    @objc private func volumeChanged() {
        volumeLevel = volumeSlider.doubleValue
        isAudioMuted = volumeLevel == 0
        applyAudioVolume()
    }

    @objc private func quitApp() {
        cancelAutoStartTimer()
        stopWiFiReconnectTimer()
        stopWiFiDiscoveryTimer()
        stopRecordingIfNeeded()
        audioMonitor.stop()
        wifiReceiver?.disconnect()
        wifiReceiver = nil
        wifiAudioPlayer.stop()
        wifiBrowser.stop()
        wifiSenderView.stopSharingIfNeeded()
        NSApp.terminate(nil)
    }

    /// 영상 해상도에 맞춰 창의 비율·크기를 조정 (메인 스레드에서 호출)
    private func adjustWindowAspectRatio(videoWidth: Int32, videoHeight: Int32) {
        guard videoWidth > 0, videoHeight > 0 else { return }
        let ratio = CGFloat(videoWidth) / CGFloat(videoHeight)

        // contentAspectRatio 는 타이틀바를 제외한 콘텐츠 영역의 비율을 제어
        window.contentAspectRatio = NSSize(width: ratio, height: 1.0)

        // 전체화면 중일 때는 프레임 크기 변경 애니메이션 건너뜀
        if window.styleMask.contains(.fullScreen) {
            return
        }

        // 현재 콘텐츠 폭 유지, 높이를 비율에 맞게 재계산
        let contentW  = window.contentView?.frame.width ?? 640
        let titlebarH = window.frame.height - (window.contentView?.frame.height ?? 0)
        let newContentH = (contentW / ratio).rounded()
        let newWindowH  = newContentH + titlebarH

        var f = window.frame
        f.origin.y  += f.height - newWindowH   // 창 상단 위치 고정
        f.size.height = newWindowH
        window.setFrame(f, display: true, animate: true)

        // minSize 도 동일 비율로 갱신
        let minW: CGFloat = 640
        window.minSize = NSSize(width: minW, height: (minW / ratio).rounded() + titlebarH)
    }

    @objc private func showColorAdjustmentPopover() {
        if let popover = colorAdjustmentPopover, popover.isShown {
            popover.close()
            return
        }

        let controller = ColorAdjustmentViewController()
        controller.currentAdjustment = currentColorAdjustment
        controller.onAdjustmentChanged = { [weak self] adjustment in
            guard let self else { return }
            let needReapplyColorSpace = (self.currentColorAdjustment.forceSRGB != adjustment.forceSRGB)
            self.currentColorAdjustment = adjustment
            self.previewView.updateColorAdjustment(adjustment)
            if needReapplyColorSpace {
                self.reapplyColorSpaceToCurrentDevice()
            }
        }

        let popover = NSPopover()
        popover.contentViewController = controller
        popover.behavior = .transient
        popover.show(relativeTo: colorTuneButton.bounds, of: colorTuneButton, preferredEdge: .maxY)
        self.colorAdjustmentPopover = popover
    }

    private func reapplyColorSpaceToCurrentDevice() {
        guard let device = currentInput?.device else { return }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            if currentColorAdjustment.forceSRGB && device.activeFormat.supportedColorSpaces.contains(.sRGB) {
                device.activeColorSpace = .sRGB
            } else if let defaultSpace = device.activeFormat.supportedColorSpaces.first {
                device.activeColorSpace = defaultSpace
            }
        } catch {}
    }

    @objc private func showAbout() {
        guard let contentView = window.contentView else { return }
        contentView.subviews.filter { $0 is AboutPanel }.forEach { $0.removeFromSuperview() }
        let panel = AboutPanel()
        panel.center(in: window)
        contentView.addSubview(panel)
    }

    @objc private func openDeveloperBlog() {
        NSWorkspace.shared.open(developerBlogURL)
    }

    @objc private func openGitHubRepo() {
        NSWorkspace.shared.open(githubRepoURL)
    }

    @objc private func showDonation() {
        guard let contentView = window.contentView else { return }
        contentView.subviews.filter { $0 is DonationPanel }.forEach { $0.removeFromSuperview() }
        let panel = DonationPanel()
        panel.center(in: window)
        contentView.addSubview(panel)
    }

    private var isSourceActive: Bool {
        session.isRunning || activeWiFiPeer != nil
    }

    @objc private func startRecording() {
        guard isSourceActive, !isRecording else {
            return
        }

        let panel = NSOpenPanel()
        panel.title = "녹화 저장 폴더 선택"
        panel.prompt = "선택"
        panel.message = "녹화 비디오를 저장할 폴더를 선택하세요."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false

        let savedPath = UserDefaults.standard.string(forKey: "recordingSaveDirectory")
        let defaultDirectory: URL
        if let savedPath, FileManager.default.fileExists(atPath: savedPath) {
            defaultDirectory = URL(fileURLWithPath: savedPath, isDirectory: true)
        } else {
            defaultDirectory = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Movies")
                .appendingPathComponent("ieum")
        }

        try? FileManager.default.createDirectory(at: defaultDirectory, withIntermediateDirectories: true)
        panel.directoryURL = defaultDirectory

        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let selectedURL = panel.url else {
                return
            }

            UserDefaults.standard.set(selectedURL.path, forKey: "recordingSaveDirectory")
            self.beginRecording(to: selectedURL)
        }
    }

    private func beginRecording(to directory: URL) {
        guard isSourceActive, !isRecording else { return }

        let isWiFiSource = (activeWiFiPeer != nil)
        if !isWiFiSource {
            sessionQueue.async { [weak self] in
                guard let self else { return }
                if self.currentAudioCaptureInput == nil {
                    self.session.beginConfiguration()
                    self.addAudioCaptureInputIfPossible()
                    self.session.commitConfiguration()
                }
            }
        }

        let fileURL = directory.appendingPathComponent("ieum-\(Self.captureTimestamp()).mp4")
        videoOutputQueue.async { [weak self] in
            guard let self else { return }
            self.recordingURL = fileURL
            self.recordingStartTime = nil
            self.assetWriter = nil
            self.assetWriterInput = nil
            self.assetWriterAudioInput = nil
            self.isRecording = true
        }
        showRecordingControls()
        statusLabel.stringValue = "녹화 중"
    }

    @objc private func stopRecording() {
        stopRecordingIfNeeded()
    }

    private func stopRecordingIfNeeded() {
        videoOutputQueue.async { [weak self] in
            self?.finishRecording()
        }
    }

    private func showRecordingControls() {
        videoButton.isHidden = true
        recordingIndicator.isHidden = false
        stopRecordingButton.isHidden = false
        startRecordingBlink()
    }

    private func hideRecordingControls() {
        recordingBlinkTimer?.invalidate()
        recordingBlinkTimer = nil
        recordingIndicator.alphaValue = 1
        recordingIndicator.isHidden = true
        stopRecordingButton.isHidden = true
        videoButton.isHidden = (appMode != .receiver)
    }

    private func startRecordingBlink() {
        recordingBlinkTimer?.invalidate()
        recordingBlinkTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.recordingIndicator.alphaValue = self.recordingIndicator.alphaValue == 1 ? 0.2 : 1
        }
    }

    @objc private func captureFrame() {
        guard let data = latestFramePNGData() else {
            captureStatusLabel.stringValue = "캡처 실패"
            captureStatusLabel.isHidden = false
            openCaptureFolderButton.isHidden = true
            return
        }

        do {
            let directory = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Pictures")
                .appendingPathComponent("ieum")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

            let fileURL = directory.appendingPathComponent("ieum-\(Self.captureTimestamp()).png")
            try data.write(to: fileURL)
            showSaveMessage("캡처 저장됨", directory: directory)
        } catch {
            captureStatusLabel.stringValue = "캡처 저장 실패"
            captureStatusLabel.isHidden = false
            openCaptureFolderButton.isHidden = true
        }
    }

    @objc private func openCaptureFolder() {
        guard let lastSavedDirectory else {
            return
        }

        NSWorkspace.shared.open(lastSavedDirectory)
        hideCaptureFolderButton()
    }

    private func showSaveMessage(_ message: String, directory: URL) {
        lastSavedDirectory = directory
        captureStatusLabel.stringValue = message
        captureStatusLabel.isHidden = false
        openCaptureFolderButton.isHidden = false
    }

    private func hideCaptureFolderButton() {
        captureStatusLabel.isHidden = true
        openCaptureFolderButton.isHidden = true
    }

    private static func captureTimestamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter.string(from: Date())
    }

    private func latestFramePNGData() -> Data? {
        let pixelBuffer = frameQueue.sync {
            latestPixelBuffer
        }

        guard let pixelBuffer else {
            return nil
        }

        var image = CIImage(cvPixelBuffer: pixelBuffer)
        if !currentColorAdjustment.isDefault {
            if let filter = CIFilter(name: "CIColorControls") {
                filter.setValue(image, forKey: kCIInputImageKey)
                filter.setValue(currentColorAdjustment.brightness, forKey: kCIInputBrightnessKey)
                filter.setValue(currentColorAdjustment.contrast, forKey: kCIInputContrastKey)
                filter.setValue(currentColorAdjustment.saturation, forKey: kCIInputSaturationKey)
                if let output = filter.outputImage {
                    image = output
                }
            }
            if abs(currentColorAdjustment.blackLevel) > 0.001,
               let matrixFilter = CIFilter(name: "CIColorMatrix") {
                matrixFilter.setValue(image, forKey: kCIInputImageKey)
                let b = CGFloat(currentColorAdjustment.blackLevel)
                let bias = CIVector(x: b, y: b, z: b, w: 0.0)
                matrixFilter.setValue(bias, forKey: "inputBiasVector")
                if let output = matrixFilter.outputImage {
                    image = output
                }
            }
        }
        guard let cgImage = ciContext.createCGImage(image, from: image.extent) else {
            return nil
        }

        return NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:])
    }

    private func startSelectedReceiverSource() {
        let popupIndex = devicePopup.indexOfSelectedItem
        let sourceIndex = popupIndex - 1
        guard receiverSources.indices.contains(sourceIndex) else {
            return
        }

        switch receiverSources[sourceIndex] {
        case .usb(let device):
            stopWiFiReconnectTimer()
            disconnectWiFiPeer()
            previewView.setWiFiMode(false)
            presetPopup.isEnabled = true
            audioControlButton.isEnabled = !audioDevices.isEmpty
            startUSBDevice(device)
        case .wifi(let peer):
            stopUSBCapture()
            connectWiFiPeer(peer)
        }
    }

    private func stopUSBCapture() {
        audioMonitor.stop()
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.isRunning {
                self.session.stopRunning()
            }
            self.session.beginConfiguration()
            if let oldInput = self.currentInput {
                self.session.removeInput(oldInput)
                self.currentInput = nil
            }
            if let oldAudio = self.currentAudioCaptureInput {
                self.session.removeInput(oldAudio)
                self.currentAudioCaptureInput = nil
            }
            self.session.commitConfiguration()
        }
    }

    private func connectWiFiPeer(_ peer: WiFiCastPeer) {
        stopWiFiReconnectTimer()
        disconnectWiFiPeer()

        activeWiFiPeer = peer
        AutoStartSettings.shared.lastWiFiPeerName = peer.name
        wifiVideoWidth = 0
        wifiVideoHeight = 0

        previewView.setWiFiMode(true)
        placeholderView.isHidden = true
        presetPopup.isEnabled = false
        audioControlButton.isEnabled = false

        let outputVolume = Float(isAudioMuted ? 0 : volumeLevel / 10)
        wifiAudioPlayer.volume = outputVolume
        wifiAudioPlayer.start()

        let receiver = WiFiCastReceiver()
        receiver.onStateChanged = { [weak self] message in
            self?.statusLabel.stringValue = message
        }
        receiver.onMetadataReceived = { [weak self] hello in
            guard let self else { return }
            let audioText = hello.audioEnabled ? "소리 켜짐" : "소리 없음"
            self.statusLabel.stringValue = "[Wi-Fi] \(hello.hostName) · \(hello.width)×\(hello.height) \(hello.fps)fps"
            self.statusLabel.toolTip = "\(hello.hostName)\n해상도: \(hello.width)×\(hello.height)\n프레임: \(hello.fps)fps\n오디오: \(audioText)"
        }
        receiver.onFirstFrameReceived = { [weak self] width, height in
            guard let self, let activePeer = self.activeWiFiPeer else { return }
            self.statusLabel.stringValue = "[Wi-Fi] \(activePeer.name) · \(width)×\(height) 수신 중"
        }
        receiver.onVideoFrame = { [weak self] pixelBuffer, timestampUs in
            self?.handleWiFiVideoFrame(pixelBuffer, timestampUs: timestampUs)
        }
        receiver.onAudioData = { [weak self] pcmData, timestampUs in
            self?.handleWiFiAudioData(pcmData, timestampUs: timestampUs)
        }
        receiver.onDisconnected = { [weak self] reason in
            guard let self else { return }
            self.stopRecordingIfNeeded()
            self.disconnectWiFiPeer()
            self.placeholderView.isHidden = false
            self.placeholderView.reload()
            if self.appMode == .receiver {
                self.isWiFiReconnecting = AutoStartSettings.shared.autoConnectWiFiReceiver
                self.statusLabel.stringValue = AutoStartSettings.shared.autoConnectWiFiReceiver
                    ? "Wi-Fi 송신 Mac 재연결 대기 중..."
                    : (reason ?? "Wi-Fi 연결 종료")
                self.reloadReceiverPopup()
                if AutoStartSettings.shared.autoConnectWiFiReceiver {
                    self.startWiFiReconnectTimer()
                }
                self.startWiFiDiscoveryTimer()
            } else {
                self.statusLabel.stringValue = reason ?? "Wi-Fi 연결 종료"
                self.reloadReceiverPopup()
            }
        }

        wifiReceiver = receiver
        receiver.connect(to: peer)
    }

    private func startWiFiReconnectTimer() {
        stopWiFiReconnectTimer()
        wifiReconnectTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
            guard let self,
                  self.appMode == .receiver,
                  self.activeWiFiPeer == nil,
                  !self.session.isRunning,
                  AutoStartSettings.shared.autoConnectWiFiReceiver else {
                self?.stopWiFiReconnectTimer()
                return
            }
            if !self.wifiPeers.isEmpty {
                self.reloadReceiverPopup()
            }
        }
    }

    private func stopWiFiReconnectTimer() {
        wifiReconnectTimer?.invalidate()
        wifiReconnectTimer = nil
    }

    private func startWiFiDiscoveryTimer() {
        stopWiFiDiscoveryTimer()
        wifiDiscoveryTimer = Timer.scheduledTimer(withTimeInterval: 5.0, repeats: true) { [weak self] _ in
            guard let self,
                  self.appMode == .receiver else {
                self?.stopWiFiDiscoveryTimer()
                return
            }
            guard self.activeWiFiPeer == nil, !self.session.isRunning else {
                return
            }
            if self.wifiPeers.isEmpty && Date().timeIntervalSince(self.lastWiFiBrowserRestartTime) >= 8.0 {
                self.lastWiFiBrowserRestartTime = Date()
                self.wifiBrowser.start()
            }
        }
    }

    private func stopWiFiDiscoveryTimer() {
        wifiDiscoveryTimer?.invalidate()
        wifiDiscoveryTimer = nil
    }

    private func presentWiFiPeerSearchModal() {
        guard appMode == .receiver,
              wifiPeerSearchController == nil else {
            return
        }

        let controller = WiFiPeerSearchWindowController()
        controller.onStartSearch = { [weak self] in
            guard let self else { return }
            self.lastWiFiBrowserRestartTime = Date()
            self.wifiBrowser.start()
            self.startWiFiDiscoveryTimer()
            if !self.wifiPeers.isEmpty {
                controller.updatePeers(self.wifiPeers)
            }
        }
        controller.onSelectPeer = { [weak self] peer in
            guard let self else { return }
            self.dismissWiFiPeerSearchModal()
            self.connectToDiscoveredWiFiPeer(peer)
        }
        controller.onClose = { [weak self] in
            self?.dismissWiFiPeerSearchModal()
        }

        guard let sheetWindow = controller.window else { return }
        wifiPeerSearchController = controller
        window.beginSheet(sheetWindow, completionHandler: nil)
    }

    private func dismissWiFiPeerSearchModal() {
        guard let controller = wifiPeerSearchController,
              let sheetWindow = controller.window else {
            return
        }
        wifiPeerSearchController = nil
        window.endSheet(sheetWindow)
    }

    private func connectToDiscoveredWiFiPeer(_ peer: WiFiCastPeer) {
        isWiFiReconnecting = false
        stopWiFiReconnectTimer()

        if let idx = receiverSources.firstIndex(where: {
            if case .wifi(let existing) = $0 { return existing.id == peer.id }
            return false
        }) {
            devicePopup.selectItem(at: idx + 1)
        }
        placeholderView.isHidden = true
        stopUSBCapture()
        connectWiFiPeer(peer)
    }

    private func disconnectWiFiPeer() {
        activeWiFiPeer = nil
        wifiVideoWidth = 0
        wifiVideoHeight = 0
        wifiReceiver?.disconnect()
        wifiReceiver = nil
        wifiAudioPlayer.stop()
        previewView.clearWiFiDisplay()
        previewView.setWiFiMode(false)
        presetPopup.isEnabled = true
        audioControlButton.isEnabled = !audioDevices.isEmpty
    }

    private func handleWiFiVideoFrame(_ pixelBuffer: CVPixelBuffer, timestampUs: Int64) {
        frameQueue.async { [weak self] in
            self?.latestPixelBuffer = pixelBuffer
        }

        let width = Int32(CVPixelBufferGetWidth(pixelBuffer))
        let height = Int32(CVPixelBufferGetHeight(pixelBuffer))
        if width > 0, height > 0, (width != wifiVideoWidth || height != wifiVideoHeight) {
            wifiVideoWidth = width
            wifiVideoHeight = height
            DispatchQueue.main.async { [weak self] in
                self?.adjustWindowAspectRatio(videoWidth: width, videoHeight: height)
            }
        }

        DispatchQueue.main.async { [weak self] in
            guard let self, self.activeWiFiPeer != nil else { return }
            self.previewView.displayWiFiPixelBuffer(pixelBuffer)
        }

        videoOutputQueue.async { [weak self] in
            guard let self, self.isRecording else { return }

            var formatDesc: CMVideoFormatDescription?
            guard CMVideoFormatDescriptionCreateForImageBuffer(
                allocator: kCFAllocatorDefault,
                imageBuffer: pixelBuffer,
                formatDescriptionOut: &formatDesc
            ) == noErr, let formatDesc else {
                return
            }

            var recordTiming = CMSampleTimingInfo(
                duration: .invalid,
                presentationTimeStamp: CMTime(value: timestampUs, timescale: 1_000_000),
                decodeTimeStamp: .invalid
            )
            var recordSampleBuffer: CMSampleBuffer?
            if CMSampleBufferCreateReadyWithImageBuffer(
                allocator: kCFAllocatorDefault,
                imageBuffer: pixelBuffer,
                formatDescription: formatDesc,
                sampleTiming: &recordTiming,
                sampleBufferOut: &recordSampleBuffer
            ) == noErr, let recordSampleBuffer {
                self.appendWiFiVideoSampleBuffer(recordSampleBuffer)
            }
        }
    }

    private func handleWiFiAudioData(_ pcmData: Data, timestampUs: Int64) {
        wifiAudioPlayer.enqueue(pcmData: pcmData)
        guard let audioSampleBuffer = WiFiAudioPlayer.makeAudioSampleBuffer(pcmData: pcmData, timestampUs: timestampUs) else {
            return
        }
        videoOutputQueue.async { [weak self] in
            self?.appendWiFiAudioSampleBuffer(audioSampleBuffer)
        }
    }

    private func startUSBDevice(_ device: AVCaptureDevice) {
        let presetIndex = presetPopup.indexOfSelectedItem
        statusLabel.stringValue = "\(device.localizedName) 연결 중..."

        sessionQueue.async { [weak self] in
            guard let self else { return }
            var didBeginConfiguration = false

            do {
                let input = try AVCaptureDeviceInput(device: device)

                self.session.beginConfiguration()
                didBeginConfiguration = true
                self.session.sessionPreset = .high

                if let currentInput = self.currentInput {
                    self.session.removeInput(currentInput)
                }

                guard self.session.canAddInput(input) else {
                    throw MonitorError.inputUnavailable
                }

                self.session.addInput(input)
                self.currentInput = input
                self.configureVideoOutputIfNeeded()
                self.configureAudioCaptureOutputIfNeeded()
                let audioDeviceName = self.startSelectedAudioIfPossible()
                self.addAudioCaptureInputIfPossible()
                let appliedInfo = self.applyPreset(at: presetIndex, to: device)
                self.session.commitConfiguration()
                didBeginConfiguration = false

                if !self.session.isRunning {
                    self.session.startRunning()
                }

                DispatchQueue.main.async {
                    if let info = appliedInfo {
                        self.adjustWindowAspectRatio(videoWidth: info.width, videoHeight: info.height)
                        self.needsAspectRatioUpdate = false
                        let videoDesc = "\(info.height)p \(info.fps)fps [\(info.codecName)]"
                        if let audioDeviceName {
                            let displayAudioName = audioDeviceName.localizedCaseInsensitiveContains("macrosilicon") ? "ieum" : audioDeviceName
                            self.statusLabel.stringValue = "\(videoDesc) · \(displayAudioName)"
                            self.statusLabel.toolTip = "\(device.localizedName)\n해상도: \(info.width)x\(info.height)\n프레임: \(info.fps)fps\n코덱: \(info.codecName)\n오디오: \(audioDeviceName)"
                        } else {
                            self.statusLabel.stringValue = "\(device.localizedName) (\(videoDesc))"
                            self.statusLabel.toolTip = "\(device.localizedName)\n해상도: \(info.width)x\(info.height)\n프레임: \(info.fps)fps\n코덱: \(info.codecName)"
                        }
                    } else {
                        self.needsAspectRatioUpdate = true
                        if let audioDeviceName {
                            let displayAudioName = audioDeviceName.localizedCaseInsensitiveContains("macrosilicon") ? "ieum" : audioDeviceName
                            self.statusLabel.stringValue = "오디오: \(displayAudioName)"
                        } else {
                            self.statusLabel.stringValue = "\(device.localizedName) 자동 표시 중"
                        }
                    }
                }
            } catch {
                if didBeginConfiguration {
                    self.session.commitConfiguration()
                }
                DispatchQueue.main.async {
                    self.statusLabel.stringValue = "연결 실패: \(error.localizedDescription)"
                }
            }
        }
    }

    private func startSelectedAudioIfPossible() -> String? {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            return nil
        }

        guard let selectedAudioDeviceID,
              let audioDevice = audioDevices.first(where: { $0.uid == selectedAudioDeviceID }) else {
            return nil
        }

        do {
            audioMonitor.volume = Float(isAudioMuted ? 0 : volumeLevel / 10)
            try audioMonitor.start(deviceUID: audioDevice.uid)
            return audioDevice.name
        } catch {
            return nil
        }
    }

    private func applyAudioVolume() {
        let outputVolume = Float(isAudioMuted ? 0 : volumeLevel / 10)
        audioMonitor.volume = outputVolume
        wifiAudioPlayer.volume = outputVolume
        volumeButton.image = isAudioMuted || volumeLevel == 0 ? NSImage.volumeOffIcon() : NSImage.volumeIcon()
    }

    private func configureVideoOutputIfNeeded() {
        guard !session.outputs.contains(videoOutput) else { return }
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.setSampleBufferDelegate(self, queue: videoOutputQueue)
        if session.canAddOutput(videoOutput) { session.addOutput(videoOutput) }
    }

    private func configureAudioCaptureOutputIfNeeded() {
        guard !session.outputs.contains(audioDataOutput) else { return }
        audioDataOutput.setSampleBufferDelegate(self, queue: audioDataQueue)
        if session.canAddOutput(audioDataOutput) {
            session.addOutput(audioDataOutput)
            audioDataOutput.connection(with: .audio)?.isEnabled = true
        }
    }

    private func findAudioCaptureDevice(matching uid: String?) -> AVCaptureDevice? {
        if let uid, let device = AVCaptureDevice(uniqueID: uid) {
            return device
        }

        let discoverySession: AVCaptureDevice.DiscoverySession
        if #available(macOS 14.0, *) {
            discoverySession = AVCaptureDevice.DiscoverySession(
                deviceTypes: [.microphone, .builtInMicrophone, .externalUnknown],
                mediaType: .audio,
                position: .unspecified
            )
        } else {
            discoverySession = AVCaptureDevice.DiscoverySession(
                deviceTypes: [.builtInMicrophone, .externalUnknown],
                mediaType: .audio,
                position: .unspecified
            )
        }
        let avDevices = discoverySession.devices

        if let uid {
            if let match = avDevices.first(where: { $0.uniqueID == uid }) {
                return match
            }
            if let coreDevice = audioDevices.first(where: { $0.uid == uid }) {
                if let match = avDevices.first(where: { $0.localizedName == coreDevice.name }) {
                    return match
                }
                if let match = avDevices.first(where: {
                    $0.localizedName.localizedCaseInsensitiveContains(coreDevice.name) ||
                    coreDevice.name.localizedCaseInsensitiveContains($0.localizedName)
                }) {
                    return match
                }
            }
        }

        if let videoName = currentInput?.device.localizedName {
            if let match = avDevices.first(where: {
                $0.localizedName.localizedCaseInsensitiveContains(videoName) ||
                videoName.localizedCaseInsensitiveContains($0.localizedName)
            }) {
                return match
            }
        }

        return AVCaptureDevice.default(for: .audio)
    }

    /// 선택된 CoreAudio 오디오 장치를 AVCapture 입력으로도 추가 (녹화 시 오디오 트랙 확보)
    private func addAudioCaptureInputIfPossible() {
        // 기존 오디오 캡처 입력 제거
        if let old = currentAudioCaptureInput {
            session.removeInput(old)
            currentAudioCaptureInput = nil
        }

        guard let avDevice = findAudioCaptureDevice(matching: selectedAudioDeviceID),
              let input = try? AVCaptureDeviceInput(device: avDevice),
              session.canAddInput(input) else {
            return
        }

        session.addInput(input)
        currentAudioCaptureInput = input
        audioDataOutput.connection(with: .audio)?.isEnabled = true
    }

    private struct AppliedFormatInfo {
        let width: Int32
        let height: Int32
        let fps: Int
        let codecName: String
        let isUncompressed: Bool
    }

    private func isUncompressedFormat(_ subType: FourCharCode) -> Bool {
        return subType == kCVPixelFormatType_422YpCbCr8 ||
               subType == kCVPixelFormatType_422YpCbCr8_yuvs ||
               subType == kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange ||
               subType == kCVPixelFormatType_420YpCbCr8BiPlanarFullRange ||
               subType == kCVPixelFormatType_32BGRA ||
               subType == kCVPixelFormatType_32ARGB
    }

    private func isMJPEGFormat(_ subType: FourCharCode) -> Bool {
        return subType == kCMVideoCodecType_JPEG ||
               subType == kCMVideoCodecType_JPEG_OpenDML
    }

    private func applyPreset(at index: Int, to device: AVCaptureDevice) -> AppliedFormatInfo? {
        guard CapturePreset.all.indices.contains(index) else {
            return nil
        }

        let preset = CapturePreset.all[index]
        guard let match = bestFormat(for: preset, in: device.formats) else {
            return nil
        }

        do {
            try device.lockForConfiguration()
        } catch {
            return nil
        }
        defer {
            device.unlockForConfiguration()
        }

        let format = match.format
        let actualFPS = match.actualFPS

        device.activeFormat = format
        if currentColorAdjustment.forceSRGB && device.activeFormat.supportedColorSpaces.contains(.sRGB) {
            device.activeColorSpace = .sRGB
        }

        let desc = format.formatDescription
        let dims = CMVideoFormatDescriptionGetDimensions(desc)
        let subType = CMFormatDescriptionGetMediaSubType(desc)
        let isUncomp = isUncompressedFormat(subType)
        let codecName = isUncomp ? "비압축 YUV" : (isMJPEGFormat(subType) ? "MJPEG" : "기타")

        return AppliedFormatInfo(
            width: dims.width,
            height: dims.height,
            fps: Int(round(actualFPS)),
            codecName: codecName,
            isUncompressed: isUncomp
        )
    }

    private func bestFormat(for preset: CapturePreset, in formats: [AVCaptureDevice.Format]) -> (format: AVCaptureDevice.Format, actualFPS: Double)? {
        guard !formats.isEmpty else { return nil }

        func score(for format: AVCaptureDevice.Format) -> (score: Double, chosenFPS: Double) {
            let desc = format.formatDescription
            let dims = CMVideoFormatDescriptionGetDimensions(desc)
            let subType = CMFormatDescriptionGetMediaSubType(desc)
            let ranges = format.videoSupportedFrameRateRanges
            let maxFormatFPS = ranges.map(\.maxFrameRate).max() ?? 0

            var totalScore: Double = 0

            // 1. 해상도 점수 (정확히 일치하면 200,000점)
            if dims.width == preset.width && dims.height == preset.height {
                totalScore += 200_000
            } else {
                let diff = abs(Double(dims.width * dims.height) - Double(preset.width * preset.height))
                totalScore += max(0, 100_000 - diff / 100)
            }

            // 2. 코덱 점수
            let uncomp = isUncompressedFormat(subType)
            let mjpeg = isMJPEGFormat(subType)

            switch preset.codecPreference {
            case .uncompressed:
                if uncomp {
                    totalScore += 100_000
                    if subType == kCVPixelFormatType_422YpCbCr8 || subType == kCVPixelFormatType_422YpCbCr8_yuvs {
                        totalScore += 5_000
                    }
                } else if mjpeg {
                    totalScore -= 50_000
                }
            case .mjpeg:
                if mjpeg {
                    totalScore += 100_000
                } else if uncomp {
                    totalScore -= 20_000
                }
            case .any:
                // 기본 모드: 비압축 포맷이 25fps 이상 지원하면 비압축 우선, 저프레임이면 고프레임 MJPEG 선택
                if uncomp {
                    if maxFormatFPS >= 25 {
                        totalScore += 20_000
                    } else {
                        totalScore += 5_000
                    }
                }
            }

            // 3. FPS 점수 및 chosenFPS 결정 (스마트 폴백: 지원하는 최고 FPS 선택)
            let chosenFPS: Double
            if ranges.contains(where: { $0.minFrameRate <= preset.fps && preset.fps <= $0.maxFrameRate }) {
                totalScore += 50_000
                chosenFPS = preset.fps
            } else {
                chosenFPS = maxFormatFPS
                totalScore += min(chosenFPS, preset.fps) * 500
            }

            return (totalScore, chosenFPS)
        }

        guard let best = formats.map({ ($0, score(for: $0)) }).max(by: { $0.1.score < $1.1.score }) else {
            return nil
        }
        return (best.0, best.1.chosenFPS)
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        // ── 오디오 처리 ─────────────────────────────────────
        if output === audioDataOutput {
            guard isRecording,
                  let writer = assetWriter,
                  writer.status == .writing,
                  let audioInput = assetWriterAudioInput,
                  audioInput.isReadyForMoreMediaData,
                  let startTime = recordingStartTime else { return }

            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
            guard CMTIME_IS_VALID(pts), pts >= startTime else { return }

            audioInput.append(sampleBuffer)
            return
        }

        // ── 비디오 처리 ─────────────────────────────────────
        // 자동 모드: 첫 프레임에서 실제 영상 치수를 감지해 창 비율 조정
        if needsAspectRatioUpdate,
           let fmt = CMSampleBufferGetFormatDescription(sampleBuffer) {
            let dim = CMVideoFormatDescriptionGetDimensions(fmt)
            needsAspectRatioUpdate = false
            DispatchQueue.main.async { [weak self] in
                self?.adjustWindowAspectRatio(videoWidth: dim.width, videoHeight: dim.height)
            }
        }

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return
        }

        frameQueue.async { [weak self] in
            self?.latestPixelBuffer = pixelBuffer
        }

        guard isRecording else {
            return
        }

        if assetWriter == nil {
            do {
                try startAssetWriter(with: sampleBuffer)
            } catch {
                isRecording = false
                DispatchQueue.main.async { [weak self] in
                    self?.hideRecordingControls()
                    self?.statusLabel.stringValue = "녹화 실패"
                }
                return
            }
        }

        guard let assetWriterInput,
              assetWriterInput.isReadyForMoreMediaData,
              assetWriter?.status == .writing else {
            return
        }

        assetWriterInput.append(sampleBuffer)
    }

    private func appendWiFiVideoSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard isRecording else { return }

        if assetWriter == nil {
            do {
                try startAssetWriter(with: sampleBuffer)
            } catch {
                isRecording = false
                DispatchQueue.main.async { [weak self] in
                    self?.hideRecordingControls()
                    self?.statusLabel.stringValue = "녹화 실패"
                }
                return
            }
        }

        guard let assetWriterInput,
              assetWriterInput.isReadyForMoreMediaData,
              assetWriter?.status == .writing else {
            return
        }

        assetWriterInput.append(sampleBuffer)
    }

    private func appendWiFiAudioSampleBuffer(_ sampleBuffer: CMSampleBuffer) {
        guard isRecording,
              let writer = assetWriter,
              writer.status == .writing,
              let audioInput = assetWriterAudioInput,
              audioInput.isReadyForMoreMediaData,
              let startTime = recordingStartTime else {
            return
        }

        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard CMTIME_IS_VALID(pts), pts >= startTime else { return }
        audioInput.append(sampleBuffer)
    }

    private func startAssetWriter(with sampleBuffer: CMSampleBuffer) throws {
        guard let recordingURL,
              let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            throw MonitorError.recordingUnavailable
        }

        let dimensions = CVImageBufferGetEncodedSize(pixelBuffer)
        let writer = try AVAssetWriter(outputURL: recordingURL, fileType: .mp4)

        // 비디오 트랙
        let videoInput = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: Int(dimensions.width),
                AVVideoHeightKey: Int(dimensions.height)
            ]
        )
        videoInput.expectsMediaDataInRealTime = true
        guard writer.canAdd(videoInput) else { throw MonitorError.recordingUnavailable }
        writer.add(videoInput)

        // 오디오 트랙 (AAC 인코딩: MP4 컨테이너 표준)
        if currentAudioCaptureInput != nil || activeWiFiPeer != nil {
            let audioOutputSettings: [String: Any] = [
                AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                AVSampleRateKey: 48000,
                AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 128000
            ]
            let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioOutputSettings)
            audioInput.expectsMediaDataInRealTime = true
            if writer.canAdd(audioInput) {
                writer.add(audioInput)
                assetWriterAudioInput = audioInput
            }
        }

        writer.startWriting()
        let startTime = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        writer.startSession(atSourceTime: startTime)
        recordingStartTime = startTime

        assetWriter      = writer
        assetWriterInput = videoInput
    }

    private func finishRecording() {
        guard isRecording else { return }

        isRecording = false
        recordingStartTime = nil
        assetWriterInput?.markAsFinished()
        assetWriterAudioInput?.markAsFinished()   // 오디오 트랙 종료

        guard let writer = assetWriter else {
            DispatchQueue.main.async { [weak self] in
                self?.hideRecordingControls()
                self?.statusLabel.stringValue = "녹화 실패"
            }
            return
        }

        let savedDirectory = recordingURL?.deletingLastPathComponent()
        writer.finishWriting { [weak self] in
            DispatchQueue.main.async {
                guard let self else { return }
                self.hideRecordingControls()
                if writer.status == .completed, let savedDirectory {
                    self.showSaveMessage("녹화 저장됨", directory: savedDirectory)
                } else {
                    self.captureStatusLabel.stringValue = "녹화 실패"
                    self.captureStatusLabel.isHidden = false
                    self.openCaptureFolderButton.isHidden = true
                }
            }
        }

        assetWriter           = nil
        assetWriterInput      = nil
        assetWriterAudioInput = nil
        recordingURL          = nil
        recordingStartTime    = nil
    }
}
