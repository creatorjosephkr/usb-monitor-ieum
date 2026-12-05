import Foundation
import ServiceManagement

enum AutoStartMode: String, CaseIterable {
    case none
    case sender
    case receiver

    var title: String {
        switch self {
        case .none:
            return "사용 안 함 (모드 선택 화면)"
        case .sender:
            return "송신 모드 (자동 공유)"
        case .receiver:
            return "수신 모드"
        }
    }
}

final class AutoStartSettings {
    static let shared = AutoStartSettings()

    static let delayOptions: [(seconds: Int, title: String)] = [
        (0, "즉시"),
        (3, "3초 후"),
        (5, "5초 후"),
        (10, "10초 후"),
        (15, "15초 후")
    ]

    private enum Keys {
        static let autoStartMode = "autoStartMode"
        static let autoStartDelaySeconds = "autoStartDelaySeconds"
        static let autoConnectWiFiReceiver = "autoConnectWiFiReceiver"
        static let lastWiFiPeerName = "lastWiFiPeerName"
        static let lastSenderPresetID = "lastSenderPresetID"
        static let lastSenderIncludeAudio = "lastSenderIncludeAudio"
        static let lastSenderDisplayID = "lastSenderDisplayID"
    }

    private let defaults = UserDefaults.standard

    private init() {
        defaults.register(defaults: [
            Keys.autoStartMode: AutoStartMode.none.rawValue,
            Keys.autoStartDelaySeconds: 5,
            Keys.autoConnectWiFiReceiver: true,
            Keys.lastSenderPresetID: "1080p60",
            Keys.lastSenderIncludeAudio: true,
            Keys.lastSenderDisplayID: 0
        ])
    }

    var autoStartMode: AutoStartMode {
        get {
            guard let raw = defaults.string(forKey: Keys.autoStartMode),
                  let mode = AutoStartMode(rawValue: raw) else {
                return .none
            }
            return mode
        }
        set {
            defaults.set(newValue.rawValue, forKey: Keys.autoStartMode)
        }
    }

    var autoStartDelaySeconds: Int {
        get {
            let value = defaults.integer(forKey: Keys.autoStartDelaySeconds)
            return Self.delayOptions.contains(where: { $0.seconds == value }) ? value : 5
        }
        set {
            defaults.set(newValue, forKey: Keys.autoStartDelaySeconds)
        }
    }

    var autoConnectWiFiReceiver: Bool {
        get { defaults.bool(forKey: Keys.autoConnectWiFiReceiver) }
        set { defaults.set(newValue, forKey: Keys.autoConnectWiFiReceiver) }
    }

    var lastWiFiPeerName: String? {
        get { defaults.string(forKey: Keys.lastWiFiPeerName) }
        set { defaults.set(newValue, forKey: Keys.lastWiFiPeerName) }
    }

    var lastSenderPresetID: String {
        get { defaults.string(forKey: Keys.lastSenderPresetID) ?? "1080p60" }
        set { defaults.set(newValue, forKey: Keys.lastSenderPresetID) }
    }

    var lastSenderIncludeAudio: Bool {
        get { defaults.bool(forKey: Keys.lastSenderIncludeAudio) }
        set { defaults.set(newValue, forKey: Keys.lastSenderIncludeAudio) }
    }

    var lastSenderDisplayID: UInt32 {
        get { UInt32(max(0, defaults.integer(forKey: Keys.lastSenderDisplayID))) }
        set { defaults.set(Int(newValue), forKey: Keys.lastSenderDisplayID) }
    }
}

enum LoginItemManager {
    private static let label = "local.ieum.app"

    private static var launchAgentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library")
            .appendingPathComponent("LaunchAgents")
            .appendingPathComponent("\(label).plist")
    }

    static var isEnabled: Bool {
        if SMAppService.mainApp.status == .enabled {
            return true
        }
        return FileManager.default.fileExists(atPath: launchAgentURL.path)
    }

    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Result<String, Error> {
        if enabled {
            do {
                if Bundle.main.bundleURL.pathExtension == "app" {
                    try SMAppService.mainApp.register()
                    if SMAppService.mainApp.status == .enabled {
                        try? FileManager.default.removeItem(at: launchAgentURL)
                        return .success("로그인 시 자동 실행 설정됨")
                    }
                }
            } catch {
                // SMAppService 등록 불가 환경(개발 빌드/ad-hoc 등)에서는 LaunchAgent로 폴백
            }

            do {
                try writeLaunchAgentPlist()
                return .success("로그인 시 자동 실행 설정됨 (LaunchAgent)")
            } catch {
                return .failure(error)
            }
        } else {
            try? SMAppService.mainApp.unregister()
            if FileManager.default.fileExists(atPath: launchAgentURL.path) {
                do {
                    try FileManager.default.removeItem(at: launchAgentURL)
                } catch {
                    return .failure(error)
                }
            }
            return .success("자동 실행 해제됨")
        }
    }

    private static func writeLaunchAgentPlist() throws {
        let dir = launchAgentURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let programArguments: [String]
        let bundleURL = Bundle.main.bundleURL
        if bundleURL.pathExtension == "app" {
            programArguments = ["/usr/bin/open", "-a", bundleURL.path]
        } else if let execPath = Bundle.main.executablePath {
            programArguments = [execPath]
        } else {
            programArguments = [CommandLine.arguments[0]]
        }

        let plist: [String: Any] = [
            "Label": label,
            "ProgramArguments": programArguments,
            "RunAtLoad": true
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: launchAgentURL, options: .atomic)
    }
}
