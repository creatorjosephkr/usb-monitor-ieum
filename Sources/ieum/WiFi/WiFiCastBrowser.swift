import Darwin
import Foundation
import Network

final class WiFiCastBrowser {
    var onPeersChanged: (([WiFiCastPeer]) -> Void)?

    private let browserQueue = DispatchQueue(label: "ieum.wifi-browser")
    private let lanScanQueue = DispatchQueue(label: "ieum.wifi-lan-scan")
    private let peersLock = NSLock()
    private var browser: NWBrowser?
    private var retryWorkItem: DispatchWorkItem?
    private var isActive = false
    private var isScanningLAN = false
    private var bonjourPeers: [WiFiCastPeer] = []
    private var lanPeers: [WiFiCastPeer] = []

    deinit {
        stop()
    }

    func start() {
        isActive = true
        retryWorkItem?.cancel()
        retryWorkItem = nil
        startBrowserInstance()
        scanLANFallback()
    }

    func stop() {
        isActive = false
        retryWorkItem?.cancel()
        retryWorkItem = nil
        cancelBrowser()
    }

    private func startBrowserInstance() {
        cancelBrowser()

        let parameters = NWParameters()
        parameters.includePeerToPeer = false

        let descriptor = NWBrowser.Descriptor.bonjourWithTXTRecord(
            type: WiFiCastConstants.serviceType,
            domain: nil
        )
        let newBrowser = NWBrowser(for: descriptor, using: parameters)

        newBrowser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self else { return }
            let peers = results.compactMap { Self.makePeer(from: $0) }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            self.peersLock.lock()
            self.bonjourPeers = peers
            self.peersLock.unlock()
            self.emitMergedPeers()
        }

        newBrowser.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .failed:
                self.peersLock.lock()
                self.bonjourPeers = []
                self.peersLock.unlock()
                self.emitMergedPeers()
                self.scheduleRetry()
            case .waiting:
                self.scheduleRetry(delay: 3.0)
            default:
                break
            }
        }

        browser = newBrowser
        newBrowser.start(queue: browserQueue)
    }

    private func scheduleRetry(delay: TimeInterval = 2.0) {
        guard isActive, retryWorkItem == nil else { return }
        let item = DispatchWorkItem { [weak self] in
            guard let self, self.isActive else { return }
            self.retryWorkItem = nil
            self.startBrowserInstance()
            self.scanLANFallback()
        }
        retryWorkItem = item
        browserQueue.asyncAfter(deadline: .now() + delay, execute: item)
    }

    private func cancelBrowser() {
        browser?.browseResultsChangedHandler = nil
        browser?.stateUpdateHandler = nil
        browser?.cancel()
        browser = nil
    }

    private func emitMergedPeers() {
        peersLock.lock()
        let bonjour = bonjourPeers
        let lan = lanPeers
        peersLock.unlock()

        var merged = bonjour
        for candidate in lan {
            guard let candIP = candidate.ipAddress, let candPort = candidate.port else { continue }
            let alreadyKnown = bonjour.contains { $0.ipAddress == candIP && ($0.port ?? WiFiCastConstants.defaultPort) == candPort }
            if !alreadyKnown {
                merged.append(candidate)
            }
        }
        merged.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

        DispatchQueue.main.async { [weak self] in
            self?.onPeersChanged?(merged)
        }
    }

    /// Fallback TCP probe on the local /24 subnet for senders missed by Bonjour after reboot.
    private func scanLANFallback() {
        peersLock.lock()
        guard !isScanningLAN else {
            peersLock.unlock()
            return
        }
        isScanningLAN = true
        peersLock.unlock()

        lanScanQueue.async { [weak self] in
            guard let self else { return }
            defer {
                self.peersLock.lock()
                self.isScanningLAN = false
                self.peersLock.unlock()
            }

            guard self.isActive, let localIP = Self.localIPv4Address() else { return }
            let parts = localIP.split(separator: ".")
            guard parts.count == 4 else { return }
            let prefix = "\(parts[0]).\(parts[1]).\(parts[2])."
            let selfHost = Int(parts[3]) ?? -1
            let port = WiFiCastConstants.defaultPort

            let foundLock = NSLock()
            var found: [WiFiCastPeer] = []

            DispatchQueue.concurrentPerform(iterations: 254) { idx in
                let host = idx + 1
                guard host != selfHost, self.isActive else { return }
                let ip = "\(prefix)\(host)"
                guard Self.probeTCP(ip: ip, port: port, timeoutMs: 250) else { return }
                guard let nwPort = NWEndpoint.Port(rawValue: port) else { return }
                let peer = WiFiCastPeer(
                    id: "lan|\(ip)|\(port)",
                    name: "IEUM 기기 (\(ip))",
                    endpoint: .hostPort(host: NWEndpoint.Host(ip), port: nwPort),
                    resolutionText: nil,
                    fpsText: nil,
                    ipAddress: ip,
                    port: port
                )
                foundLock.lock()
                found.append(peer)
                foundLock.unlock()
            }

            guard self.isActive else { return }
            self.peersLock.lock()
            self.lanPeers = found
            self.peersLock.unlock()
            self.emitMergedPeers()
        }
    }

    private static func probeTCP(ip: String, port: UInt16, timeoutMs: Int32) -> Bool {
        let fd = Darwin.socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { Darwin.close(fd) }

        let flags = Darwin.fcntl(fd, F_GETFL, 0)
        _ = Darwin.fcntl(fd, F_SETFL, flags | O_NONBLOCK)

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = port.bigEndian
        guard Darwin.inet_pton(AF_INET, ip, &addr.sin_addr) == 1 else { return false }

        let result = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.connect(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        if result == 0 {
            return true
        }
        guard errno == EINPROGRESS else { return false }

        var pfd = pollfd(fd: fd, events: Int16(POLLOUT), revents: 0)
        let pollRes = Darwin.poll(&pfd, 1, timeoutMs)
        guard pollRes > 0 else { return false }

        var soError: Int32 = 0
        var len = socklen_t(MemoryLayout<Int32>.size)
        guard Darwin.getsockopt(fd, SOL_SOCKET, SO_ERROR, &soError, &len) == 0 else { return false }
        return soError == 0
    }

    private static func localIPv4Address() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
        defer { freeifaddrs(ifaddr) }

        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let current = ptr {
            defer { ptr = current.pointee.ifa_next }
            let flags = Int32(current.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0,
                  (flags & IFF_LOOPBACK) == 0,
                  let addr = current.pointee.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                let ip = String(cString: hostname)
                if !ip.hasPrefix("169.254.") {
                    return ip
                }
            }
        }
        return nil
    }

    private static func makePeer(from result: NWBrowser.Result) -> WiFiCastPeer? {
        guard case .service(let serviceName, let type, let domain, _) = result.endpoint else {
            return nil
        }

        var hostName = serviceName
        var resolutionText: String?
        var fpsText: String?
        var ipAddress: String?
        var port: UInt16?

        if case .bonjour(let txtRecord) = result.metadata {
            if let host = txtRecord["host"], !host.isEmpty {
                hostName = host
            }
            if let res = txtRecord["res"], !res.isEmpty {
                resolutionText = res.replacingOccurrences(of: "x", with: "×")
            }
            if let fps = txtRecord["fps"], !fps.isEmpty {
                fpsText = fps
            }
            if let ip = txtRecord["ip"], !ip.isEmpty {
                ipAddress = ip
            }
            if let portStr = txtRecord["port"], let parsedPort = UInt16(portStr) {
                port = parsedPort
            }
        }

        let stableID = "\(serviceName)|\(type)|\(domain)"
        return WiFiCastPeer(
            id: stableID,
            name: hostName,
            endpoint: result.endpoint,
            resolutionText: resolutionText,
            fpsText: fpsText,
            ipAddress: ipAddress,
            port: port
        )
    }
}
