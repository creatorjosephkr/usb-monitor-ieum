import AppKit
import AVFoundation
import CoreImage
import QuartzCore

final class CapturePreviewView: NSView {
    let previewLayer = AVCaptureVideoPreviewLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        previewLayer.backgroundColor = NSColor.black.cgColor
        previewLayer.videoGravity = .resizeAspect
        layer?.addSublayer(previewLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        previewLayer.frame = bounds
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            window?.toggleFullScreen(nil)
        } else {
            super.mouseDown(with: event)
        }
    }

    /// 화면 밝기 / 명암비 / 채도 / 블랙 레벨 실시간 하드웨어 가속 보정 적용
    func updateColorAdjustment(_ adjustment: ColorAdjustment) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        guard !adjustment.isDefault else {
            layer?.filters = nil
            return
        }

        var newFilters: [CIFilter] = []

        // 1. CIColorControls (명암비, 밝기, 채도)
        if let colorFilter = CIFilter(name: "CIColorControls") {
            colorFilter.setDefaults()
            colorFilter.setValue(adjustment.brightness, forKey: kCIInputBrightnessKey)
            colorFilter.setValue(adjustment.contrast, forKey: kCIInputContrastKey)
            colorFilter.setValue(adjustment.saturation, forKey: kCIInputSaturationKey)
            newFilters.append(colorFilter)
        }

        // 2. CIColorMatrix (블랙 레벨 / 암부 뜸 보정)
        if abs(adjustment.blackLevel) > 0.001, let matrixFilter = CIFilter(name: "CIColorMatrix") {
            matrixFilter.setDefaults()
            let b = CGFloat(adjustment.blackLevel)
            let bias = CIVector(x: b, y: b, z: b, w: 0.0)
            matrixFilter.setValue(bias, forKey: "inputBiasVector")
            newFilters.append(matrixFilter)
        }

        layer?.filters = newFilters
    }
}
