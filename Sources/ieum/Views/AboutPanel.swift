import AppKit

final class AboutPanel: NSView {

    private var dragStart: NSPoint = .zero

    override init(frame: NSRect) {
        super.init(frame: NSRect(x: 0, y: 0, width: 380, height: 300))
        setup()
    }

    required init?(coder: NSCoder) { fatalError() }

    func center(in window: NSWindow) {
        guard let contentView = window.contentView else { return }
        let cx = (contentView.bounds.width  - bounds.width)  / 2
        let cy = (contentView.bounds.height - bounds.height) / 2
        setFrameOrigin(NSPoint(x: cx, y: cy))
    }

    // MARK: drag to move
    override func mouseDown(with event: NSEvent) { dragStart = event.locationInWindow }

    override func mouseDragged(with event: NSEvent) {
        let loc   = event.locationInWindow
        let dx    = loc.x - dragStart.x
        let dy    = loc.y - dragStart.y
        dragStart = loc
        setFrameOrigin(NSPoint(x: frame.origin.x + dx, y: frame.origin.y + dy))
    }

    // MARK: appearance
    override func draw(_ dirtyRect: NSRect) {
        NSColor.white.setFill()
        let path = NSBezierPath(roundedRect: bounds, xRadius: 14, yRadius: 14)
        path.fill()
        NSColor(white: 0, alpha: 0.10).setStroke()
        path.lineWidth = 1
        path.stroke()
    }

    // MARK: build UI
    private func setup() {
        wantsLayer = true
        shadow = {
            let s = NSShadow()
            s.shadowColor      = NSColor(white: 0, alpha: 0.55)
            s.shadowOffset     = NSSize(width: 0, height: -4)
            s.shadowBlurRadius = 24
            return s
        }()

        // close button
        let closeBtn = NSButton(title: "", target: self, action: #selector(closeSelf))
        closeBtn.isBordered = false
        closeBtn.image = NSImage(systemSymbolName: "xmark.circle.fill",
                                 accessibilityDescription: "닫기")
        closeBtn.imageScaling     = .scaleProportionallyDown
        closeBtn.contentTintColor = NSColor(white: 0, alpha: 0.3)
        closeBtn.frame            = NSRect(x: bounds.width - 36, y: bounds.height - 36, width: 24, height: 24)
        closeBtn.autoresizingMask = [.minXMargin, .minYMargin]
        addSubview(closeBtn)

        // app icon
        let iconView = NSImageView(frame: NSRect(x: (bounds.width - 80) / 2, y: 186, width: 80, height: 80))
        iconView.image = NSApp.applicationIconImage
            ?? Bundle.module.url(forResource: "title-icon", withExtension: "png").flatMap { NSImage(contentsOf: $0) }
        iconView.imageScaling = .scaleProportionallyUpOrDown
        addSubview(iconView)

        // app name
        let nameLabel = NSTextField(labelWithString: "이음 (ieum)")
        nameLabel.font      = .systemFont(ofSize: 20, weight: .bold)
        nameLabel.textColor = NSColor(white: 0.1, alpha: 1.0)
        nameLabel.alignment = .center
        nameLabel.frame     = NSRect(x: 24, y: 150, width: bounds.width - 48, height: 28)
        addSubview(nameLabel)

        // app version
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String
        let versionText = build.map { "버전 \(version) (\($0))" } ?? "버전 \(version)"
        let versionLabel = NSTextField(labelWithString: versionText)
        versionLabel.font      = .systemFont(ofSize: 12.5, weight: .medium)
        versionLabel.textColor = NSColor(white: 0.45, alpha: 1.0)
        versionLabel.alignment = .center
        versionLabel.frame     = NSRect(x: 24, y: 126, width: bounds.width - 48, height: 20)
        addSubview(versionLabel)

        // divider
        let divider = NSBox()
        divider.boxType = .separator
        divider.frame   = NSRect(x: 36, y: 112, width: bounds.width - 72, height: 1)
        addSubview(divider)

        // app description
        let descLabel = NSTextField(labelWithString:
            "macOS 전용으로 개발되었으며, USB HDMI 캡처보드와\nWi-Fi 실시간 화면·소리 공유를 지원합니다.\nWindows용 뷰어를 추가 제공하여 기본적인 송/수신이 가능합니다.")
        descLabel.font                 = .systemFont(ofSize: 12.0, weight: .regular)
        descLabel.textColor            = NSColor(white: 0.3, alpha: 1.0)
        descLabel.alignment            = .center
        descLabel.maximumNumberOfLines = 4
        descLabel.lineBreakMode        = .byWordWrapping
        descLabel.frame                = NSRect(x: 24, y: 38, width: bounds.width - 48, height: 62)
        addSubview(descLabel)

        // footer
        let footer = NSTextField(labelWithString: "© creatorjosephkr")
        footer.font      = .systemFont(ofSize: 11)
        footer.textColor = NSColor(white: 0.6, alpha: 1.0)
        footer.alignment = .center
        footer.frame     = NSRect(x: 24, y: 16, width: bounds.width - 48, height: 16)
        addSubview(footer)
    }

    @objc private func closeSelf() {
        removeFromSuperview()
    }
}
