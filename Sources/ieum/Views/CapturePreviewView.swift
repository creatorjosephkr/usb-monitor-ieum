import AppKit
import AVFoundation
import CoreImage
import QuartzCore

final class CapturePreviewView: NSView {
    let previewLayer = AVCaptureVideoPreviewLayer()
    let wifiVideoLayer = CALayer()
    private lazy var fallbackCIContext = CIContext()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        previewLayer.backgroundColor = NSColor.black.cgColor
        previewLayer.videoGravity = .resizeAspect
        layer?.addSublayer(previewLayer)

        wifiVideoLayer.backgroundColor = NSColor.black.cgColor
        wifiVideoLayer.contentsGravity = .resizeAspect
        wifiVideoLayer.magnificationFilter = .linear
        wifiVideoLayer.minificationFilter = .trilinear
        wifiVideoLayer.isHidden = true
        layer?.addSublayer(wifiVideoLayer)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.frame = bounds
        wifiVideoLayer.frame = bounds
        CATransaction.commit()
    }

    func setWiFiMode(_ isWiFi: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.frame = bounds
        wifiVideoLayer.frame = bounds
        previewLayer.isHidden = isWiFi
        wifiVideoLayer.isHidden = !isWiFi
        wifiVideoLayer.contents = nil
        CATransaction.commit()
        needsLayout = true
    }

    func setVideoGravity(_ gravity: AVLayerVideoGravity) {
        previewLayer.videoGravity = gravity
        wifiVideoLayer.contentsGravity = (gravity == .resizeAspectFill) ? .resizeAspectFill : .resizeAspect
    }

    func displayWiFiPixelBuffer(_ pixelBuffer: CVPixelBuffer) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let surface = CVPixelBufferGetIOSurface(pixelBuffer)?.takeUnretainedValue() {
            wifiVideoLayer.contents = surface
        } else {
            let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
            if let cgImage = fallbackCIContext.createCGImage(ciImage, from: ciImage.extent) {
                wifiVideoLayer.contents = cgImage
            }
        }
        CATransaction.commit()
    }

    func clearWiFiDisplay() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        wifiVideoLayer.contents = nil
        CATransaction.commit()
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
