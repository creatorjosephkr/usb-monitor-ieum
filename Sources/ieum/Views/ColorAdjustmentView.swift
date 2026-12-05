import AppKit

final class ColorAdjustmentViewController: NSViewController {
    var currentAdjustment: ColorAdjustment = .load() {
        didSet {
            updateUIFromValues()
        }
    }

    var onAdjustmentChanged: ((ColorAdjustment) -> Void)?

    private var saveTimer: Timer?

    private let blackLevelSlider = NSSlider(value: 0.0, minValue: -0.15, maxValue: 0.15, target: nil, action: nil)
    private let blackLevelValueLabel = NSTextField(labelWithString: "0%")

    private let contrastSlider = NSSlider(value: 1.0, minValue: 0.5, maxValue: 2.0, target: nil, action: nil)
    private let contrastValueLabel = NSTextField(labelWithString: "100%")

    private let brightnessSlider = NSSlider(value: 0.0, minValue: -0.3, maxValue: 0.3, target: nil, action: nil)
    private let brightnessValueLabel = NSTextField(labelWithString: "0%")

    private let saturationSlider = NSSlider(value: 1.0, minValue: 0.0, maxValue: 2.0, target: nil, action: nil)
    private let saturationValueLabel = NSTextField(labelWithString: "100%")

    private let presetSegment = NSSegmentedControl(
        labels: ["기본 원본", "색뜸 해결", "선명한 게임"],
        trackingMode: .momentary,
        target: nil,
        action: nil
    )
    private let srgbCheckbox = NSButton(checkboxWithTitle: "sRGB 색 공간 강제 적용 (비활성 권장)", target: nil, action: nil)
    private let resetButton = NSButton(title: "전체 초기화", target: nil, action: nil)

    override func loadView() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 310, height: 320))
        container.wantsLayer = true
        self.view = container

        let titleLabel = NSTextField(labelWithString: "화면 색상 / 밝기 / 명암비 보정")
        titleLabel.font = .systemFont(ofSize: 13, weight: .bold)

        let descLabel = NSTextField(labelWithString: "색이 뿌옇게 뜨거나 어두울 때 실시간으로 보정합니다.")
        descLabel.font = .systemFont(ofSize: 11)
        descLabel.textColor = .secondaryLabelColor

        // 각 슬라이더별 전용 액션 연결
        blackLevelSlider.target = self
        blackLevelSlider.action = #selector(blackLevelSliderChanged(_:))
        blackLevelSlider.isContinuous = true

        contrastSlider.target = self
        contrastSlider.action = #selector(contrastSliderChanged(_:))
        contrastSlider.isContinuous = true

        brightnessSlider.target = self
        brightnessSlider.action = #selector(brightnessSliderChanged(_:))
        brightnessSlider.isContinuous = true

        saturationSlider.target = self
        saturationSlider.action = #selector(saturationSliderChanged(_:))
        saturationSlider.isContinuous = true

        presetSegment.target = self
        presetSegment.action = #selector(presetSelected)
        presetSegment.segmentStyle = .texturedRounded
        presetSegment.font = .systemFont(ofSize: 11, weight: .medium)

        srgbCheckbox.target = self
        srgbCheckbox.action = #selector(checkboxChanged)
        srgbCheckbox.font = .systemFont(ofSize: 11)

        resetButton.target = self
        resetButton.action = #selector(resetClicked)
        resetButton.bezelStyle = .rounded
        resetButton.font = .systemFont(ofSize: 11, weight: .medium)

        [blackLevelValueLabel, contrastValueLabel, brightnessValueLabel, saturationValueLabel].forEach {
            $0.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            $0.alignment = .right
            $0.widthAnchor.constraint(equalToConstant: 52).isActive = true
        }

        func makeRow(label: String, tooltip: String, slider: NSSlider, valueLabel: NSTextField) -> NSView {
            let lbl = NSTextField(labelWithString: label)
            lbl.font = .systemFont(ofSize: 11, weight: .medium)
            lbl.toolTip = tooltip
            lbl.widthAnchor.constraint(equalToConstant: 52).isActive = true

            let row = NSStackView(views: [lbl, slider, valueLabel])
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 6
            row.widthAnchor.constraint(equalToConstant: 278).isActive = true
            return row
        }

        let blackRow = makeRow(label: "블랙레벨", tooltip: "마이너스로 내릴수록 뜬 회색이 깊은 블랙으로 가라앉습니다", slider: blackLevelSlider, valueLabel: blackLevelValueLabel)
        let contrastRow = makeRow(label: "명암비", tooltip: "어두운 곳과 밝은 곳의 대비를 높입니다", slider: contrastSlider, valueLabel: contrastValueLabel)
        let brightnessRow = makeRow(label: "밝기", tooltip: "전체적인 화면 밝기", slider: brightnessSlider, valueLabel: brightnessValueLabel)
        let saturationRow = makeRow(label: "색감", tooltip: "화면의 색상 채도", slider: saturationSlider, valueLabel: saturationValueLabel)

        let presetLabel = NSTextField(labelWithString: "원터치 추천 프리셋:")
        presetLabel.font = .systemFont(ofSize: 10.5, weight: .medium)
        presetLabel.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [
            titleLabel,
            descLabel,
            presetLabel,
            presetSegment,
            blackRow,
            contrastRow,
            brightnessRow,
            saturationRow,
            srgbCheckbox,
            resetButton
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 9
        stack.edgeInsets = NSEdgeInsets(top: 14, left: 16, bottom: 14, right: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        updateUIFromValues()
    }

    private func updateUIFromValues() {
        blackLevelSlider.doubleValue = Double(currentAdjustment.blackLevel)
        contrastSlider.doubleValue = Double(currentAdjustment.contrast)
        brightnessSlider.doubleValue = Double(currentAdjustment.brightness)
        saturationSlider.doubleValue = Double(currentAdjustment.saturation)
        srgbCheckbox.state = currentAdjustment.forceSRGB ? .on : .off

        updateValueLabelsOnly()
    }

    private func updateValueLabelsOnly() {
        let blPct = Int(round(currentAdjustment.blackLevel * 100 / 0.15))
        blackLevelValueLabel.stringValue = blPct >= 0 ? "+\(blPct)%" : "\(blPct)%"

        let cPct = Int(round(currentAdjustment.contrast * 100))
        contrastValueLabel.stringValue = "\(cPct)%"

        let bPct = Int(round(currentAdjustment.brightness * 100 / 0.3))
        brightnessValueLabel.stringValue = bPct >= 0 ? "+\(bPct)%" : "\(bPct)%"

        let sPct = Int(round(currentAdjustment.saturation * 100))
        saturationValueLabel.stringValue = "\(sPct)%"
    }

    @objc private func blackLevelSliderChanged(_ sender: NSSlider) {
        currentAdjustment.blackLevel = Float(sender.doubleValue)
        updateValueLabelsOnly()
        onAdjustmentChanged?(currentAdjustment)
        scheduleDebouncedSave()
    }

    @objc private func contrastSliderChanged(_ sender: NSSlider) {
        currentAdjustment.contrast = Float(sender.doubleValue)
        updateValueLabelsOnly()
        onAdjustmentChanged?(currentAdjustment)
        scheduleDebouncedSave()
    }

    @objc private func brightnessSliderChanged(_ sender: NSSlider) {
        currentAdjustment.brightness = Float(sender.doubleValue)
        updateValueLabelsOnly()
        onAdjustmentChanged?(currentAdjustment)
        scheduleDebouncedSave()
    }

    @objc private func saturationSliderChanged(_ sender: NSSlider) {
        currentAdjustment.saturation = Float(sender.doubleValue)
        updateValueLabelsOnly()
        onAdjustmentChanged?(currentAdjustment)
        scheduleDebouncedSave()
    }

    @objc private func presetSelected() {
        switch presetSegment.selectedSegment {
        case 0: // 기본 원본
            currentAdjustment = .default
        case 1: // 색뜸 해결 (Deep Black)
            currentAdjustment = .deepBlack
        case 2: // 선명한 게임 (Vivid)
            currentAdjustment = .vivid
        default:
            break
        }
        updateUIFromValues()
        currentAdjustment.save()
        onAdjustmentChanged?(currentAdjustment)
    }

    @objc private func checkboxChanged() {
        currentAdjustment.forceSRGB = (srgbCheckbox.state == .on)
        currentAdjustment.save()
        onAdjustmentChanged?(currentAdjustment)
    }

    @objc private func resetClicked() {
        currentAdjustment = .default
        updateUIFromValues()
        currentAdjustment.save()
        onAdjustmentChanged?(currentAdjustment)
    }

    private func scheduleDebouncedSave() {
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: false) { [weak self] _ in
            self?.currentAdjustment.save()
        }
    }
}
