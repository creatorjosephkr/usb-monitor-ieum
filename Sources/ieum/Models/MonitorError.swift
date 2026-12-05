import Foundation

enum MonitorError: LocalizedError {
    case inputUnavailable
    case recordingUnavailable
    case audioUnavailable

    var errorDescription: String? {
        switch self {
        case .inputUnavailable:
            return "이 입력 장치를 사용할 수 없음"
        case .recordingUnavailable:
            return "녹화 사용 불가"
        case .audioUnavailable:
            return "오디오 사용 불가"
        }
    }
}
