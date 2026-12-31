import AppKit

final class WiFiPeerSearchWindowController: NSWindowController {
    var onStartSearch: (() -> Void)?
    var onSelectPeer: ((WiFiCastPeer) -> Void)?
    var onClose: (() -> Void)?

    private let statusLabel = NSTextField(labelWithString: "")
    private let spinner = NSProgressIndicator()
    private let searchButton = NSButton(title: "검색 시작", target: nil, action: nil)
    private let closeButton = NSButton(title: "닫기", target: nil, action: nil)
    private let scrollView = NSScrollView()
    private let listStack = NSStackView()
    private let emptyLabel = NSTextField(labelWithString: "아직 검색하지 않았습니다.")

    private var peers: [WiFiCastPeer] = []
    private var isSearching = false
    private var hasSearched = false
    private var searchFinishTimer: Timer?

    convenience init() {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 340),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        panel.title = "Wi-Fi 송신 기기 검색"
        panel.appearance = NSAppearance(named: .darkAqua)
        panel.isFloatingPanel = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.level = .modalPanel
        self.init(window: panel)
        setupUI()
    }

    deinit {
        searchFinishTimer?.invalidate()
    }

    func updatePeers(_ newPeers: [WiFiCastPeer]) {
        peers = newPeers
        guard hasSearched else { return }
        rebuildList()
        updateStatusText()
    }

    private func setupUI() {
        guard let contentView = window?.contentView else { return }
        contentView.wantsLayer = true
        contentView.layer?.backgroundColor = NSColor(white: 0.08, alpha: 1).cgColor

        let iconView = NSImageView()
        if let symbol = NSImage(systemSymbolName: "dot.radiowaves.left.and.right", accessibilityDescription: "Wi-Fi 검색") {
            let config = NSImage.SymbolConfiguration(pointSize: 22, weight: .medium)
            iconView.image = symbol.withSymbolConfiguration(config)
            iconView.contentTintColor = .systemTeal
        }
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.widthAnchor.constraint(equalToConstant: 28).isActive = true
        iconView.heightAnchor.constraint(equalToConstant: 28).isActive = true

        let titleLabel = NSTextField(labelWithString: "주변 Wi-Fi 송신 기기 검색")
        titleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        titleLabel.textColor = .white

        let headerStack = NSStackView(views: [iconView, titleLabel])
        headerStack.orientation = .horizontal
        headerStack.alignment = .centerY
        headerStack.spacing = 10

        statusLabel.font = .systemFont(ofSize: 12)
        statusLabel.textColor = NSColor(white: 0.72, alpha: 1)
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.maximumNumberOfLines = 2
        statusLabel.stringValue = "'검색 시작' 버튼을 눌러 주변 송신 기기를 검색하세요."

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.widthAnchor.constraint(equalToConstant: 16).isActive = true
        spinner.heightAnchor.constraint(equalToConstant: 16).isActive = true

        let statusRow = NSStackView(views: [spinner, statusLabel])
        statusRow.orientation = .horizontal
        statusRow.alignment = .centerY
        statusRow.spacing = 8

        let listContainer = NSView()
        listContainer.wantsLayer = true
        listContainer.layer?.backgroundColor = NSColor(white: 0.12, alpha: 1).cgColor
        listContainer.layer?.cornerRadius = 10
        listContainer.layer?.borderWidth = 1
        listContainer.layer?.borderColor = NSColor(white: 0.22, alpha: 1).cgColor
        listContainer.translatesAutoresizingMaskIntoConstraints = false

        let docView = FlippedStackContainerView()
        docView.translatesAutoresizingMaskIntoConstraints = false

        listStack.orientation = .vertical
        listStack.alignment = .leading
        listStack.spacing = 8
        listStack.edgeInsets = NSEdgeInsets(top: 10, left: 10, bottom: 10, right: 10)
        listStack.translatesAutoresizingMaskIntoConstraints = false
        docView.addSubview(listStack)

        scrollView.documentView = docView
        scrollView.hasVerticalScroller = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        emptyLabel.font = .systemFont(ofSize: 12)
        emptyLabel.textColor = NSColor(white: 0.55, alpha: 1)
        emptyLabel.alignment = .center
        emptyLabel.translatesAutoresizingMaskIntoConstraints = false

        listContainer.addSubview(scrollView)
        listContainer.addSubview(emptyLabel)

        searchButton.target = self
        searchButton.action = #selector(startSearchClicked)
        searchButton.bezelStyle = .rounded
        searchButton.keyEquivalent = "\r"
        searchButton.contentTintColor = .white

        closeButton.target = self
        closeButton.action = #selector(closeClicked)
        closeButton.bezelStyle = .rounded
        closeButton.keyEquivalent = "\u{1b}"

        let buttonRow = NSStackView(views: [NSView(), closeButton, searchButton])
        buttonRow.orientation = .horizontal
        buttonRow.alignment = .centerY
        buttonRow.spacing = 10

        let rootStack = NSStackView(views: [headerStack, statusRow, listContainer, buttonRow])
        rootStack.orientation = .vertical
        rootStack.alignment = .leading
        rootStack.spacing = 12
        rootStack.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(rootStack)

        NSLayoutConstraint.activate([
            rootStack.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
            rootStack.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 20),
            rootStack.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -20),
            rootStack.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -18),

            headerStack.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            statusRow.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            listContainer.widthAnchor.constraint(equalTo: rootStack.widthAnchor),
            listContainer.heightAnchor.constraint(greaterThanOrEqualToConstant: 180),
            buttonRow.widthAnchor.constraint(equalTo: rootStack.widthAnchor),

            scrollView.topAnchor.constraint(equalTo: listContainer.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: listContainer.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: listContainer.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: listContainer.bottomAnchor),

            docView.widthAnchor.constraint(equalTo: scrollView.contentView.widthAnchor),
            listStack.topAnchor.constraint(equalTo: docView.topAnchor),
            listStack.leadingAnchor.constraint(equalTo: docView.leadingAnchor),
            listStack.trailingAnchor.constraint(equalTo: docView.trailingAnchor),
            listStack.bottomAnchor.constraint(equalTo: docView.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: listContainer.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: listContainer.centerYAnchor)
        ])
    }

    @objc private func startSearchClicked() {
        searchFinishTimer?.invalidate()
        hasSearched = true
        isSearching = true
        searchButton.isEnabled = false
        searchButton.title = "검색 중..."
        spinner.startAnimation(nil)
        statusLabel.stringValue = "주변 송신 기기 검색 중..."
        rebuildList()

        onStartSearch?()

        searchFinishTimer = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.isSearching = false
            self.spinner.stopAnimation(nil)
            self.searchButton.isEnabled = true
            self.searchButton.title = "다시 검색"
            self.rebuildList()
            self.updateStatusText()
        }
    }

    @objc private func closeClicked() {
        searchFinishTimer?.invalidate()
        searchFinishTimer = nil
        onClose?()
    }

    @objc private func connectRowClicked(_ sender: NSButton) {
        let index = sender.tag
        guard peers.indices.contains(index) else { return }
        searchFinishTimer?.invalidate()
        searchFinishTimer = nil
        onSelectPeer?(peers[index])
    }

    private func updateStatusText() {
        if !peers.isEmpty {
            statusLabel.stringValue = "주변 송신 기기 \(peers.count)대를 찾았습니다. 연결할 기기를 선택하세요."
        } else if isSearching {
            statusLabel.stringValue = "주변 송신 기기 검색 중..."
        } else {
            statusLabel.stringValue = "발견된 송신 기기가 없습니다. 송신 Mac에서 공유 상태를 확인한 뒤 다시 검색하세요."
        }
    }

    private func rebuildList() {
        for view in listStack.arrangedSubviews {
            listStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }

        if peers.isEmpty {
            emptyLabel.isHidden = false
            if isSearching {
                emptyLabel.stringValue = "검색 중입니다..."
            } else if hasSearched {
                emptyLabel.stringValue = "발견된 송신 기기가 없습니다."
            } else {
                emptyLabel.stringValue = "아직 검색하지 않았습니다."
            }
            return
        }

        emptyLabel.isHidden = true
        for (index, peer) in peers.enumerated() {
            let row = makePeerRow(peer: peer, index: index)
            listStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: listStack.widthAnchor, constant: -20).isActive = true
        }
    }

    private func makePeerRow(peer: WiFiCastPeer, index: Int) -> NSView {
        let row = NSView()
        row.wantsLayer = true
        row.layer?.backgroundColor = NSColor(white: 0.17, alpha: 1).cgColor
        row.layer?.cornerRadius = 8
        row.translatesAutoresizingMaskIntoConstraints = false

        let nameLabel = NSTextField(labelWithString: peer.name)
        nameLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        nameLabel.textColor = .white
        nameLabel.lineBreakMode = .byTruncatingTail

        var details: [String] = []
        if let res = peer.resolutionText, !res.isEmpty {
            details.append(res)
        }
        if let fps = peer.fpsText, !fps.isEmpty {
            details.append("\(fps)fps")
        }
        if let ip = peer.ipAddress, !ip.isEmpty {
            details.append(ip)
        }
        let detailLabel = NSTextField(labelWithString: details.isEmpty ? "Wi-Fi 송신 기기" : details.joined(separator: " · "))
        detailLabel.font = .systemFont(ofSize: 11)
        detailLabel.textColor = NSColor(white: 0.65, alpha: 1)

        let textStack = NSStackView(views: [nameLabel, detailLabel])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 2
        textStack.translatesAutoresizingMaskIntoConstraints = false

        let connectButton = NSButton(title: "연결", target: self, action: #selector(connectRowClicked(_:)))
        connectButton.tag = index
        connectButton.bezelStyle = .rounded
        connectButton.translatesAutoresizingMaskIntoConstraints = false

        row.addSubview(textStack)
        row.addSubview(connectButton)

        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 48),

            textStack.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 12),
            textStack.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            textStack.trailingAnchor.constraint(lessThanOrEqualTo: connectButton.leadingAnchor, constant: -10),

            connectButton.trailingAnchor.constraint(equalTo: row.trailingAnchor, constant: -12),
            connectButton.centerYAnchor.constraint(equalTo: row.centerYAnchor)
        ])

        return row
    }
}

private final class FlippedStackContainerView: NSView {
    override var isFlipped: Bool { true }
}
