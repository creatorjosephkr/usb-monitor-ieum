import Foundation
import Network

enum WiFiCastConstants {
    static let serviceType = "_ieum-cast._tcp"
    static let defaultPort: UInt16 = 52525
    static let magic: UInt32 = 0x4945554D // "IEUM"
    static let headerSize = 20
    static let maxPayloadSize: UInt32 = 16 * 1024 * 1024
    static let audioSampleRate: Int = 48_000
    static let audioChannels: Int = 2
}

enum WiFiCastPacketType: UInt8 {
    case hello = 1
    case videoConfig = 2
    case videoFrame = 3
    case audioFrame = 4
    case keyframeRequest = 5
    case inputEvent = 6 // 2단계(키보드/마우스 원격 제어)용 예약
    case ping = 7
    case pong = 8
}

struct WiFiCastPacketHeader {
    let magic: UInt32
    let type: WiFiCastPacketType
    let reserved: UInt8
    let flags: UInt16
    let timestampUs: Int64
    let payloadLength: UInt32

    var isKeyframe: Bool {
        (flags & 0x0001) != 0
    }

    static func encodePacket(
        type: WiFiCastPacketType,
        flags: UInt16 = 0,
        timestampUs: Int64 = 0,
        payload: Data = Data()
    ) -> Data {
        var packet = Data(capacity: WiFiCastConstants.headerSize + payload.count)
        appendBigEndian(WiFiCastConstants.magic, to: &packet)
        packet.append(type.rawValue)
        packet.append(0)
        appendBigEndian(flags, to: &packet)
        appendBigEndian(UInt64(bitPattern: timestampUs), to: &packet)
        appendBigEndian(UInt32(payload.count), to: &packet)
        packet.append(payload)
        return packet
    }

    static func decodeHeader(from data: Data) -> WiFiCastPacketHeader? {
        guard data.count == WiFiCastConstants.headerSize else {
            return nil
        }

        let magic: UInt32 = readBigEndian(from: data, offset: 0)
        guard magic == WiFiCastConstants.magic,
              let type = WiFiCastPacketType(rawValue: data[data.startIndex + 4]) else {
            return nil
        }

        let reserved = data[data.startIndex + 5]
        let flags: UInt16 = readBigEndian(from: data, offset: 6)
        let rawTimestamp: UInt64 = readBigEndian(from: data, offset: 8)
        let payloadLength: UInt32 = readBigEndian(from: data, offset: 16)
        guard payloadLength <= WiFiCastConstants.maxPayloadSize else {
            return nil
        }

        return WiFiCastPacketHeader(
            magic: magic,
            type: type,
            reserved: reserved,
            flags: flags,
            timestampUs: Int64(bitPattern: rawTimestamp),
            payloadLength: payloadLength
        )
    }

    private static func appendBigEndian<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var bigEndian = value.bigEndian
        withUnsafeBytes(of: &bigEndian) { bytes in
            data.append(contentsOf: bytes)
        }
    }

    private static func readBigEndian<T: FixedWidthInteger>(from data: Data, offset: Int) -> T {
        let start = data.startIndex + offset
        let size = MemoryLayout<T>.size
        var value: T = 0
        _ = withUnsafeMutableBytes(of: &value) { dest in
            data.copyBytes(to: dest, from: start..<(start + size))
        }
        return T(bigEndian: value)
    }
}

struct WiFiCastHelloPayload: Codable {
    let protocolVersion: Int
    let hostName: String
    let displayName: String
    let width: Int
    let height: Int
    let fps: Int
    let audioEnabled: Bool
    let audioSampleRate: Int
    let audioChannels: Int
}

enum WiFiCastParameterSets {
    static func encode(sps: [Data], pps: [Data]) -> Data {
        var data = Data()
        appendList(sps, to: &data)
        appendList(pps, to: &data)
        return data
    }

    static func decode(from data: Data) -> (sps: [Data], pps: [Data])? {
        var offset = 0
        guard let sps = readList(from: data, offset: &offset),
              let pps = readList(from: data, offset: &offset),
              !sps.isEmpty,
              !pps.isEmpty else {
            return nil
        }
        return (sps, pps)
    }

    private static func appendList(_ items: [Data], to data: inout Data) {
        var countBE = UInt32(items.count).bigEndian
        withUnsafeBytes(of: &countBE) { data.append(contentsOf: $0) }
        for item in items {
            var lenBE = UInt32(item.count).bigEndian
            withUnsafeBytes(of: &lenBE) { data.append(contentsOf: $0) }
            data.append(item)
        }
    }

    private static func readList(from data: Data, offset: inout Int) -> [Data]? {
        guard let count = readUInt32(from: data, offset: &offset), count <= 32 else {
            return nil
        }
        var result: [Data] = []
        result.reserveCapacity(Int(count))
        for _ in 0..<count {
            guard let len = readUInt32(from: data, offset: &offset) else {
                return nil
            }
            let length = Int(len)
            guard length > 0, offset + length <= data.count else {
                return nil
            }
            let start = data.startIndex + offset
            result.append(data.subdata(in: start..<(start + length)))
            offset += length
        }
        return result
    }

    private static func readUInt32(from data: Data, offset: inout Int) -> UInt32? {
        guard offset + 4 <= data.count else {
            return nil
        }
        var raw: UInt32 = 0
        let start = data.startIndex + offset
        _ = withUnsafeMutableBytes(of: &raw) { dest in
            data.copyBytes(to: dest, from: start..<(start + 4))
        }
        offset += 4
        return UInt32(bigEndian: raw)
    }
}

struct WiFiCastQualityPreset {
    let id: String
    let title: String
    let maxWidth: Int
    let maxHeight: Int
    let fps: Int
    let bitrateMbps: Int

    static let all: [WiFiCastQualityPreset] = [
        WiFiCastQualityPreset(
            id: "1080p60",
            title: "1080p 60fps (권장 · 15 Mbps)",
            maxWidth: 1920,
            maxHeight: 1080,
            fps: 60,
            bitrateMbps: 15
        ),
        WiFiCastQualityPreset(
            id: "1080p30",
            title: "1080p 30fps (안정 · 8 Mbps)",
            maxWidth: 1920,
            maxHeight: 1080,
            fps: 30,
            bitrateMbps: 8
        ),
        WiFiCastQualityPreset(
            id: "720p60",
            title: "720p 60fps (저지연 · 8 Mbps)",
            maxWidth: 1280,
            maxHeight: 720,
            fps: 60,
            bitrateMbps: 8
        ),
        WiFiCastQualityPreset(
            id: "native60",
            title: "원본 해상도 60fps (고화질 · 25 Mbps)",
            maxWidth: 0,
            maxHeight: 0,
            fps: 60,
            bitrateMbps: 25
        )
    ]
}

struct WiFiCastPeer: Equatable {
    let id: String
    let name: String
    let endpoint: NWEndpoint
    let resolutionText: String?
    let fpsText: String?
    let ipAddress: String?
    let port: UInt16?

    var displayTitle: String {
        var details: [String] = []
        if let resolutionText, !resolutionText.isEmpty {
            details.append(resolutionText)
        }
        if let fpsText, !fpsText.isEmpty {
            details.append("\(fpsText)fps")
        }
        if details.isEmpty {
            return "[Wi-Fi] \(name)"
        }
        return "[Wi-Fi] \(name) (\(details.joined(separator: " ")))"
    }

    static func == (lhs: WiFiCastPeer, rhs: WiFiCastPeer) -> Bool {
        lhs.id == rhs.id &&
        lhs.name == rhs.name &&
        lhs.resolutionText == rhs.resolutionText &&
        lhs.fpsText == rhs.fpsText &&
        lhs.ipAddress == rhs.ipAddress &&
        lhs.port == rhs.port
    }
}
