import AppKit

final class ModeSelectionView: NSView {
    var onSelectReceiver: (() -> Void)?
    var onSelectSender: (() -> Void)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.06, alpha: 1).cgColor

        let iconView = NSImageView(image: NSImage.appIcon())
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 56).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 56).isActive = true

        let titleLabel = NSTextField(labelWithString: "이음(ieum)")
        titleLabel.font = .systemFont(ofSize: 26, weight: .bold)
        titleLabel.textColor = .white
        titleLabel.alignment = .center

        let subtitleLabel = NSTextField(labelWithString: "사용할 모드를 선택하세요. 상단 버튼이나 Cmd+Shift+M으로 언제든 전환할 수 있습니다.")
        subtitleLabel.font = .systemFont(ofSize: 13)
        subtitleLabel.textColor = NSColor(white: 0.68, alpha: 1)
        subtitleLabel.alignment = .center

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

        let rootStack = NSStackView(views: [iconView, titleLabel, subtitleLabel, cardsStack])
        rootStack.orientation = .vertical
        rootStack.alignment = .centerX
        rootStack.spacing = 14
        rootStack.setCustomSpacing(6, after: iconView)
        rootStack.setCustomSpacing(28, after: subtitleLabel)
        rootStack.translatesAutoresizingMaskIntoConstraints = false

        addSubview(rootStack)
        NSLayoutConstraint.activate([
            rootStack.centerXAnchor.constraint(equalTo: centerXAnchor),
            rootStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            cardsStack.widthAnchor.constraint(equalToConstant: 660)
        ])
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
        card.heightAnchor.constraint(equalToConstant: 270).isActive = true

        let symbolConfig = NSImage.SymbolConfiguration(pointSize: 30, weight: .medium)
        let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: title)?
            .withSymbolConfiguration(symbolConfig) ?? NSImage()
        let symbolView = NSImageView(image: image)
        symbolView.contentTintColor = accentColor
        symbolView.translatesAutoresizingMaskIntoConstraints = false
        symbolView.widthAnchor.constraint(equalToConstant: 40).isActive = true
        symbolView.heightAnchor.constraint(equalToConstant: 40).isActive = true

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
        stack.setCustomSpacing(14, after: subtitleLabel)
        stack.setCustomSpacing(20, after: descLabel)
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
}
