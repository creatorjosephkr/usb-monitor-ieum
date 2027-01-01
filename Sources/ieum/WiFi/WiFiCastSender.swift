import AudioToolbox
import AVFoundation
import CoreGraphics
import CoreMedia
import Darwin
import Foundation
import Network
import ScreenCaptureKit

struct WiFiDisplayInfo {
    let displayID: CGDirectDisplayID
    let title: String
    let width: Int
    let height: Int
    let scDisplay: SCDisplay
}

struct WiFiSenderStats {
    let connectedClients: Int
    let fps: Double
    let bitrateMbps: Double
    let width: Int
    let height: Int
}

final class WiFiCastSender: NSObject, SCStreamOutput, SCStreamDelegate {
    var onStateChanged: ((Bool, String) -> Void)?
    var onStatsUpdated: ((WiFiSenderStats) -> Void)?
    var onError: ((String) -> Void)?

    private let streamQueue = DispatchQueue(label: "ieum.wifi-sender-stream")
    private let networkQueue = DispatchQueue(label: "ieum.wifi-sender-network")
    private let clientsLock = NSLock()
    private let ptsLock = NSLock()
    private let statsLock = NSLock()

    private var listener: NWListener?
    private var stream: SCStream?
    private let encoder = WiFiVideoEncoder()
    private var clients: [ObjectIdentifier: ClientSession] = [:]

    private var latestSPS: [Data] = []
    private var latestPPS: [Data] = []
    private var helloPayloadData = Data()
    private var basePTS: CMTime?
    private var lastPixelBuffer: CVPixelBuffer?
    private var lastVideoRelPTS: CMTime = .invalid
    private var targetFPS: Int = 60

    private var currentWidth: Int = 1920
    private var currentHeight: Int = 1080
    private var currentFPS: Int = 60
    private var boundAddressText: String = ""
    private var isRunning = false

    private var statsTimer: DispatchSourceTimer?
    private var frameCounter: Int = 0
    private var byteCounter: Int = 0

    deinit {
        stop()
    }

    static func loadAvailableDisplays(completion: @escaping (Result<[WiFiDisplayInfo], Error>) -> Void) {
        SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { content, error in
            if let error {
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
                return
            }

            let displays = (content?.displays ?? []).enumerated().map { index, display in
                let pixelSize = Self.nativePixelSize(for: display)
                let isMain = display.displayID == CGMainDisplayID()
                let label = isMain ? "주 디스플레이" : "디스플레이 \(index + 1)"
                return WiFiDisplayInfo(
                    displayID: display.displayID,
                    title: "\(label) (\(pixelSize.width)×\(pixelSize.height))",
                    width: pixelSize.width,
                    height: pixelSize.height,
                    scDisplay: display
                )
            }

            DispatchQueue.main.async {
                completion(.success(displays))
            }
        }
    }

    func start(display: SCDisplay, preset: WiFiCastQualityPreset, includeAudio: Bool) {
        stop()

        let targetSize = Self.targetDimensions(for: display, preset: preset)
        currentWidth = targetSize.width
        currentHeight = targetSize.height
        currentFPS = preset.fps
        targetFPS = max(1, preset.fps)

        streamQueue.async { [weak self] in
            self?.lastPixelBuffer = nil
            self?.lastVideoRelPTS = .invalid
        }

        let hostName = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
        let hello = WiFiCastHelloPayload(
            protocolVersion: 1,
            hostName: hostName,
            displayName: hostName,
            width: targetSize.width,
            height: targetSize.height,
            fps: preset.fps,
            audioEnabled: includeAudio,
            audioSampleRate: WiFiCastConstants.audioSampleRate,
            audioChannels: WiFiCastConstants.audioChannels
        )
        helloPayloadData = (try? JSONEncoder().encode(hello)) ?? Data()

        ptsLock.lock()
        basePTS = nil
        ptsLock.unlock()

        streamQueue.async { [weak self] in
            self?.lastPixelBuffer = nil
            self?.lastVideoRelPTS = .invalid
        }

        latestSPS = []
        latestPPS = []

        encoder.onParameterSets = { [weak self] sps, pps in
            self?.handleParameterSets(sps: sps, pps: pps)
        }
        encoder.onEncodedFrame = { [weak self] frameData, timestampUs, isKeyframe in
            self?.broadcastVideoFrame(frameData, timestampUs: timestampUs, isKeyframe: isKeyframe)
        }

        do {
            try encoder.start(
                width: Int32(targetSize.width),
                height: Int32(targetSize.height),
                fps: preset.fps,
                bitrateBps: preset.bitrateMbps * 1_000_000
            )
        } catch {
            notifyError("인코더 시작 실패: \(error.localizedDescription)")
            return
        }

        do {
            try startListener(hostName: hostName, width: targetSize.width, height: targetSize.height, fps: preset.fps)
        } catch {
            encoder.stop()
            notifyError("네트워크 송신 시작 실패: \(error.localizedDescription)")
            return
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let config = SCStreamConfiguration()
        config.width = targetSize.width
        config.height = targetSize.height
        config.pixelFormat = kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(preset.fps))
        config.showsCursor = true
        config.queueDepth = 4
        config.capturesAudio = includeAudio
        config.excludesCurrentProcessAudio = true
        config.sampleRate = WiFiCastConstants.audioSampleRate
        config.channelCount = WiFiCastConstants.audioChannels

        let captureStream = SCStream(filter: filter, configuration: config, delegate: self)
        do {
            try captureStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: streamQueue)
            if includeAudio {
                try captureStream.addStreamOutput(self, type: .audio, sampleHandlerQueue: streamQueue)
            }
        } catch {
            stop()
            notifyError("화면/오디오 출력 구성 실패: \(error.localizedDescription)")
            return
        }

        stream = captureStream
        isRunning = true
        startStatsTimer()

        captureStream.startCapture { [weak self] error in
            guard let self else { return }
            if let error {
                self.stop()
                self.notifyError("화면 캡처 시작 실패 (화면 기록 권한을 확인하세요): \(error.localizedDescription)")
                return
            }
            DispatchQueue.main.async {
                let addrSuffix = self.boundAddressText.isEmpty ? "" : " · \(self.boundAddressText)"
                self.onStateChanged?(true, "Wi-Fi 공유 중 (\(targetSize.width)×\(targetSize.height) \(preset.fps)fps\(addrSuffix))")
            }
        }
    }

    func stop() {
        let wasRunning = isRunning
        isRunning = false

        stopStatsTimer()

        if let activeStream = stream {
            stream = nil
            activeStream.stopCapture { _ in }
        }

        encoder.stop()

        if let activeListener = listener {
            listener = nil
            activeListener.cancel()
        }

        clientsLock.lock()
        let activeClients = Array(clients.values)
        clients.removeAll()
        clientsLock.unlock()

        for client in activeClients {
            client.cancel()
        }

        ptsLock.lock()
        basePTS = nil
        ptsLock.unlock()

        streamQueue.async { [weak self] in
            self?.lastPixelBuffer = nil
            self?.lastVideoRelPTS = .invalid
        }

        if wasRunning {
            DispatchQueue.main.async { [weak self] in
                self?.onStateChanged?(false, "공유 중지됨")
                self?.onStatsUpdated?(WiFiSenderStats(connectedClients: 0, fps: 0, bitrateMbps: 0, width: 0, height: 0))
            }
        }
    }

    static func localIPv4Address() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var preferredAddress: String?
        var fallbackAddress: String?

        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let ptr = cursor {
            defer { cursor = ptr.pointee.ifa_next }
            let flags = Int32(ptr.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 else { continue }
            guard let addr = ptr.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }

            var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let result = getnameinfo(
                addr,
                socklen_t(addr.pointee.sa_len),
                &hostBuffer,
                socklen_t(hostBuffer.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            guard result == 0 else { continue }
            let ip = String(cString: hostBuffer)
            guard !ip.hasPrefix("169.254.") else { continue }

            let name = String(cString: ptr.pointee.ifa_name)
            if name == "en0" || name == "en1" {
                preferredAddress = ip
                break
            } else if fallbackAddress == nil {
                fallbackAddress = ip
            }
        }
        return preferredAddress ?? fallbackAddress
    }

    private func startListener(hostName: String, width: Int, height: Int, fps: Int) throws {
        let tcpOptions = NWProtocolTCP.Options()
        tcpOptions.noDelay = true
        let parameters = NWParameters(tls: nil, tcp: tcpOptions)
        parameters.includePeerToPeer = false

        let preferredPort = NWEndpoint.Port(rawValue: WiFiCastConstants.defaultPort)
        let newListener: NWListener
        if let preferredPort, let fixedListener = try? NWListener(using: parameters, on: preferredPort) {
            newListener = fixedListener
        } else {
            newListener = try NWListener(using: parameters)
        }

        let localIP = Self.localIPv4Address()
        let initialPort = newListener.port?.rawValue ?? WiFiCastConstants.defaultPort
        if let localIP {
            boundAddressText = "\(localIP):\(initialPort)"
        } else {
            boundAddressText = ":\(initialPort)"
        }

        var txtDict: [String: String] = [
            "host": hostName,
            "res": "\(width)x\(height)",
            "fps": "\(fps)",
            "ver": "1",
            "port": "\(initialPort)"
        ]
        if let localIP {
            txtDict["ip"] = localIP
        }
        newListener.service = NWListener.Service(
            name: hostName,
            type: WiFiCastConstants.serviceType,
            txtRecord: NWTXTRecord(txtDict)
        )

        newListener.stateUpdateHandler = { [weak self, weak newListener] state in
            guard let self else { return }
            switch state {
            case .ready:
                let actualPort = newListener?.port?.rawValue ?? initialPort
                if actualPort != initialPort {
                    var updatedDict = txtDict
                    updatedDict["port"] = "\(actualPort)"
                    newListener?.service = NWListener.Service(
                        name: hostName,
                        type: WiFiCastConstants.serviceType,
                        txtRecord: NWTXTRecord(updatedDict)
                    )
                }
                if let localIP {
                    self.boundAddressText = "\(localIP):\(actualPort)"
                } else {
                    self.boundAddressText = ":\(actualPort)"
                }
                DispatchQueue.main.async {
                    if self.isRunning {
                        self.onStateChanged?(true, "Wi-Fi 공유 중 (\(self.currentWidth)×\(self.currentHeight) \(self.currentFPS)fps · \(self.boundAddressText))")
                    }
                }
            case .failed(let error):
                self.stop()
                self.notifyError("송신 리스너 오류: \(error.localizedDescription)")
            default:
                break
            }
        }

        newListener.newConnectionHandler = { [weak self] connection in
            self?.acceptClient(connection)
        }

        listener = newListener
        newListener.start(queue: networkQueue)
    }

    private func acceptClient(_ connection: NWConnection) {
        let session = ClientSession(connection: connection)
        let identifier = ObjectIdentifier(session)

        clientsLock.lock()
        clients[identifier] = session
        clientsLock.unlock()

        session.onReady = { [weak self, weak session] in
            guard let self, let session else { return }
            self.sendInitialHandshake(to: session)
            self.requestImmediateKeyframe()
        }
        session.onKeyframeRequested = { [weak self] in
            self?.requestImmediateKeyframe()
        }
        session.onCongestionKeyframeNeeded = { [weak self] in
            self?.encoder.forceNextKeyframe()
        }
        session.onClosed = { [weak self] in
            guard let self else { return }
            self.clientsLock.lock()
            self.clients.removeValue(forKey: identifier)
            self.clientsLock.unlock()
        }

        session.start(queue: networkQueue)
    }

    private func sendInitialHandshake(to client: ClientSession) {
        if !helloPayloadData.isEmpty {
            let helloPacket = WiFiCastPacketHeader.encodePacket(
                type: .hello,
                timestampUs: 0,
                payload: helloPayloadData
            )
            client.sendControlPacket(helloPacket)
        }

        clientsLock.lock()
        let sps = latestSPS
        let pps = latestPPS
        clientsLock.unlock()

        if !sps.isEmpty && !pps.isEmpty {
            let configData = WiFiCastParameterSets.encode(sps: sps, pps: pps)
            let configPacket = WiFiCastPacketHeader.encodePacket(
                type: .videoConfig,
                timestampUs: 0,
                payload: configData
            )
            client.sendControlPacket(configPacket)
        }
    }

    private func requestImmediateKeyframe() {
        encoder.forceNextKeyframe()
        streamQueue.async { [weak self] in
            guard let self, self.isRunning, let pixelBuffer = self.lastPixelBuffer else { return }
            let nextPTS: CMTime
            if CMTIME_IS_VALID(self.lastVideoRelPTS) {
                nextPTS = CMTimeAdd(self.lastVideoRelPTS, CMTime(value: 1, timescale: 1000))
            } else {
                nextPTS = .zero
            }
            self.lastVideoRelPTS = nextPTS
            let duration = CMTime(value: 1, timescale: CMTimeScale(max(1, self.targetFPS)))
            self.encoder.encode(pixelBuffer: pixelBuffer, presentationTimeStamp: nextPTS, duration: duration)
        }
    }

    private func handleParameterSets(sps: [Data], pps: [Data]) {
        clientsLock.lock()
        latestSPS = sps
        latestPPS = pps
        let activeClients = Array(clients.values)
        clientsLock.unlock()

        guard !activeClients.isEmpty else { return }
        let configData = WiFiCastParameterSets.encode(sps: sps, pps: pps)
        let packet = WiFiCastPacketHeader.encodePacket(type: .videoConfig, timestampUs: 0, payload: configData)
        for client in activeClients {
            client.sendControlPacket(packet)
        }
    }

    private func broadcastVideoFrame(_ frameData: Data, timestampUs: Int64, isKeyframe: Bool) {
        guard isRunning else { return }

        statsLock.lock()
        frameCounter += 1
        byteCounter += frameData.count
        statsLock.unlock()

        clientsLock.lock()
        let activeClients = Array(clients.values)
        clientsLock.unlock()

        guard !activeClients.isEmpty else { return }
        let flags: UInt16 = isKeyframe ? 0x0001 : 0x0000
        let packet = WiFiCastPacketHeader.encodePacket(
            type: .videoFrame,
            flags: flags,
            timestampUs: timestampUs,
            payload: frameData
        )
        for client in activeClients {
            client.sendVideoPacket(packet, isKeyframe: isKeyframe)
        }
    }

    private func broadcastAudioPCM(_ pcmData: Data, timestampUs: Int64) {
        guard isRunning, !pcmData.isEmpty else { return }

        statsLock.lock()
        byteCounter += pcmData.count
        statsLock.unlock()

        clientsLock.lock()
        let activeClients = Array(clients.values)
        clientsLock.unlock()

        guard !activeClients.isEmpty else { return }
        let packet = WiFiCastPacketHeader.encodePacket(
            type: .audioFrame,
            timestampUs: timestampUs,
            payload: pcmData
        )
        for client in activeClients {
            client.sendControlPacket(packet)
        }
    }

    private func relativeTimestamp(for sampleBuffer: CMSampleBuffer) -> CMTime {
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        guard CMTIME_IS_VALID(pts) else { return .zero }

        ptsLock.lock()
        if basePTS == nil {
            basePTS = pts
        }
        let origin = basePTS ?? pts
        ptsLock.unlock()

        let delta = CMTimeSubtract(pts, origin)
        return delta.seconds >= 0 ? delta : .zero
    }

    // MARK: - SCStreamOutput

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard isRunning, CMSampleBufferDataIsReady(sampleBuffer) else { return }

        switch type {
        case .screen:
            if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false),
               CFArrayGetCount(attachments) > 0,
               let rawDict = CFArrayGetValueAtIndex(attachments, 0) {
                let dict = unsafeBitCast(rawDict, to: CFDictionary.self)
                let statusKey = Unmanaged.passUnretained(SCStreamFrameInfo.status.rawValue as CFString).toOpaque()
                if let rawStatus = CFDictionaryGetValue(dict, statusKey) {
                    let statusNumber = unsafeBitCast(rawStatus, to: NSNumber.self)
                    if let status = SCFrameStatus(rawValue: statusNumber.intValue), status != .complete {
                        return
                    }
                }
            }

            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
                return
            }

            let rawRelPTS = relativeTimestamp(for: sampleBuffer)
            let encodePTS: CMTime
            if CMTIME_IS_VALID(lastVideoRelPTS) && CMTimeCompare(rawRelPTS, lastVideoRelPTS) <= 0 {
                encodePTS = CMTimeAdd(lastVideoRelPTS, CMTime(value: 1, timescale: 1000))
            } else {
                encodePTS = rawRelPTS
            }
            lastVideoRelPTS = encodePTS
            lastPixelBuffer = pixelBuffer

            let duration = CMSampleBufferGetDuration(sampleBuffer)
            encoder.encode(pixelBuffer: pixelBuffer, presentationTimeStamp: encodePTS, duration: duration)

        case .audio:
            guard let pcmData = Self.convertToInterleavedInt16PCM(sampleBuffer) else { return }
            let relPTS = relativeTimestamp(for: sampleBuffer)
            let timestampUs = Int64((CMTimeGetSeconds(relPTS) * 1_000_000.0).rounded())
            broadcastAudioPCM(pcmData, timestampUs: max(0, timestampUs))

        default:
            break
        }
    }

    // MARK: - SCStreamDelegate

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        stop()
        notifyError("화면 공유가 중단되었습니다: \(error.localizedDescription)")
    }

    // MARK: - Stats & Helpers

    private func startStatsTimer() {
        stopStatsTimer()
        var tickCount = 0
        let timer = DispatchSource.makeTimerSource(queue: networkQueue)
        timer.schedule(deadline: .now() + 1.0, repeating: 1.0)
        timer.setEventHandler { [weak self] in
            guard let self, self.isRunning else { return }
            tickCount += 1

            let now = CFAbsoluteTimeGetCurrent()
            let shouldPing = (tickCount % 3 == 0)
            let pingPacket = shouldPing ? WiFiCastPacketHeader.encodePacket(type: .ping, timestampUs: Int64(now * 1_000_000)) : nil

            self.clientsLock.lock()
            let activeClients = Array(self.clients.values)
            let clientCount = activeClients.count
            self.clientsLock.unlock()

            for client in activeClients {
                if client.isTimedOut(now: now, timeout: 12.0) {
                    client.cancel()
                } else if let pingPacket {
                    client.sendControlPacket(pingPacket)
                }
            }

            self.statsLock.lock()
            let frames = self.frameCounter
            let bytes = self.byteCounter
            self.frameCounter = 0
            self.byteCounter = 0
            self.statsLock.unlock()

            let stats = WiFiSenderStats(
                connectedClients: clientCount,
                fps: Double(frames),
                bitrateMbps: (Double(bytes) * 8.0) / 1_000_000.0,
                width: self.currentWidth,
                height: self.currentHeight
            )
            DispatchQueue.main.async {
                self.onStatsUpdated?(stats)
            }
        }
        statsTimer = timer
        timer.resume()
    }

    private func stopStatsTimer() {
        statsTimer?.cancel()
        statsTimer = nil
        statsLock.lock()
        frameCounter = 0
        byteCounter = 0
        statsLock.unlock()
    }

    private func notifyError(_ message: String) {
        DispatchQueue.main.async { [weak self] in
            self?.onStateChanged?(false, "오류 발생")
            self?.onError?(message)
        }
    }

    private static func nativePixelSize(for display: SCDisplay) -> (width: Int, height: Int) {
        if let mode = CGDisplayCopyDisplayMode(display.displayID) {
            return (max(2, mode.pixelWidth), max(2, mode.pixelHeight))
        }
        return (max(2, display.width), max(2, display.height))
    }

    private static func targetDimensions(for display: SCDisplay, preset: WiFiCastQualityPreset) -> (width: Int, height: Int) {
        let native = nativePixelSize(for: display)
        let capW = preset.maxWidth > 0 ? preset.maxWidth : 3840
        let capH = preset.maxHeight > 0 ? preset.maxHeight : 2160

        let scale = min(1.0, min(Double(capW) / Double(native.width), Double(capH) / Double(native.height)))
        let rawW = max(2, Int((Double(native.width) * scale).rounded()))
        let rawH = max(2, Int((Double(native.height) * scale).rounded()))
        return (rawW & ~1, rawH & ~1)
    }

    private static func convertToInterleavedInt16PCM(_ sampleBuffer: CMSampleBuffer) -> Data? {
        guard let formatDesc = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(formatDesc) else {
            return nil
        }

        let asbd = asbdPtr.pointee
        let frameCount = CMSampleBufferGetNumSamples(sampleBuffer)
        guard frameCount > 0 else { return nil }

        let isFloat = (asbd.mFormatFlags & kAudioFormatFlagIsFloat) != 0
        let isNonInterleaved = (asbd.mFormatFlags & kAudioFormatFlagIsNonInterleaved) != 0
        let channels = max(1, Int(asbd.mChannelsPerFrame))

        var blockBuffer: CMBlockBuffer?
        let maxBuffers = isNonInterleaved ? channels : 1
        let listSize = MemoryLayout<AudioBufferList>.size + max(0, maxBuffers - 1) * MemoryLayout<AudioBuffer>.size
        let rawListPtr = UnsafeMutableRawPointer.allocate(
            byteCount: listSize,
            alignment: MemoryLayout<AudioBufferList>.alignment
        )
        defer { rawListPtr.deallocate() }

        let audioBufferListPtr = rawListPtr.bindMemory(to: AudioBufferList.self, capacity: 1)
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: audioBufferListPtr,
            bufferListSize: listSize,
            blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr else { return nil }

        let buffers = UnsafeMutableAudioBufferListPointer(audioBufferListPtr)
        let outputChannels = WiFiCastConstants.audioChannels
        var output = Data(count: frameCount * outputChannels * MemoryLayout<Int16>.size)

        output.withUnsafeMutableBytes { outRaw in
            guard let outSamples = outRaw.bindMemory(to: Int16.self).baseAddress else { return }

            if isFloat && asbd.mBitsPerChannel == 32 {
                if isNonInterleaved && buffers.count >= 1 {
                    let leftPtr = buffers[0].mData?.assumingMemoryBound(to: Float.self)
                    let rightPtr = (buffers.count >= 2 ? buffers[1].mData : buffers[0].mData)?.assumingMemoryBound(to: Float.self)
                    let leftCount = Int(buffers[0].mDataByteSize) / MemoryLayout<Float>.size
                    let count = min(frameCount, leftCount)
                    for i in 0..<count {
                        let l = clampToInt16(leftPtr?[i] ?? 0)
                        let r = clampToInt16(rightPtr?[i] ?? 0)
                        outSamples[i * 2] = l
                        outSamples[i * 2 + 1] = r
                    }
                } else if let dataPtr = buffers.first?.mData?.assumingMemoryBound(to: Float.self) {
                    let sampleCount = Int(buffers[0].mDataByteSize) / MemoryLayout<Float>.size
                    let count = min(frameCount, sampleCount / channels)
                    for i in 0..<count {
                        let l = clampToInt16(dataPtr[i * channels])
                        let r = channels > 1 ? clampToInt16(dataPtr[i * channels + 1]) : l
                        outSamples[i * 2] = l
                        outSamples[i * 2 + 1] = r
                    }
                }
            } else if !isFloat && asbd.mBitsPerChannel == 16 {
                if isNonInterleaved && buffers.count >= 1 {
                    let leftPtr = buffers[0].mData?.assumingMemoryBound(to: Int16.self)
                    let rightPtr = (buffers.count >= 2 ? buffers[1].mData : buffers[0].mData)?.assumingMemoryBound(to: Int16.self)
                    let count = min(frameCount, Int(buffers[0].mDataByteSize) / MemoryLayout<Int16>.size)
                    for i in 0..<count {
                        outSamples[i * 2] = leftPtr?[i] ?? 0
                        outSamples[i * 2 + 1] = rightPtr?[i] ?? 0
                    }
                } else if let dataPtr = buffers.first?.mData?.assumingMemoryBound(to: Int16.self) {
                    let sampleCount = Int(buffers[0].mDataByteSize) / MemoryLayout<Int16>.size
                    let count = min(frameCount, sampleCount / channels)
                    for i in 0..<count {
                        let l = dataPtr[i * channels]
                        let r = channels > 1 ? dataPtr[i * channels + 1] : l
                        outSamples[i * 2] = l
                        outSamples[i * 2 + 1] = r
                    }
                }
            }
        }

        return output
    }

    private static func clampToInt16(_ value: Float) -> Int16 {
        let clamped = max(-1.0, min(1.0, value))
        return Int16((clamped * 32767.0).rounded())
    }
}

private final class ClientSession {
    var onReady: (() -> Void)?
    var onKeyframeRequested: (() -> Void)?
    var onCongestionKeyframeNeeded: (() -> Void)?
    var onClosed: (() -> Void)?

    private let connection: NWConnection
    private let sendQueue = DispatchQueue(label: "ieum.wifi-client-send")
    private let stateLock = NSLock()
    private var isClosed = false
    private var isReady = false
    private var pendingVideoFrames = 0
    private var dropUntilNextKeyframe = false
    private var lastCongestionRequestTime: CFAbsoluteTime = 0
    private var lastActivityTime: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()
    private var readBuffer = Data()

    init(connection: NWConnection) {
        self.connection = connection
    }

    func start(queue: DispatchQueue) {
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.stateLock.lock()
                self.isReady = true
                self.lastActivityTime = CFAbsoluteTimeGetCurrent()
                self.stateLock.unlock()
                self.onReady?()
                self.receiveLoop()
            case .failed, .cancelled:
                self.close()
            default:
                break
            }
        }
        connection.start(queue: queue)
    }

    func sendControlPacket(_ data: Data) {
        sendQueue.async { [weak self] in
            guard let self else { return }
            self.stateLock.lock()
            let active = self.isReady && !self.isClosed
            self.stateLock.unlock()
            guard active else { return }

            self.connection.send(content: data, completion: .contentProcessed { [weak self] error in
                if error != nil {
                    self?.close()
                }
            })
        }
    }

    func sendVideoPacket(_ data: Data, isKeyframe: Bool) {
        sendQueue.async { [weak self] in
            guard let self else { return }

            var shouldRequestKeyframe = false
            self.stateLock.lock()
            guard self.isReady && !self.isClosed else {
                self.stateLock.unlock()
                return
            }

            if isKeyframe {
                self.dropUntilNextKeyframe = false
            } else {
                if self.dropUntilNextKeyframe {
                    self.stateLock.unlock()
                    return
                }
                if self.pendingVideoFrames >= 12 {
                    self.dropUntilNextKeyframe = true
                    let now = CFAbsoluteTimeGetCurrent()
                    if now - self.lastCongestionRequestTime >= 0.5 {
                        self.lastCongestionRequestTime = now
                        shouldRequestKeyframe = true
                    }
                    self.stateLock.unlock()
                    if shouldRequestKeyframe {
                        self.onCongestionKeyframeNeeded?()
                    }
                    return
                }
            }

            self.pendingVideoFrames += 1
            self.stateLock.unlock()

            self.connection.send(content: data, completion: .contentProcessed { [weak self] error in
                guard let self else { return }
                self.stateLock.lock()
                self.pendingVideoFrames = max(0, self.pendingVideoFrames - 1)
                self.stateLock.unlock()

                if error != nil {
                    self.close()
                }
            })
        }
    }

    func isTimedOut(now: CFAbsoluteTime, timeout: TimeInterval) -> Bool {
        stateLock.lock()
        let ready = isReady
        let closed = isClosed
        let elapsed = now - lastActivityTime
        stateLock.unlock()
        return ready && !closed && elapsed >= timeout
    }

    func cancel() {
        close()
    }

    private func receiveLoop() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                self.readBuffer.append(data)
                if !self.drainPackets() {
                    self.close()
                    return
                }
            }
            if error != nil || isComplete {
                self.close()
                return
            }
            self.receiveLoop()
        }
    }

    private func drainPackets() -> Bool {
        while readBuffer.count >= WiFiCastConstants.headerSize {
            let headerData = readBuffer.prefix(WiFiCastConstants.headerSize)
            guard let header = WiFiCastPacketHeader.decodeHeader(from: Data(headerData)) else {
                return false
            }
            let totalSize = WiFiCastConstants.headerSize + Int(header.payloadLength)
            guard readBuffer.count >= totalSize else {
                return true
            }
            let payloadStart = readBuffer.startIndex + WiFiCastConstants.headerSize
            let payloadEnd = readBuffer.startIndex + totalSize
            let payload = header.payloadLength > 0 ? readBuffer.subdata(in: payloadStart..<payloadEnd) : Data()
            readBuffer.removeFirst(totalSize)
            handleControlPacket(type: header.type, timestampUs: header.timestampUs, payload: payload)
        }
        return true
    }

    private func handleControlPacket(type: WiFiCastPacketType, timestampUs: Int64, payload: Data) {
        stateLock.lock()
        lastActivityTime = CFAbsoluteTimeGetCurrent()
        stateLock.unlock()

        switch type {
        case .keyframeRequest:
            onKeyframeRequested?()
        case .ping:
            let pong = WiFiCastPacketHeader.encodePacket(type: .pong, timestampUs: timestampUs)
            sendControlPacket(pong)
        case .pong:
            break
        case .inputEvent:
            // 2단계(키보드/마우스 원격 제어)용 예약 패킷
            break
        default:
            break
        }
    }

    private func close() {
        stateLock.lock()
        guard !isClosed else {
            stateLock.unlock()
            return
        }
        isClosed = true
        isReady = false
        stateLock.unlock()

        connection.stateUpdateHandler = nil
        connection.cancel()
        onClosed?()
    }
}
