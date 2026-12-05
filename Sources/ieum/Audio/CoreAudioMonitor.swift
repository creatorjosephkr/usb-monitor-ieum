import Foundation
import AudioToolbox
import CoreAudio

final class CoreAudioMonitor {
    private var inputQueue: AudioQueueRef?
    private var outputQueue: AudioQueueRef?
    private var inputBuffers: [AudioQueueBufferRef?] = Array(repeating: nil, count: 3)
    private var audioFormat = AudioStreamBasicDescription(
        mSampleRate: 48000,
        mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
        mBytesPerPacket: 4,
        mFramesPerPacket: 1,
        mBytesPerFrame: 4,
        mChannelsPerFrame: 2,
        mBitsPerChannel: 16,
        mReserved: 0
    )

    var volume: Float = 0.5 {
        didSet {
            if let outputQueue {
                AudioQueueSetParameter(outputQueue, kAudioQueueParam_Volume, volume)
            }
        }
    }

    func start(deviceUID: String) throws {
        stop()

        var inputQueueRef: AudioQueueRef?
        var outputQueueRef: AudioQueueRef?
        let userData = Unmanaged.passUnretained(self).toOpaque()

        var status = AudioQueueNewInput(&audioFormat, Self.inputCallback, userData, nil, nil, 0, &inputQueueRef)
        guard status == noErr, let inputQueueRef else {
            throw MonitorError.audioUnavailable
        }

        var currentDevice = deviceUID as CFString
        status = withUnsafePointer(to: &currentDevice) {
            AudioQueueSetProperty(
                inputQueueRef,
                kAudioQueueProperty_CurrentDevice,
                $0,
                UInt32(MemoryLayout<CFString>.size)
            )
        }
        guard status == noErr else {
            AudioQueueDispose(inputQueueRef, true)
            throw MonitorError.audioUnavailable
        }

        status = AudioQueueNewOutput(&audioFormat, Self.outputCallback, userData, nil, nil, 0, &outputQueueRef)
        guard status == noErr, let outputQueueRef else {
            AudioQueueDispose(inputQueueRef, true)
            throw MonitorError.audioUnavailable
        }

        inputQueue = inputQueueRef
        outputQueue = outputQueueRef
        AudioQueueSetParameter(outputQueueRef, kAudioQueueParam_Volume, volume)

        let bufferSize: UInt32 = 8192
        for index in inputBuffers.indices {
            var buffer: AudioQueueBufferRef?
            AudioQueueAllocateBuffer(inputQueueRef, bufferSize, &buffer)
            if let buffer {
                inputBuffers[index] = buffer
                AudioQueueEnqueueBuffer(inputQueueRef, buffer, 0, nil)
            }
        }

        AudioQueueStart(outputQueueRef, nil)
        AudioQueueStart(inputQueueRef, nil)
    }

    func stop() {
        if let inputQueue {
            AudioQueueStop(inputQueue, true)
            AudioQueueDispose(inputQueue, true)
        }

        if let outputQueue {
            AudioQueueStop(outputQueue, true)
            AudioQueueDispose(outputQueue, true)
        }

        inputQueue = nil
        outputQueue = nil
        inputBuffers = Array(repeating: nil, count: 3)
    }

    private func handleInputBuffer(_ inputBuffer: AudioQueueBufferRef, packetCount: UInt32) {
        guard let inputQueue, let outputQueue else {
            return
        }

        if volume > 0, inputBuffer.pointee.mAudioDataByteSize > 0 {
            var outputBuffer: AudioQueueBufferRef?
            AudioQueueAllocateBuffer(outputQueue, inputBuffer.pointee.mAudioDataByteSize, &outputBuffer)

            if let outputBuffer {
                memcpy(
                    outputBuffer.pointee.mAudioData,
                    inputBuffer.pointee.mAudioData,
                    Int(inputBuffer.pointee.mAudioDataByteSize)
                )
                outputBuffer.pointee.mAudioDataByteSize = inputBuffer.pointee.mAudioDataByteSize
                AudioQueueEnqueueBuffer(outputQueue, outputBuffer, 0, nil)
            }
        }

        AudioQueueEnqueueBuffer(inputQueue, inputBuffer, 0, nil)
    }

    private static let inputCallback: AudioQueueInputCallback = { userData, _, buffer, _, packets, _ in
        guard let userData else {
            return
        }

        Unmanaged<CoreAudioMonitor>
            .fromOpaque(userData)
            .takeUnretainedValue()
            .handleInputBuffer(buffer, packetCount: packets)
    }

    private static let outputCallback: AudioQueueOutputCallback = { _, queue, buffer in
        AudioQueueFreeBuffer(queue, buffer)
    }
}
