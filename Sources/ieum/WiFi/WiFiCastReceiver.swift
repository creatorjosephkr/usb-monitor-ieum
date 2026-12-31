import CoreMedia
import CoreVideo
import Foundation
import Network
import VideoToolbox

final class WiFiCastReceiver {
    var onStateChanged: ((String) -> Void)?
    var onMetadataReceived: ((WiFiCastHelloPayload) -> Void)?
    var onFirstFrameReceived: ((Int32, Int32) -> Void)?
    var onVideoFrame: ((CVPixelBuffer, Int64) -> Void)?
    var onAudioData: ((Data, Int64) -> Void)?
    var onDisconnected: ((String?) -> Void)?

    private let receiveQueue = DispatchQueue(label: "ieum.wifi-receiver")
    private let decoderLock = NSLock()

    private var connection: NWConnection?
    private var formatDescription: CMVideoFormatDescription?
    private var decompressionSession: VTDecompressionSession?
    private var awaitingKeyframe = true
    private var didDeliverFirstFrame = false
    private var isClosed = false
    private var readBuffer = Data()
    private var lastKeyframeRequestTime: CFAbsoluteTime = 0
    private var activePeer: WiFiCastPeer?
    private var didFallbackToBonjour = false

    deinit {
        disconnect()
    }

    func connect(to peer: WiFiCastPeer) {
        disconnect()

        activePeer = peer
        didFallbackToBonjour = false
        isClosed = false
        awaitingKeyframe = true
        didDeliverFirstFrame = false
        lastKeyframeRequestTime = 0
        readBuffer.removeAll(keepingCapacity: false)

        if let ip = peer.ipAddress,
           let portNum = peer.port,
           let nwPort = NWEndpoint.Port(rawValue: portNum) {
            startConnection(to: .hostPort(host: NWEndpoint.Host(ip), port: nwPort), peer: peer)
        } else {
            didFallbackToBonjour = true
            startConnection(to: peer.endpoint, peer: peer)
        }
    }

    private func startConnection(to targetEndpoint: NWEndpoint, peer: WiFiCastPeer) {
        let tcpOptions = NWProtocolTCP.Options()
        tcpOptions.noDelay = true
        let parameters = NWParameters(tls: nil, tcp: tcpOptions)
        parameters.includePeerToPeer = false

        let newConnection = NWConnection(to: targetEndpoint, using: parameters)
        connection = newConnection

        DispatchQueue.main.async { [weak self] in
            self?.onStateChanged?("\(peer.name) 연결 중...")
        }

        newConnection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                DispatchQueue.main.async {
                    self.onStateChanged?("\(peer.name) 연결됨 · 영상 대기 중...")
                }
                self.sendKeyframeRequest()
                self.receiveLoop()
            case .waiting(let error):
                DispatchQueue.main.async {
                    self.onStateChanged?("\(peer.name) 연결 대기: \(error.localizedDescription)")
                }
            case .failed(let error):
                if !self.didFallbackToBonjour, !self.isClosed, let activePeer = self.activePeer {
                    self.didFallbackToBonjour = true
                    self.connection?.stateUpdateHandler = nil
                    self.connection?.cancel()
                    self.connection = nil
                    self.readBuffer.removeAll(keepingCapacity: false)
                    self.startConnection(to: activePeer.endpoint, peer: activePeer)
                } else {
                    self.handleDisconnect(reason: "Wi-Fi 연결 오류: \(error.localizedDescription)")
                }
            case .cancelled:
                break
            default:
                break
            }
        }

        newConnection.start(queue: receiveQueue)
    }

    func disconnect() {
        isClosed = true

        if let activeConnection = connection {
            connection = nil
            activeConnection.stateUpdateHandler = nil
            activeConnection.cancel()
        }

        teardownDecoder()
    }

    func sendKeyframeRequest() {
        guard !isClosed, let connection else { return }
        let now = CFAbsoluteTimeGetCurrent()
        decoderLock.lock()
        let elapsed = now - lastKeyframeRequestTime
        guard elapsed >= 0.5 else {
            decoderLock.unlock()
            return
        }
        lastKeyframeRequestTime = now
        decoderLock.unlock()

        let packet = WiFiCastPacketHeader.encodePacket(type: .keyframeRequest)
        connection.send(content: packet, completion: .contentProcessed { _ in })
    }

    private func receiveLoop() {
        guard !isClosed, let connection else { return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 262_144) { [weak self] data, _, isComplete, error in
            guard let self, !self.isClosed else { return }

            if let data, !data.isEmpty {
                self.readBuffer.append(data)
                if !self.drainPackets() {
                    self.handleDisconnect(reason: "잘못된 Wi-Fi 스트림 헤더")
                    return
                }
            }

            if let error {
                self.handleDisconnect(reason: "수신 오류: \(error.localizedDescription)")
                return
            }
            if isComplete {
                self.handleDisconnect(reason: "송신 Mac과 연결이 종료되었습니다.")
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
            handlePacket(header: header, payload: payload)
        }
        return true
    }

    private func handlePacket(header: WiFiCastPacketHeader, payload: Data) {
        switch header.type {
        case .hello:
            if let hello = try? JSONDecoder().decode(WiFiCastHelloPayload.self, from: payload) {
                DispatchQueue.main.async { [weak self] in
                    self?.onMetadataReceived?(hello)
                }
            }

        case .videoConfig:
            guard let parameterSets = WiFiCastParameterSets.decode(from: payload) else { return }
            configureDecoder(sps: parameterSets.sps, pps: parameterSets.pps)

        case .videoFrame:
            decodeVideoFrame(payload: payload, timestampUs: header.timestampUs, isKeyframe: header.isKeyframe)

        case .audioFrame:
            onAudioData?(payload, header.timestampUs)

        case .ping:
            let pong = WiFiCastPacketHeader.encodePacket(type: .pong, timestampUs: header.timestampUs)
            connection?.send(content: pong, completion: .contentProcessed { _ in })

        default:
            break
        }
    }

    private func configureDecoder(sps: [Data], pps: [Data]) {
        let allParameterSets = sps + pps
        var pointers: [UnsafePointer<UInt8>] = []
        var sizes: [Int] = []
        pointers.reserveCapacity(allParameterSets.count)
        sizes.reserveCapacity(allParameterSets.count)

        for data in allParameterSets {
            let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: data.count)
            data.copyBytes(to: buffer, count: data.count)
            pointers.append(UnsafePointer(buffer))
            sizes.append(data.count)
        }
        defer {
            for pointer in pointers {
                UnsafeMutablePointer(mutating: pointer).deallocate()
            }
        }

        var newFormatDesc: CMVideoFormatDescription?
        let fmtStatus = pointers.withUnsafeBufferPointer { ptrBuf in
            sizes.withUnsafeBufferPointer { sizeBuf in
                CMVideoFormatDescriptionCreateFromH264ParameterSets(
                    allocator: kCFAllocatorDefault,
                    parameterSetCount: allParameterSets.count,
                    parameterSetPointers: ptrBuf.baseAddress!,
                    parameterSetSizes: sizeBuf.baseAddress!,
                    nalUnitHeaderLength: 4,
                    formatDescriptionOut: &newFormatDesc
                )
            }
        }

        guard fmtStatus == noErr, let createdFormatDesc = newFormatDesc else {
            return
        }

        decoderLock.lock()
        if let existingSession = decompressionSession {
            if formatDescription != nil,
               VTDecompressionSessionCanAcceptFormatDescription(existingSession, formatDescription: createdFormatDesc) {
                formatDescription = createdFormatDesc
                decoderLock.unlock()
                return
            }
            VTDecompressionSessionWaitForAsynchronousFrames(existingSession)
            VTDecompressionSessionInvalidate(existingSession)
            decompressionSession = nil
        }

        let destinationAttributes: [CFString: Any] = [
            kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary,
            kCVPixelBufferMetalCompatibilityKey: kCFBooleanTrue as Any
        ]
        var callbackRecord = VTDecompressionOutputCallbackRecord(
            decompressionOutputCallback: Self.decompressionOutputCallback,
            decompressionOutputRefCon: Unmanaged.passUnretained(self).toOpaque()
        )
        let decoderSpecification: [CFString: Any] = [
            kVTVideoDecoderSpecification_EnableHardwareAcceleratedVideoDecoder: kCFBooleanTrue as Any
        ]
        var newSession: VTDecompressionSession?
        let sessionStatus = VTDecompressionSessionCreate(
            allocator: kCFAllocatorDefault,
            formatDescription: createdFormatDesc,
            decoderSpecification: decoderSpecification as CFDictionary,
            imageBufferAttributes: destinationAttributes as CFDictionary,
            outputCallback: &callbackRecord,
            decompressionSessionOut: &newSession
        )

        if sessionStatus == noErr, let newSession {
            VTSessionSetProperty(newSession, key: kVTDecompressionPropertyKey_RealTime, value: kCFBooleanTrue)
            formatDescription = createdFormatDesc
            decompressionSession = newSession
            awaitingKeyframe = true
        }
        decoderLock.unlock()
    }

    private func decodeVideoFrame(payload: Data, timestampUs: Int64, isKeyframe: Bool) {
        decoderLock.lock()
        guard let session = decompressionSession, let formatDesc = formatDescription else {
            decoderLock.unlock()
            return
        }
        if awaitingKeyframe {
            if isKeyframe {
                awaitingKeyframe = false
            } else {
                decoderLock.unlock()
                return
            }
        }
        decoderLock.unlock()

        var blockBuffer: CMBlockBuffer?
        let allocStatus = CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: payload.count,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: payload.count,
            flags: 0,
            blockBufferOut: &blockBuffer
        )
        guard allocStatus == kCMBlockBufferNoErr, let blockBuffer else { return }

        let copyStatus = payload.withUnsafeBytes { rawBytes -> OSStatus in
            guard let baseAddress = rawBytes.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(
                with: baseAddress,
                blockBuffer: blockBuffer,
                offsetIntoDestination: 0,
                dataLength: payload.count
            )
        }
        guard copyStatus == kCMBlockBufferNoErr else { return }

        var sampleBuffer: CMSampleBuffer?
        var sampleSize = payload.count
        var timingInfo = CMSampleTimingInfo(
            duration: .invalid,
            presentationTimeStamp: CMTime(value: timestampUs, timescale: 1_000_000),
            decodeTimeStamp: .invalid
        )
        let createStatus = CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: formatDesc,
            sampleCount: 1,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timingInfo,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &sampleSize,
            sampleBufferOut: &sampleBuffer
        )
        guard createStatus == noErr, let sampleBuffer else { return }

        var infoFlags = VTDecodeInfoFlags()
        let decodeStatus = VTDecompressionSessionDecodeFrame(
            session,
            sampleBuffer: sampleBuffer,
            flags: [],
            frameRefcon: UnsafeMutableRawPointer(bitPattern: Int(timestampUs)),
            infoFlagsOut: &infoFlags
        )

        if decodeStatus != noErr {
            decoderLock.lock()
            awaitingKeyframe = true
            decoderLock.unlock()
            sendKeyframeRequest()
        }
    }

    private func teardownDecoder() {
        decoderLock.lock()
        let activeSession = decompressionSession
        decompressionSession = nil
        formatDescription = nil
        awaitingKeyframe = true
        decoderLock.unlock()

        if let activeSession {
            VTDecompressionSessionWaitForAsynchronousFrames(activeSession)
            VTDecompressionSessionInvalidate(activeSession)
        }
    }

    private func handleDisconnect(reason: String?) {
        guard !isClosed else { return }
        disconnect()
        DispatchQueue.main.async { [weak self] in
            self?.onDisconnected?(reason)
        }
    }

    private static let decompressionOutputCallback: VTDecompressionOutputCallback = { refcon, sourceFrameRefcon, status, _, imageBuffer, pts, _ in
        guard let refcon else { return }
        let receiver = Unmanaged<WiFiCastReceiver>.fromOpaque(refcon).takeUnretainedValue()
        guard status == noErr, let imageBuffer else {
            receiver.decoderLock.lock()
            receiver.awaitingKeyframe = true
            receiver.decoderLock.unlock()
            receiver.sendKeyframeRequest()
            return
        }

        if !receiver.didDeliverFirstFrame {
            receiver.didDeliverFirstFrame = true
            let w = Int32(CVPixelBufferGetWidth(imageBuffer))
            let h = Int32(CVPixelBufferGetHeight(imageBuffer))
            DispatchQueue.main.async {
                receiver.onFirstFrameReceived?(w, h)
            }
        }

        let timestampUs: Int64
        if CMTIME_IS_VALID(pts) {
            timestampUs = Int64((CMTimeGetSeconds(pts) * 1_000_000.0).rounded())
        } else {
            timestampUs = Int64(bitPattern: UInt64(UInt(bitPattern: sourceFrameRefcon)))
        }
        receiver.onVideoFrame?(imageBuffer, max(0, timestampUs))
    }
}
