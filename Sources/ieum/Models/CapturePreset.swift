import Foundation

enum CodecPreference: String, Codable {
    case any            // 장치 최적 자동 (기본)
    case uncompressed   // 비압축 YUV (압축 왜곡/색번짐 0%, 선명한 텍스트)
    case mjpeg          // 고프레임 MJPEG (부드러운 영상 우선)
}

struct CapturePreset {
    let title: String
    let width: Int32
    let height: Int32
    let fps: Double
    let codecPreference: CodecPreference

    init(title: String, width: Int32, height: Int32, fps: Double, codecPreference: CodecPreference = .any) {
        self.title = title
        self.width = width
        self.height = height
        self.fps = fps
        self.codecPreference = codecPreference
    }

    static let all = [
        CapturePreset(title: "화질 우선 1080p/60fps (기본)", width: 1920, height: 1080, fps: 60, codecPreference: .any),
        CapturePreset(title: "비압축 YUV 1080p (선명한 텍스트)", width: 1920, height: 1080, fps: 60, codecPreference: .uncompressed),
        CapturePreset(title: "고프레임 1080p/60fps (MJPEG)", width: 1920, height: 1080, fps: 60, codecPreference: .mjpeg),
        CapturePreset(title: "안정성 우선 1080p/30fps", width: 1920, height: 1080, fps: 30, codecPreference: .any),
        CapturePreset(title: "비압축 YUV 720p (선명한 텍스트)", width: 1280, height: 720, fps: 60, codecPreference: .uncompressed),
        CapturePreset(title: "반응속도 720p/60fps", width: 1280, height: 720, fps: 60, codecPreference: .any),
        CapturePreset(title: "4K(UHD) 2160p/30fps", width: 3840, height: 2160, fps: 30, codecPreference: .any),
        CapturePreset(title: "4K(UHD) 2160p/60fps", width: 3840, height: 2160, fps: 60, codecPreference: .any)
    ]
}

