import CoreMedia
import CoreVideo
import Foundation
import VideoToolbox

enum WiFiVideoEncoderError: LocalizedError {
    case sessionCreationFailed(OSStatus)

    var errorDescription: String? {
        switch self {
        case .sessionCreationFailed(let status):
            return "하드웨어 H.264 인코더 초기화 실패 (코드: \(status))"
        }
    }
}

final class WiFiVideoEncoder {
    var onParameterSets: (([Data], [Data]) -> Void)?
    var onEncodedFrame: ((Data, Int64, Bool) -> Void)?

    private let lock = NSLock()
    private var session: VTCompressionSession?
    private var needsKeyframe = true
    private var targetFPS: Int = 60

    deinit {
        stop()
    }

    func start(width: Int32, height: Int32, fps: Int, bitrateBps: Int) throws {
        stop()

        let evenWidth = max(2, width & ~1)
        let evenHeight = max(2, height & ~1)

        let encoderSpecification: [CFString: Any] = [
            kVTVideoEncoderSpecification_EnableHardwareAcceleratedVideoEncoder: kCFBooleanTrue as Any
        ]
        var newSession: VTCompressionSession?
        let status = VTCompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            width: evenWidth,
            height: evenHeight,
            codecType: kCMVideoCodecType_H264,
            encoderSpecification: encoderSpecification as CFDictionary,
            imageBufferAttributes: nil,
            compressedDataAllocator: nil,
            outputCallback: Self.compressionOutputCallback,
            refcon: Unmanaged.passUnretained(self).toOpaque(),
            compressionSessionOut: &newSession
        )

        guard status == noErr, let createdSession = newSession else {
            throw WiFiVideoEncoderError.sessionCreationFailed(status)
        }

        VTSessionSetProperty(createdSession, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        VTSessionSetProperty(createdSession, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse)
        VTSessionSetProperty(createdSession, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_H264_High_AutoLevel)
        VTSessionSetProperty(createdSession, key: kVTCompressionPropertyKey_H264EntropyMode, value: kVTH264EntropyMode_CABAC)
        VTSessionSetProperty(createdSession, key: kVTCompressionPropertyKey_Quality, value: 0.85 as CFNumber)
        VTSessionSetProperty(createdSession, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: (fps * 2) as CFNumber)
        VTSessionSetProperty(createdSession, key: kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, value: 2.0 as CFNumber)
        VTSessionSetProperty(createdSession, key: kVTCompressionPropertyKey_ExpectedFrameRate, value: fps as CFNumber)
        VTSessionSetProperty(createdSession, key: kVTCompressionPropertyKey_AverageBitRate, value: bitrateBps as CFNumber)
        VTSessionSetProperty(createdSession, key: kVTCompressionPropertyKey_ColorPrimaries, value: kCVImageBufferColorPrimaries_ITU_R_709_2)
        VTSessionSetProperty(createdSession, key: kVTCompressionPropertyKey_TransferFunction, value: kCVImageBufferTransferFunction_ITU_R_709_2)
        VTSessionSetProperty(createdSession, key: kVTCompressionPropertyKey_YCbCrMatrix, value: kCVImageBufferYCbCrMatrix_ITU_R_709_2)

        let bytesPerSecondLimit = max(1, (bitrateBps / 8) * 2)
        let dataRateLimits: [NSNumber] = [NSNumber(value: bytesPerSecondLimit), NSNumber(value: 1.0)]
        VTSessionSetProperty(createdSession, key: kVTCompressionPropertyKey_DataRateLimits, value: dataRateLimits as CFArray)

        VTCompressionSessionPrepareToEncodeFrames(createdSession)

        lock.lock()
        session = createdSession
        needsKeyframe = true
        targetFPS = max(1, fps)
        lock.unlock()
    }

    func forceNextKeyframe() {
        lock.lock()
        needsKeyframe = true
        lock.unlock()
    }

    func encode(pixelBuffer: CVPixelBuffer, presentationTimeStamp: CMTime, duration: CMTime) {
        lock.lock()
        guard let activeSession = session else {
            lock.unlock()
            return
        }
        let forceKey = needsKeyframe
        needsKeyframe = false
        let fps = targetFPS
        lock.unlock()

        let effectiveDuration = CMTIME_IS_VALID(duration) && duration.seconds > 0
            ? duration
            : CMTime(value: 1, timescale: CMTimeScale(fps))

        var frameProperties: CFDictionary?
        if forceKey {
            frameProperties = [kVTEncodeFrameOptionKey_ForceKeyFrame: kCFBooleanTrue] as CFDictionary
        }

        let status = VTCompressionSessionEncodeFrame(
            activeSession,
            imageBuffer: pixelBuffer,
            presentationTimeStamp: presentationTimeStamp,
            duration: effectiveDuration,
            frameProperties: frameProperties,
            sourceFrameRefcon: nil,
            infoFlagsOut: nil
        )

        if status != noErr && forceKey {
            forceNextKeyframe()
        }
    }

    func stop() {
        lock.lock()
        let activeSession = session
        session = nil
        needsKeyframe = true
        lock.unlock()

        guard let activeSession else { return }
        VTCompressionSessionCompleteFrames(activeSession, untilPresentationTimeStamp: .invalid)
        VTCompressionSessionInvalidate(activeSession)
    }

    private func handleOutput(status: OSStatus, sampleBuffer: CMSampleBuffer?) {
        guard status == noErr,
              let sampleBuffer,
              CMSampleBufferDataIsReady(sampleBuffer) else {
            return
        }

        var isKeyframe = true
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false),
           CFArrayGetCount(attachments) > 0,
           let rawDict = CFArrayGetValueAtIndex(attachments, 0) {
            let dict = unsafeBitCast(rawDict, to: CFDictionary.self)
            let key = Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque()
            if let rawVal = CFDictionaryGetValue(dict, key) {
                let boolVal = unsafeBitCast(rawVal, to: CFBoolean.self)
                isKeyframe = !CFBooleanGetValue(boolVal)
            }
        }

        if isKeyframe, let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer) {
            var parameterSetCount = 0
            CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                formatDescription,
                parameterSetIndex: 0,
                parameterSetPointerOut: nil,
                parameterSetSizeOut: nil,
                parameterSetCountOut: &parameterSetCount,
                nalUnitHeaderLengthOut: nil
            )

            var spsList: [Data] = []
            var ppsList: [Data] = []
            for index in 0..<parameterSetCount {
                var pointer: UnsafePointer<UInt8>?
                var size = 0
                let paramStatus = CMVideoFormatDescriptionGetH264ParameterSetAtIndex(
                    formatDescription,
                    parameterSetIndex: index,
                    parameterSetPointerOut: &pointer,
                    parameterSetSizeOut: &size,
                    parameterSetCountOut: nil,
                    nalUnitHeaderLengthOut: nil
                )
                guard paramStatus == noErr, let pointer, size > 0 else { continue }
                let nalData = Data(bytes: pointer, count: size)
                let nalType = pointer[0] & 0x1F
                if nalType == 7 {
                    spsList.append(nalData)
                } else if nalType == 8 {
                    ppsList.append(nalData)
                }
            }

            if !spsList.isEmpty && !ppsList.isEmpty {
                onParameterSets?(spsList, ppsList)
            }
        }

        guard let dataBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else {
            return
        }

        let totalLength = CMBlockBufferGetDataLength(dataBuffer)
        guard totalLength > 0 else { return }

        var frameData = Data(count: totalLength)
        let copyStatus = frameData.withUnsafeMutableBytes { rawBuffer -> OSStatus in
            guard let baseAddress = rawBuffer.baseAddress else { return -1 }
            return CMBlockBufferCopyDataBytes(dataBuffer, atOffset: 0, dataLength: totalLength, destination: baseAddress)
        }
        guard copyStatus == noErr else { return }

        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let timestampUs: Int64
        if CMTIME_IS_VALID(pts) {
            timestampUs = Int64((CMTimeGetSeconds(pts) * 1_000_000.0).rounded())
        } else {
            timestampUs = 0
        }

        onEncodedFrame?(frameData, max(0, timestampUs), isKeyframe)
    }

    private static let compressionOutputCallback: VTCompressionOutputCallback = { refcon, _, status, _, sampleBuffer in
        guard let refcon else { return }
        let encoder = Unmanaged<WiFiVideoEncoder>.fromOpaque(refcon).takeUnretainedValue()
        encoder.handleOutput(status: status, sampleBuffer: sampleBuffer)
    }
}
