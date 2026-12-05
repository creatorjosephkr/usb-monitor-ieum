import AudioToolbox
import CoreMedia
import Foundation

final class WiFiAudioPlayer {
    private var outputQueue: AudioQueueRef?
    private let lock = NSLock()
    private var queuedBufferCount = 0
    private let maxQueuedBuffers = 6

    private var audioFormat = AudioStreamBasicDescription(
        mSampleRate: Float64(WiFiCastConstants.audioSampleRate),
        mFormatID: kAudioFormatLinearPCM,
        mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
        mBytesPerPacket: 4,
        mFramesPerPacket: 1,
        mBytesPerFrame: 4,
        mChannelsPerFrame: UInt32(WiFiCastConstants.audioChannels),
        mBitsPerChannel: 16,
        mReserved: 0
    )

    var volume: Float = 0.5 {
        didSet {
            lock.lock()
            let queue = outputQueue
            lock.unlock()
            if let queue {
                AudioQueueSetParameter(queue, kAudioQueueParam_Volume, volume)
            }
        }
    }

    deinit {
        stop()
    }

    func start() {
        stop()

        var queueRef: AudioQueueRef?
        let userData = Unmanaged.passUnretained(self).toOpaque()
        let status = AudioQueueNewOutput(&audioFormat, Self.outputCallback, userData, nil, nil, 0, &queueRef)
        guard status == noErr, let queueRef else { return }

        AudioQueueSetParameter(queueRef, kAudioQueueParam_Volume, volume)
        AudioQueueStart(queueRef, nil)

        lock.lock()
        outputQueue = queueRef
        queuedBufferCount = 0
        lock.unlock()
    }

    func stop() {
        lock.lock()
        let queue = outputQueue
        outputQueue = nil
        queuedBufferCount = 0
        lock.unlock()

        if let queue {
            AudioQueueStop(queue, true)
            AudioQueueDispose(queue, true)
        }
    }

    func enqueue(pcmData: Data) {
        guard !pcmData.isEmpty else { return }

        lock.lock()
        guard let queue = outputQueue, queuedBufferCount < maxQueuedBuffers else {
            lock.unlock()
            return
        }
        queuedBufferCount += 1
        lock.unlock()

        var bufferRef: AudioQueueBufferRef?
        let byteCount = UInt32(pcmData.count)
        let allocStatus = AudioQueueAllocateBuffer(queue, byteCount, &bufferRef)
        guard allocStatus == noErr, let bufferRef else {
            decrementQueuedCount()
            return
        }

        pcmData.withUnsafeBytes { rawBytes in
            if let src = rawBytes.baseAddress {
                memcpy(bufferRef.pointee.mAudioData, src, pcmData.count)
            }
        }
        bufferRef.pointee.mAudioDataByteSize = byteCount

        let enqueueStatus = AudioQueueEnqueueBuffer(queue, bufferRef, 0, nil)
        if enqueueStatus != noErr {
            AudioQueueFreeBuffer(queue, bufferRef)
            decrementQueuedCount()
        }
    }

    private func decrementQueuedCount() {
        lock.lock()
        queuedBufferCount = max(0, queuedBufferCount - 1)
        lock.unlock()
    }

    private static let outputCallback: AudioQueueOutputCallback = { userData, queue, buffer in
        AudioQueueFreeBuffer(queue, buffer)
        guard let userData else { return }
        Unmanaged<WiFiAudioPlayer>.fromOpaque(userData).takeUnretainedValue().decrementQueuedCount()
    }

    static func makeAudioSampleBuffer(pcmData: Data, timestampUs: Int64) -> CMSampleBuffer? {
        let bytesPerFrame = 4
        let sampleCount = pcmData.count / bytesPerFrame
        guard sampleCount > 0 else { return nil }

        var asbd = AudioStreamBasicDescription(
            mSampleRate: Float64(WiFiCastConstants.audioSampleRate),
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: UInt32(bytesPerFrame),
            mFramesPerPacket: 1,
            mBytesPerFrame: UInt32(bytesPerFrame),
            mChannelsPerFrame: UInt32(WiFiCastConstants.audioChannels),
            mBitsPerChannel: 16,
            mReserved: 0
        )

        var formatDesc: CMAudioFormatDescription?
        let fmtStatus = CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault,
            asbd: &asbd,
            layoutSize: 0,
            layout: nil,
            magicCookieSize: 0,
            magicCookie: nil,
            extensions: nil,
            formatDescriptionOut: &formatDesc
        )
        guard fmtStatus == noErr, let formatDesc else { return nil }

        var blockBuffer: CMBlockBuffer?
        let byteLength = sampleCount * bytesPerFrame
        let allocStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: byteLength,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: byteLength,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard allocStatus == kCMBlockBufferNoErr, let blockBuffer else { return nil }

        let replaceStatus = pcmData.withUnsafeBytes { rawBytes -> OSStatus in
            guard let baseAddress = rawBytes.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(
                with: baseAddress,
                blockBuffer: blockBuffer,
                offsetIntoDestination: 0,
                dataLength: byteLength
            )
        }
        guard replaceStatus == kCMBlockBufferNoErr else { return nil }

        var sampleBuffer: CMSampleBuffer?
        let pts = CMTime(value: timestampUs, timescale: 1_000_000)
        let createStatus = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: formatDesc,
            sampleCount: sampleCount,
            presentationTimeStamp: pts,
            packetDescriptions: nil,
            sampleBufferOut: &sampleBuffer
        )
        guard createStatus == noErr else { return nil }
        return sampleBuffer
    }
}
