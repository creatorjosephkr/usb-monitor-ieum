import AppKit

final class ModeSelectionView: NSView {
    var onSelectReceiver: (() -> Void)?
    var onSelectSender: (() -> Void)?
    var onCancelAutoStart: (() -> Void)?
    var onStartAutoStartNow: (() -> Void)?
    var onSettingsChanged: (() -> Void)?

    private let countdownContainer = NSView()
    private let countdownLabel = NSTextField(labelWithString: "")
    private let startNowButton = NSButton(title: "지금 시작", target: nil, action: nil)
    private let cancelAutoStartButton = NSButton(title: "취소", target: nil, action: nil)

    private let loginAutoStartCheckbox = NSButton(checkboxWithTitle: "로그인 시 앱 자동 실행", target: nil, action: nil)
    private let autoModePopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let delayPopup = NSPopUpButton(frame: .zero, pullsDown: false)
    private let autoConnectWiFiCheckbox = NSButton(checkboxWithTitle: "수신 모드에서 주변 Wi-Fi 송신 Mac 자동 연결", target: nil, action: nil)
    private let settingsStatusLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupUI()
        reloadSettingsUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func reloadSettingsUI() {
        let settings = AutoStartSettings.shared
        loginAutoStartCheckbox.state = LoginItemManager.isEnabled ? .on : .off

        if let modeIndex = AutoStartMode.allCases.firstIndex(of: settings.autoStartMode) {
            autoModePopup.selectItem(at: modeIndex)
        }

        if let delayIndex = AutoStartSettings.delayOptions.firstIndex(where: { $0.seconds == settings.autoStartDelaySeconds }) {
            delayPopup.selectItem(at: delayIndex)
        }

        delayPopup.isEnabled = (settings.autoStartMode != .none)
        autoConnectWiFiCheckbox.state = settings.autoConnectWiFiReceiver ? .on : .off
    }

    func showCountdown(mode: AutoStartMode, remainingSeconds: Int) {
        let modeText = mode == .sender ? "송신 모드로 전환하고 화면 공유를 시작합니다." : "수신 모드로 전환합니다."
        countdownLabel.stringValue = "\(remainingSeconds)초 후 자동으로 \(modeText)"
        countdownContainer.isHidden = false
    }

    func hideCountdown() {
        countdownContainer.isHidden = true
    }

    private func setupUI() {
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.06, alpha: 1).cgColor

        let iconView = NSImageView(image: NSImage.appIcon())
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 52).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 52).isActive = true

        let titleLabel = NSTextField(labelWithString: "이음(ieum)")
        titleLabel.font = .systemFont(ofSize: 24, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.alignment = .center

        let subtitleLabel = NSTextField(labelWithString: "사용할 모드를 선택하세요. 상단 버튼이나 Cmd+Shift+M으로 언제든 전환할 수 있습니다.")
        subtitleLabel.font = .systemFont(ofSize: 13)
        subtitleLabel.textColor = NSColor(white: 0.68, alpha: 1)
        subtitleLabel.alignment = .center

        configureCountdownBanner()

        let receiverCard = makeModeCard(
            symbolName: "tv",
            title: "수신 모드",
            subtitle: "모니터로 보기",
            description: "USB HDMI 캡처보드 또는\n같은 Wi-Fi의 다른 Mac 화면과 소리를\n이 Mac에서 실시간으로 봅니다.",
            buttonTitle: "수신 모드 시작",
            accentColor: NSColor.systemBlue,
            action: #selector(selectReceiver)
        )

        let senderCard = makeModeCard(
            symbolName: "dot.radiowaves.left.and.right",
            title: "송신 모드",
            subtitle: "내 화면 공유하기",
            description: "이 Mac의 화면과 시스템 소리를\n같은 Wi-Fi의 다른 Mac(이음)으로\n저지연 실시간 전송합니다.",
            buttonTitle: "송신 모드 시작",
            accentColor: NSColor.systemTeal,
            action: #selector(selectSender)
        )

        let cardsStack = NSStackView(views: [receiverCard, senderCard])
        cardsStack.orientation = .horizontal
        cardsStack.alignment = .centerY
        cardsStack.distribution = .fillEqually
        cardsStack.spacing = 24

        let settingsPanel = makeSettingsPanel()

        let rootStack = NSStackView(views: [iconView, titleLabel, subtitleLabel, countdownContainer, cardsStack, settingsPanel])
        rootStack.orientation = .vertical
        rootStack.alignment = .centerX
        rootStack.spacing = 12
        rootStack.setCustomSpacing(4, after: iconView)
        rootStack.setCustomSpacing(18, after: subtitleLabel)
        rootStack.setCustomSpacing(18, after: cardsStack)
        rootStack.translatesAutoresizingMaskIntoConstraints = false

        addSubview(rootStack)
        NSLayoutConstraint.activate([
            rootStack.centerXAnchor.constraint(equalTo: centerXAnchor),
            rootStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            countdownContainer.widthAnchor.constraint(equalToConstant: 660),
            cardsStack.widthAnchor.constraint(equalToConstant: 660),
            settingsPanel.widthAnchor.constraint(equalToConstant: 660)
        ])
    }

    private func configureCountdownBanner() {
        countdownContainer.wantsLayer = true
        countdownContainer.layer?.backgroundColor = NSColor(calibratedRed: 0.08, green: 0.24, blue: 0.30, alpha: 1).cgColor
        countdownContainer.layer?.cornerRadius = 10
        countdownContainer.layer?.borderWidth = 1
        countdownContainer.layer?.borderColor = NSColor.systemTeal.withAlphaComponent(0.55).cgColor
        countdownContainer.translatesAutoresizingMaskIntoConstraints = false
        countdownContainer.isHidden = true

        countdownLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        countdownLabel.textColor = .white

        startNowButton.target = self
        startNowButton.action = #selector(startAutoStartNowClicked)
        startNowButton.bezelStyle = .rounded
        startNowButton.controlSize = .small

        cancelAutoStartButton.target = self
        cancelAutoStartButton.action = #selector(cancelAutoStartClicked)
        cancelAutoStartButton.bezelStyle = .rounded
        cancelAutoStartButton.controlSize = .small

        let row = NSStackView(views: [countdownLabel, startNowButton, cancelAutoStartButton])
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 8
        row.translatesAutoresizingMaskIntoConstraints = false

        countdownContainer.addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: countdownContainer.topAnchor, constant: 10),
            row.bottomAnchor.constraint(equalTo: countdownContainer.bottomAnchor, constant: -10),
            row.leadingAnchor.constraint(equalTo: countdownContainer.leadingAnchor, constant: 16),
            row.trailingAnchor.constraint(equalTo: countdownContainer.trailingAnchor, constant: -16)
        ])
    }

    private func makeSettingsPanel() -> NSView {
        let panel = NSView()
        panel.wantsLayer = true
        panel.layer?.backgroundColor = NSColor(white: 0.10, alpha: 1).cgColor
        panel.layer?.cornerRadius = 12
        panel.layer?.borderWidth = 1
        panel.layer?.borderColor = NSColor(white: 0.20, alpha: 1).cgColor
        panel.translatesAutoresizingMaskIntoConstraints = false

        loginAutoStartCheckbox.target = self
        loginAutoStartCheckbox.action = #selector(loginAutoStartToggled)
        loginAutoStartCheckbox.font = .systemFont(ofSize: 12.5)

        let autoModeLabel = NSTextField(labelWithString: "자동 시작:")
        autoModeLabel.font = .systemFont(ofSize: 12.5)
        autoModeLabel.textColor = NSColor(white: 0.78, alpha: 1)

        autoModePopup.addItems(withTitles: AutoStartMode.allCases.map(\.title))
        autoModePopup.target = self
        autoModePopup.action = #selector(autoModeChanged)
        autoModePopup.controlSize = .small
        autoModePopup.widthAnchor.constraint(equalToConstant: 190).isActive = true

        let delayLabel = NSTextField(labelWithString: "대기 시간:")
        delayLabel.font = .systemFont(ofSize: 12.5)
        delayLabel.textColor = NSColor(white: 0.78, alpha: 1)

        delayPopup.addItems(withTitles: AutoStartSettings.delayOptions.map(\.title))
        delayPopup.target = self
        delayPopup.action = #selector(delayChanged)
        delayPopup.controlSize = .small
        delayPopup.widthAnchor.constraint(equalToConstant: 90).isActive = true

        let topRow = NSStackView(views: [loginAutoStartCheckbox, autoModeLabel, autoModePopup, delayLabel, delayPopup])
        topRow.orientation = .horizontal
        topRow.alignment = .centerY
        topRow.spacing = 10

        autoConnectWiFiCheckbox.target = self
        autoConnectWiFiCheckbox.action = #selector(autoConnectWiFiToggled)
        autoConnectWiFiCheckbox.font = .systemFont(ofSize: 12.5)

        settingsStatusLabel.font = .systemFont(ofSize: 11.5)
        settingsStatusLabel.textColor = NSColor(white: 0.62, alpha: 1)

        let bottomRow = NSStackView(views: [autoConnectWiFiCheckbox, settingsStatusLabel])
        bottomRow.orientation = .horizontal
        bottomRow.alignment = .centerY
        bottomRow.spacing = 12

        let stack = NSStackView(views: [topRow, bottomRow])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false

        panel.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: panel.topAnchor, constant: 14),
            stack.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -14),
            stack.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 18),
            stack.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -18)
        ])

        return panel
    }

    private func makeModeCard(
        symbolName: String,
        title: String,
        subtitle: String,
        description: String,
        buttonTitle: String,
        accentColor: NSColor,
        action: Selector
    ) -> NSView {
        let card = NSView()
        card.wantsLayer = true
        card.layer?.backgroundColor = NSColor(white: 0.11, alpha: 1).cgColor
        card.layer?.cornerRadius = 14
        card.layer?.borderWidth = 1
        card.layer?.borderColor = NSColor(white: 0.22, alpha: 1).cgColor
        card.translatesAutoresizingMaskIntoConstraints = false
        card.heightAnchor.constraint(equalToConstant: 248).isActive = true

        let symbolConfig = NSImage.SymbolConfiguration(pointSize: 30, weight: .medium)
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: title)?
            .withSymbolConfiguration(symbolConfig) ?? NSImage()
        let symbolView = NSImageView(image: image)
        symbolView.contentTintColor = accentColor
        symbolView.translatesAutoresizingMaskIntoConstraints = false
        symbolView.widthAnchor.constraint(equalToConstant: 38).isActive = true
        symbolView.heightAnchor.constraint(equalToConstant: 38).isActive = true

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 18, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.alignment = .center

        let subtitleLabel = NSTextField(labelWithString: subtitle)
        subtitleLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        subtitleLabel.textColor = accentColor
        subtitleLabel.alignment = .center

        let descLabel = NSTextField(wrappingLabelWithString: description)
        descLabel.font = .systemFont(ofSize: 12.5)
        descLabel.textColor = NSColor(white: 0.72, alpha: 1)
        descLabel.alignment = .center
        descLabel.maximumNumberOfLines = 4

        let actionButton = NSButton(title: buttonTitle, target: self, action: action)
        actionButton.bezelStyle = .rounded
        actionButton.controlSize = .large
        actionButton.contentTintColor = .white

        let stack = NSStackView(views: [symbolView, titleLabel, subtitleLabel, descLabel, actionButton])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 8
        stack.setCustomSpacing(2, after: titleLabel)
        stack.setCustomSpacing(12, after: subtitleLabel)
        stack.setCustomSpacing(18, after: descLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false

        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerYAnchor.constraint(equalTo: card.centerYAnchor),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -22)
        ])

        return card
    }

    @objc private func selectReceiver() {
        onSelectReceiver?()
    }

    @objc private func selectSender() {
        onSelectSender?()
    }

    @objc private func cancelAutoStartClicked() {
        onCancelAutoStart?()
    }

    @objc private func startAutoStartNowClicked() {
        onStartAutoStartNow?()
    }

    @objc private func loginAutoStartToggled() {
        let shouldEnable = (loginAutoStartCheckbox.state == .on)
        switch LoginItemManager.setEnabled(shouldEnable) {
        case .success(let message):
            settingsStatusLabel.stringValue = message
        case .failure(let error):
            settingsStatusLabel.stringValue = "자동 실행 설정 실패: \(error.localizedDescription)"
            loginAutoStartCheckbox.state = LoginItemManager.isEnabled ? .on : .off
        }
        onSettingsChanged?()
    }

    @objc private func autoModeChanged() {
        let index = autoModePopup.indexOfSelectedItem
        guard AutoStartMode.allCases.indices.contains(index) else { return }
        let selectedMode = AutoStartMode.allCases[index]
        AutoStartSettings.shared.autoStartMode = selectedMode
        delayPopup.isEnabled = (selectedMode != .none)
        settingsStatusLabel.stringValue = selectedMode == .none
            ? "실행 시 모드 선택 화면 유지"
            : "\(selectedMode.title)로 자동 전환 예약됨"
        onCancelAutoStart?()
        onSettingsChanged?()
    }

    @objc private func delayChanged() {
        let index = delayPopup.indexOfSelectedItem
        guard AutoStartSettings.delayOptions.indices.contains(index) else { return }
        AutoStartSettings.shared.autoStartDelaySeconds = AutoStartSettings.delayOptions[index].seconds
        onCancelAutoStart?()
        onSettingsChanged?()
    }

    @objc private func autoConnectWiFiToggled() {
        AutoStartSettings.shared.autoConnectWiFiReceiver = (autoConnectWiFiCheckbox.state == .on)
        onSettingsChanged?()
    }
}
