import Foundation
import Network

final class WiFiCastBrowser {
    var onPeersChanged: (([WiFiCastPeer]) -> Void)?

    private let browserQueue = DispatchQueue(label: "ieum.wifi-browser")
    private var browser: NWBrowser?
    private var retryWorkItem: DispatchWorkItem?
    private var isActive = false

    deinit {
        stop()
    }

    func start() {
        isActive = true
        retryWorkItem?.cancel()
        retryWorkItem = nil
        startBrowserInstance()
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
            DispatchQueue.main.async {
                self.onPeersChanged?(peers)
            }
        }

        newBrowser.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .failed:
                DispatchQueue.main.async {
                    self.onPeersChanged?([])
                }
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
