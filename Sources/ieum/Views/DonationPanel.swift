import AppKit

final class DonationPanel: NSView {

    private var dragStart: NSPoint = .zero

    override init(frame: NSRect) {
        super.init(frame: NSRect(x: 0, y: 0, width: 420, height: 320))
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
        closeBtn.imageScaling    = .scaleProportionallyDown
        closeBtn.contentTintColor = NSColor(white: 0, alpha: 0.3)
        closeBtn.frame            = NSRect(x: bounds.width - 36, y: bounds.height - 36, width: 24, height: 24)
        closeBtn.autoresizingMask = [.minXMargin, .minYMargin]
        addSubview(closeBtn)

        // message (한/영)
        let msg = NSTextField(labelWithString:
            "커피 한 잔 값으로 개발자를 응원해 주세요.\nBuy the developer a coffee to support ongoing development.")
        msg.font              = .systemFont(ofSize: 12.5, weight: .regular)
        msg.textColor         = NSColor(white: 0, alpha: 0.6)
        msg.alignment         = .center
        msg.maximumNumberOfLines = 2
        msg.lineBreakMode     = .byWordWrapping
        msg.frame             = NSRect(x: 20, y: 238, width: 380, height: 48)
        addSubview(msg)

        // divider (vertical)
        let divider = NSBox()
        divider.boxType = .separator
        divider.frame   = NSRect(x: 207, y: 52, width: 1, height: 156)
        addSubview(divider)

        // kakaobank section
        addSubview(makeLabel("카카오뱅크 입금", frame: NSRect(x: 20, y: 192, width: 180, height: 18)))
        let kakaoIV = makeImageView(resource: "kakaobank", ext: "png",
                                     frame: NSRect(x: 28, y: 58, width: 160, height: 126))
        addSubview(kakaoIV)

        // paypal section
        addSubview(makeLabel("페이팔 후원 / PayPal", frame: NSRect(x: 214, y: 192, width: 186, height: 18)))

        // 페이팔 아이콘 — 클릭하면 브라우저 오픈
        let paypalImgBtn = PointerCursorButton(frame: NSRect(x: 244, y: 110, width: 130, height: 72))
        if let url = Bundle.module.url(forResource: "paypal", withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            paypalImgBtn.image = img
        }
        paypalImgBtn.isBordered    = false
        paypalImgBtn.bezelStyle    = .shadowlessSquare
        paypalImgBtn.imageScaling  = .scaleProportionallyUpOrDown
        paypalImgBtn.imagePosition = .imageOnly
        paypalImgBtn.wantsLayer    = true
        paypalImgBtn.layer?.cornerRadius  = 8
        paypalImgBtn.layer?.masksToBounds = true
        paypalImgBtn.toolTip       = "페이팔로 후원하기"
        paypalImgBtn.target        = self
        paypalImgBtn.action        = #selector(openPaypal)
        addSubview(paypalImgBtn)

        let paypalBtn = NSButton(title: "PayPal로 후원하기", target: self, action: #selector(openPaypal))
        paypalBtn.bezelStyle = .rounded
        paypalBtn.font       = .systemFont(ofSize: 12, weight: .medium)
        paypalBtn.frame      = NSRect(x: 234, y: 63, width: 152, height: 30)
        addSubview(paypalBtn)

        // footer
        let footer = NSTextField(labelWithString: "ieum · 개발자 후원")
        footer.font       = .systemFont(ofSize: 10)
        footer.textColor  = NSColor(white: 0, alpha: 0.3)
        footer.alignment  = .center
        footer.frame      = NSRect(x: 0, y: 18, width: 420, height: 14)
        addSubview(footer)
    }

    private func makeLabel(_ text: String, frame: NSRect) -> NSTextField {
        let lbl = NSTextField(labelWithString: text)
        lbl.font      = .systemFont(ofSize: 11.5, weight: .semibold)
        lbl.textColor = NSColor(white: 0, alpha: 0.45)
        lbl.alignment = .center
        lbl.frame     = frame
        return lbl
    }

    private func makeImageView(resource: String, ext: String, frame: NSRect) -> NSImageView {
        let iv = NSImageView(frame: frame)
        if let url = Bundle.module.url(forResource: resource, withExtension: ext),
           let img = NSImage(contentsOf: url) {
            iv.image = img
        }
        iv.imageScaling      = .scaleProportionallyUpOrDown
        iv.wantsLayer        = true
        iv.layer?.cornerRadius   = 8
        iv.layer?.masksToBounds  = true
        return iv
    }

    @objc private func closeSelf() { removeFromSuperview() }

    @objc private func openPaypal() {
        NSWorkspace.shared.open(
            URL(string: "https://www.paypal.com/paypalme/tech1010?locale.x=ko_KR&country.x=KR")!
        )
    }
}
