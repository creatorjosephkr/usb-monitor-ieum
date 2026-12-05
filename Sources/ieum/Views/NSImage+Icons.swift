import AppKit

extension NSImage {
    static func audioControlIcon() -> NSImage {
        let iconURL = Bundle.main.resourceURL?
            .appendingPathComponent("icons")
            .appendingPathComponent("audio-control.svg")

        if let iconURL, let image = NSImage(contentsOf: iconURL) {
            return image
        }

        if let image = NSImage(
            systemSymbolName: "slider.horizontal.3",
            accessibilityDescription: "오디오 장치 선택"
        ) {
            image.isTemplate = true
            return image
        }

        return NSImage(size: NSSize(width: 16, height: 16))
    }

    static func colorTuneIcon() -> NSImage {
        if let image = NSImage(
            systemSymbolName: "slider.horizontal.below.rectangle",
            accessibilityDescription: "색상 및 밝기 보정"
        ) {
            image.isTemplate = true
            return image
        }

        if let image = NSImage(
            systemSymbolName: "sun.max",
            accessibilityDescription: "색상 및 밝기 보정"
        ) {
            image.isTemplate = true
            return image
        }

        return NSImage(size: NSSize(width: 16, height: 16))
    }

    static func volumeIcon() -> NSImage {
        let iconURL = Bundle.main.resourceURL?
            .appendingPathComponent("icons")
            .appendingPathComponent("volume.svg")

        if let iconURL, let image = NSImage(contentsOf: iconURL) {
            return image
        }

        if let image = NSImage(
            systemSymbolName: "speaker.wave.2",
            accessibilityDescription: "소리 켜짐"
        ) {
            image.isTemplate = true
            return image
        }

        return NSImage(size: NSSize(width: 16, height: 16))
    }

    static func volumeOffIcon() -> NSImage {
        let iconURL = Bundle.main.resourceURL?
            .appendingPathComponent("icons")
            .appendingPathComponent("volume-off.svg")

        if let iconURL, let image = NSImage(contentsOf: iconURL) {
            return image
        }

        if let image = NSImage(
            systemSymbolName: "speaker.slash",
            accessibilityDescription: "소리 꺼짐"
        ) {
            image.isTemplate = true
            return image
        }

        return NSImage(size: NSSize(width: 16, height: 16))
    }

    static func videoIcon() -> NSImage {
        let iconURL = Bundle.main.resourceURL?
            .appendingPathComponent("icons")
            .appendingPathComponent("video.svg")

        if let iconURL, let image = NSImage(contentsOf: iconURL) {
            return image
        }

        if let image = NSImage(
            systemSymbolName: "video",
            accessibilityDescription: "녹화"
        ) {
            image.isTemplate = true
            return image
        }

        return NSImage(size: NSSize(width: 16, height: 16))
    }

    static func folderOpenIcon() -> NSImage {
        let iconURL = Bundle.main.resourceURL?
            .appendingPathComponent("icons")
            .appendingPathComponent("folder-open.svg")

        if let iconURL, let image = NSImage(contentsOf: iconURL) {
            return image
        }

        if let image = NSImage(
            systemSymbolName: "folder",
            accessibilityDescription: "저장 폴더 열기"
        ) {
            image.isTemplate = true
            return image
        }

        return NSImage(size: NSSize(width: 16, height: 16))
    }

    static func cameraIcon() -> NSImage {
        let iconURL = Bundle.main.resourceURL?
            .appendingPathComponent("icons")
            .appendingPathComponent("camera.svg")

        if let iconURL, let image = NSImage(contentsOf: iconURL) {
            return image
        }

        if let image = NSImage(
            systemSymbolName: "camera",
            accessibilityDescription: "캡처"
        ) {
            image.isTemplate = true
            return image
        }

        return NSImage(size: NSSize(width: 16, height: 16))
    }

    static func appIcon() -> NSImage {
        let iconURL = Bundle.main.resourceURL?
            .appendingPathComponent("icons")
            .appendingPathComponent("icon.svg")

        if let iconURL, let image = NSImage(contentsOf: iconURL) {
            return image
        }

        return NSImage(size: NSSize(width: 20, height: 20))
    }

    static func powerIcon() -> NSImage {
        if let url = Bundle.module.url(forResource: "power", withExtension: "svg"),
           let image = NSImage(contentsOf: url) {
            image.isTemplate = true
            return image
        }

        if let image = NSImage(
            systemSymbolName: "power",
            accessibilityDescription: "완전종료"
        ) {
            image.isTemplate = true
            return image
        }

        return NSImage(size: NSSize(width: 16, height: 16))
    }

    static func sponIcon() -> NSImage {
        if let url = Bundle.module.url(forResource: "spon", withExtension: "svg"),
           let image = NSImage(contentsOf: url) {
            image.isTemplate = true
            return image
        }
        return NSImage(size: NSSize(width: 20, height: 20))
    }

    static func modeSwitchIcon() -> NSImage {
        if let image = NSImage(
            systemSymbolName: "rectangle.2.swap",
            accessibilityDescription: "모드 전환"
        ) {
            image.isTemplate = true
            return image
        }
        if let image = NSImage(
            systemSymbolName: "arrow.triangle.2.circlepath",
            accessibilityDescription: "모드 전환"
        ) {
            image.isTemplate = true
            return image
        }
        return NSImage(size: NSSize(width: 16, height: 16))
    }
}
