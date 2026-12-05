import Foundation

struct ColorAdjustment: Codable, Equatable {
    /// 밝기 (-0.3 ~ 0.3, 기본 0.0)
    var brightness: Float = 0.0
    /// 명암비 (0.5 ~ 2.0, 기본 1.0)
    var contrast: Float = 1.0
    /// 채도 (0.0 ~ 2.0, 기본 1.0)
    var saturation: Float = 1.0
    /// 블랙 레벨 / 암부 보정 (-0.15 ~ 0.15, 기본 0.0): 마이너스로 내릴수록 뜬 회색 블랙이 칠흑 같은 리얼 블랙으로 가라앉음
    var blackLevel: Float = 0.0
    /// sRGB 색 공간 강제 적용 여부 (기본 false)
    var forceSRGB: Bool = false

    static let `default` = ColorAdjustment()

    /// 색뜸 해결 / Deep Black 프리셋 (물빠짐 및 블랙 뜸 현상 즉시 해결)
    static let deepBlack = ColorAdjustment(
        brightness: -0.02,
        contrast: 1.15,
        saturation: 1.08,
        blackLevel: -0.05,
        forceSRGB: false
    )

    /// 선명한 게임 콘솔 프리셋 (생생하고 또렷한 색감)
    static let vivid = ColorAdjustment(
        brightness: 0.0,
        contrast: 1.20,
        saturation: 1.20,
        blackLevel: -0.04,
        forceSRGB: false
    )

    var isDefault: Bool {
        abs(brightness) < 0.001 &&
        abs(contrast - 1.0) < 0.001 &&
        abs(saturation - 1.0) < 0.001 &&
        abs(blackLevel) < 0.001 &&
        !forceSRGB
    }

    private static let userDefaultsKey = "ieum.colorAdjustment"

    static func load() -> ColorAdjustment {
        guard let data = UserDefaults.standard.data(forKey: userDefaultsKey),
              let decoded = try? JSONDecoder().decode(ColorAdjustment.self, from: data) else {
            return .default
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.userDefaultsKey)
        }
    }
}
