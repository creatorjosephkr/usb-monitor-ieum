import AppKit

final class WiFiSenderView: NSView {
    var onSwitchToReceiver: (() -> Void)?
    var onShowModeSelection: (() -> Void)?
    var onAutomationSettingsChanged: (() -> Void)?

    private let sender = WiFiCastSender()
    private var displays: [WiFiDisplayInfo] = []
    private var isSharing = false
    private var autoStartRetryWorkItem: DispatchWorkItem?

    private let statusDot = NSView()
    private let statusTextLabel = NSTextField(labelWithString: "공유 대기 중")
    private let hostLabel = NSTextField(labelWithString: "")
    private let displayPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let refreshButton = NSButton(title: "새로고침", target: nil, action: nil)
    private let presetPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let includeAudioCheckbox = NSButton(checkboxWithTitle: "시스템 소리 함께 공유 (48kHz 스테레오)", target: nil, action: nil)
    private let toggleShareButton = NSButton(title: "화면 공유 시작", target: nil, action: nil)
    private let statsLabel = NSTextField(labelWithString: "연결된 수신 Mac: 0대")

    private let loginAutoStartCheckbox = NSButton(checkboxWithTitle: "로그인 시 앱 자동 실행", target: nil, action: nil)
    private let autoSenderModeCheckbox = NSButton(checkboxWithTitle: "실행 시 자동 송신 전환", target: nil, action: nil)
    private let autoDelayPopup = NSPopUpButton(frame: .zero, pullsDown: false)

    private let permissionHintLabel = NSTextField(wrappingLabelWithString: "처음 송신 시 macOS 화면 기록 권한 허용이 필요합니다.")
    private let openSettingsButton = NSButton(title: "시스템 설정 열기", target: nil, action: nil)
    private let switchToReceiverButton = NSButton(title: "수신 모드로 전환", target: nil, action: nil)
    private let backToModeButton = NSButton(title: "모드 선택 화면", target: nil, action: nil)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupUI()
        bindSender()
        reloadSettingsUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func reloadSettingsUI() {
        let settings = AutoStartSettings.shared
        if let presetIdx = WiFiCastQualityPreset.all.firstIndex(where: { $0.id == settings.lastSenderPresetID }) {
            presetPopup.selectItem(at: presetIdx)
        }
        includeAudioCheckbox.state = settings.lastSenderIncludeAudio ? .on : .off
        loginAutoStartCheckbox.state = LoginItemManager.isEnabled ? .on : .off
        autoSenderModeCheckbox.state = (settings.autoStartMode == .sender) ? .on : .off
        if let delayIdx = AutoStartSettings.delayOptions.firstIndex(where: { $0.seconds == settings.autoStartDelaySeconds }) {
            autoDelayPopup.selectItem(at: delayIdx)
        }
        autoDelayPopup.isEnabled = (settings.autoStartMode == .sender)
    }

    func refreshDisplays(autoStart: Bool = false, retryCount: Int = 0) {
        autoStartRetryWorkItem?.cancel()
        autoStartRetryWorkItem = nil

        WiFiCastSender.loadAvailableDisplays { [weak self] result in
            guard let self else { return }
            self.displayPopup.removeAllItems()

            switch result {
            case .success(let loadedDisplays):
                self.displays = loadedDisplays
                if loadedDisplays.isEmpty {
                    self.displayPopup.addItem(withTitle: "공유 가능한 디스플레이 없음")
                    self.displayPopup.isEnabled = false
                    self.toggleShareButton.isEnabled = false

                    if autoStart, retryCount < 5 {
                        self.scheduleAutoStartRetry(retryCount: retryCount + 1, reason: "디스플레이 초기화 대기 중...")
                    }
                } else {
                    self.displayPopup.addItems(withTitles: loadedDisplays.map(\.title))
                    let savedDisplayID = AutoStartSettings.shared.lastSenderDisplayID
                    if let savedIdx = loadedDisplays.firstIndex(where: { $0.displayID == savedDisplayID }) {
                        self.displayPopup.selectItem(at: savedIdx)
                    }
                    self.displayPopup.isEnabled = !self.isSharing
                    self.toggleShareButton.isEnabled = true

                    if autoStart, !self.isSharing {
                        if WiFiCastSender.localIPv4Address() == nil && retryCount < 5 {
                            self.scheduleAutoStartRetry(retryCount: retryCount + 1, reason: "Wi-Fi 네트워크 연결 대기 중...")
                        } else {
                            self.startSharing()
                        }
                    }
                }
            case .failure(let error):
                self.displays = []
                self.displayPopup.addItem(withTitle: "디스플레이 로드 실패 (권한 확인)")
                self.displayPopup.isEnabled = false
                self.toggleShareButton.isEnabled = false
                self.statusTextLabel.stringValue = "화면 기록 권한을 허용한 뒤 새로고침하세요."
                self.permissionHintLabel.stringValue = error.localizedDescription

                if autoStart, retryCount < 5 {
                    self.scheduleAutoStartRetry(retryCount: retryCount + 1, reason: "화면 기록 초기화 대기 중...")
                }
            }
        }
    }

    private func scheduleAutoStartRetry(retryCount: Int, reason: String) {
        statusTextLabel.stringValue = "\(reason) (\(retryCount)/5)"
        let workItem = DispatchWorkItem { [weak self] in
            self?.refreshDisplays(autoStart: true, retryCount: retryCount)
        }
        autoStartRetryWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: workItem)
    }

    func stopSharingIfNeeded() {
        autoStartRetryWorkItem?.cancel()
        autoStartRetryWorkItem = nil
        guard isSharing else { return }
        sender.stop()
        updateSharingUI(active: false, message: "공유 중지됨")
    }

    private func bindSender() {
        sender.onStateChanged = { [weak self] active, message in
            self?.updateSharingUI(active: active, message: message)
        }
        sender.onStatsUpdated = { [weak self] stats in
            guard let self, self.isSharing else { return }
            let fpsText = String(format: "%.0f", stats.fps)
            let mbpsText = String(format: "%.1f", stats.bitrateMbps)
            self.statsLabel.stringValue = "연결된 수신 Mac: \(stats.connectedClients)대 · \(stats.width)×\(stats.height) · \(fpsText)fps · \(mbpsText) Mbps"
        }
        sender.onError = { [weak self] message in
            guard let self else { return }
            self.updateSharingUI(active: false, message: "공유 오류")
            self.statsLabel.stringValue = message
        }
    }

    private func setupUI() {
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.06, alpha: 1).cgColor

        let card = NSView()
        card.wantsLayer = true
        card.layer?.backgroundColor = NSColor(white: 0.11, alpha: 1).cgColor
        card.layer?.cornerRadius = 14
        card.layer?.borderWidth = 1
        card.layer?.borderColor = NSColor(white: 0.22, alpha: 1).cgColor
        card.translatesAutoresizingMaskIntoConstraints = false

        let headerTitle = NSTextField(labelWithString: "Wi-Fi 송신 모드 (내 화면 공유)")
        headerTitle.font = .systemFont(ofSize: 20, weight: .bold)
        headerTitle.textColor = .white

        let hostName = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        let ipText = WiFiCastSender.localIPv4Address().map { " (\($0))" } ?? ""
        hostLabel.stringValue = "내 기기 이름: \(hostName)\(ipText) · 같은 Wi-Fi의 이음 앱에서 자동 탐색됩니다."
        hostLabel.font = .systemFont(ofSize: 12.5)
        hostLabel.textColor = NSColor(white: 0.65, alpha: 1)

        statusDot.wantsLayer = true
        statusDot.layer?.cornerRadius = 5
        statusDot.layer?.backgroundColor = NSColor.systemGray.cgColor
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        statusDot.widthAnchor.constraint(equalToConstant: 10).isActive = true
        statusDot.heightAnchor.constraint(equalToConstant: 10).isActive = true

        statusTextLabel.font = .systemFont(ofSize: 13.5, weight: .semibold)
        statusTextLabel.textColor = .white

        let statusRow = NSStackView(views: [statusDot, statusTextLabel])
        statusRow.orientation = .horizontal
        statusRow.alignment = .centerY
        statusRow.spacing = 8

        let displayLabel = NSTextField(labelWithString: "공유할 디스플레이")
        displayLabel.font = .systemFont(ofSize: 12.5, weight: .medium)
        displayLabel.textColor = NSColor(white: 0.78, alpha: 1)
        displayLabel.widthAnchor.constraint(equalToConstant: 120).isActive = true

        displayPopup.widthAnchor.constraint(equalToConstant: 280).isActive = true
        displayPopup.target = self
        displayPopup.action = #selector(displayChanged)
        refreshButton.target = self
        refreshButton.action = #selector(refreshClicked)
        refreshButton.bezelStyle = .rounded

        let displayRow = NSStackView(views: [displayLabel, displayPopup, refreshButton])
        displayRow.orientation = .horizontal
        displayRow.alignment = .centerY
        displayRow.spacing = 10

        let presetLabel = NSTextField(labelWithString: "화질 / 프레임")
        presetLabel.font = .systemFont(ofSize: 12.5, weight: .medium)
        presetLabel.textColor = NSColor(white: 0.78, alpha: 1)
        presetLabel.widthAnchor.constraint(equalToConstant: 120).isActive = true

        presetPopup.addItems(withTitles: WiFiCastQualityPreset.all.map(\.title))
        presetPopup.target = self
        presetPopup.action = #selector(presetChanged)
        presetPopup.widthAnchor.constraint(equalToConstant: 280).isActive = true

        let presetRow = NSStackView(views: [presetLabel, presetPopup])
        presetRow.orientation = .horizontal
        presetRow.alignment = .centerY
        presetRow.spacing = 10

        includeAudioCheckbox.state = .on
        includeAudioCheckbox.target = self
        includeAudioCheckbox.action = #selector(includeAudioToggled)

        toggleShareButton.target = self
        toggleShareButton.action = #selector(toggleSharing)
        toggleShareButton.bezelStyle = .rounded
        toggleShareButton.controlSize = .large
        toggleShareButton.widthAnchor.constraint(equalToConstant: 220).isActive = true

        statsLabel.font = .monospacedDigitSystemFont(ofSize: 12.5, weight: .regular)
        statsLabel.textColor = NSColor(white: 0.75, alpha: 1)

        let automationSeparator = NSBox()
        automationSeparator.boxType = .separator

        loginAutoStartCheckbox.target = self
        loginAutoStartCheckbox.action = #selector(loginAutoStartToggled)
        loginAutoStartCheckbox.font = .systemFont(ofSize: 12.5)

        autoSenderModeCheckbox.target = self
        autoSenderModeCheckbox.action = #selector(autoSenderModeToggled)
        autoSenderModeCheckbox.font = .systemFont(ofSize: 12.5)

        autoDelayPopup.addItems(withTitles: AutoStartSettings.delayOptions.map(\.title))
        autoDelayPopup.target = self
        autoDelayPopup.action = #selector(autoDelayChanged)
        autoDelayPopup.controlSize = .small
        autoDelayPopup.widthAnchor.constraint(equalToConstant: 88).isActive = true

        let automationRow = NSStackView(views: [loginAutoStartCheckbox, autoSenderModeCheckbox, autoDelayPopup])
        automationRow.orientation = .horizontal
        automationRow.alignment = .centerY
        automationRow.spacing = 12

        permissionHintLabel.font = .systemFont(ofSize: 11.5)
        permissionHintLabel.textColor = NSColor(white: 0.55, alpha: 1)

        openSettingsButton.target = self
        openSettingsButton.action = #selector(openScreenRecordingSettings)
        openSettingsButton.bezelStyle = .rounded
        openSettingsButton.controlSize = .small

        let settingsRow = NSStackView(views: [permissionHintLabel, openSettingsButton])
        settingsRow.orientation = .horizontal
        settingsRow.alignment = .centerY
        settingsRow.spacing = 10

        switchToReceiverButton.target = self
        switchToReceiverButton.action = #selector(switchToReceiverClicked)
        switchToReceiverButton.bezelStyle = .rounded

        backToModeButton.target = self
        backToModeButton.action = #selector(backToModeClicked)
        backToModeButton.bezelStyle = .rounded

        let footerRow = NSStackView(views: [switchToReceiverButton, backToModeButton])
        footerRow.orientation = .horizontal
        footerRow.alignment = .centerY
        footerRow.spacing = 12

        let separator = NSBox()
        separator.boxType = .separator

        let stack = NSStackView(views: [
            headerTitle,
            hostLabel,
            statusRow,
            displayRow,
            presetRow,
            includeAudioCheckbox,
            toggleShareButton,
            statsLabel,
            automationSeparator,
            automationRow,
            separator,
            settingsRow,
            footerRow
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 13
        stack.setCustomSpacing(4, after: headerTitle)
        stack.setCustomSpacing(16, after: hostLabel)
        stack.setCustomSpacing(16, after: includeAudioCheckbox)
        stack.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(stack)
        addSubview(card)

        NSLayoutConstraint.activate([
            card.centerXAnchor.constraint(equalTo: centerXAnchor),
            card.centerYAnchor.constraint(equalTo: centerYAnchor),
            card.widthAnchor.constraint(equalToConstant: 580),

            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: 26),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -26),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 32),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -32),
            automationSeparator.widthAnchor.constraint(equalTo: stack.widthAnchor),
            separator.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
    }

    private func updateSharingUI(active: Bool, message: String) {
        isSharing = active
        statusDot.layer?.backgroundColor = active ? NSColor.systemGreen.cgColor : NSColor.systemGray.cgColor
        statusTextLabel.stringValue = message
        toggleShareButton.title = active ? "화면 공유 중지" : "화면 공유 시작"
        displayPopup.isEnabled = !active && !displays.isEmpty
        presetPopup.isEnabled = !active
        includeAudioCheckbox.isEnabled = !active
        refreshButton.isEnabled = !active
        if !active {
            statsLabel.stringValue = "연결된 수신 Mac: 0대"
        }
    }

    private func startSharing() {
        let displayIdx = displayPopup.indexOfSelectedItem
        guard displays.indices.contains(displayIdx) else { return }

        let presetIdx = presetPopup.indexOfSelectedItem
        let preset = WiFiCastQualityPreset.all.indices.contains(presetIdx)
            ? WiFiCastQualityPreset.all[presetIdx]
            : WiFiCastQualityPreset.all[0]

        let includeAudio = includeAudioCheckbox.state == .on
        AutoStartSettings.shared.lastSenderDisplayID = displays[displayIdx].displayID
        AutoStartSettings.shared.lastSenderPresetID = preset.id
        AutoStartSettings.shared.lastSenderIncludeAudio = includeAudio

        updateSharingUI(active: true, message: "공유 시작 중...")
        sender.start(display: displays[displayIdx].scDisplay, preset: preset, includeAudio: includeAudio)
    }

    @objc private func refreshClicked() {
        refreshDisplays()
    }

    @objc private func displayChanged() {
        let idx = displayPopup.indexOfSelectedItem
        if displays.indices.contains(idx) {
            AutoStartSettings.shared.lastSenderDisplayID = displays[idx].displayID
        }
    }

    @objc private func presetChanged() {
        let idx = presetPopup.indexOfSelectedItem
        if WiFiCastQualityPreset.all.indices.contains(idx) {
            AutoStartSettings.shared.lastSenderPresetID = WiFiCastQualityPreset.all[idx].id
        }
    }

    @objc private func includeAudioToggled() {
        AutoStartSettings.shared.lastSenderIncludeAudio = (includeAudioCheckbox.state == .on)
    }

    @objc private func loginAutoStartToggled() {
        let shouldEnable = (loginAutoStartCheckbox.state == .on)
        switch LoginItemManager.setEnabled(shouldEnable) {
        case .success(let message):
            permissionHintLabel.stringValue = message
        case .failure(let error):
            permissionHintLabel.stringValue = "자동 실행 설정 실패: \(error.localizedDescription)"
            loginAutoStartCheckbox.state = LoginItemManager.isEnabled ? .on : .off
        }
        onAutomationSettingsChanged?()
    }

    @objc private func autoSenderModeToggled() {
        let enabled = (autoSenderModeCheckbox.state == .on)
        AutoStartSettings.shared.autoStartMode = enabled ? .sender : .none
        autoDelayPopup.isEnabled = enabled
        onAutomationSettingsChanged?()
    }

    @objc private func autoDelayChanged() {
        let idx = autoDelayPopup.indexOfSelectedItem
        if AutoStartSettings.delayOptions.indices.contains(idx) {
            AutoStartSettings.shared.autoStartDelaySeconds = AutoStartSettings.delayOptions[idx].seconds
        }
        onAutomationSettingsChanged?()
    }

    @objc private func toggleSharing() {
        if isSharing {
            sender.stop()
            return
        }
        startSharing()
    }

    @objc private func openScreenRecordingSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func switchToReceiverClicked() {
        stopSharingIfNeeded()
        onSwitchToReceiver?()
    }

    @objc private func backToModeClicked() {
        stopSharingIfNeeded()
        onShowModeSelection?()
    }
}
