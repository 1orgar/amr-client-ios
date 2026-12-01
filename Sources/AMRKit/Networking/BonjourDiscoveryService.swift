import Foundation
import Network
import Observation

/// Server advertised over `_amr._tcp.` Bonjour in the local network.
public struct DiscoveredAMRServer: Identifiable, Sendable, Equatable {
    public var id: String
    public var name: String
    public var host: String?
    public var resolvedIP: String?
    public var port: Int
    public var version: String?
    public var platform: String?

    public init(
        id: String,
        name: String,
        host: String? = nil,
        resolvedIP: String? = nil,
        port: Int = 8080,
        version: String? = nil,
        platform: String? = nil
    ) {
        self.id = id
        self.name = name
        self.host = host
        self.resolvedIP = resolvedIP
        self.port = port
        self.version = version
        self.platform = platform
    }

    public func toHostProfile() -> HostProfile {
        let fallbackHost = resolvedIP ?? host ?? name
        return HostProfile(
            displayName: name,
            host: host ?? fallbackHost,
            port: port,
            resolvedIP: resolvedIP,
            mDNSHostname: (host?.lowercased().hasSuffix(".local") == true) ? host : nil,
            serverVersion: version,
            isTLS: false
        )
    }
}

/// Discovers AMRMac servers on the local network (`_amr._tcp.`) and resolves them
/// to LAN IP addresses so `Host:` headers pass AMRMac strict validation.
///
/// Discovery is NEVER started automatically; callers invoke `startBrowsing()` explicitly
/// (e.g. when the user taps "Find on Local Network") so iOS presents the Local Network permission prompt in context.
@MainActor
@Observable
public final class BonjourDiscoveryService {
    public enum DiscoveryState: Sendable, Equatable {
        case idle
        case browsing
        case permissionDenied
        case failed(String)
    }

    public private(set) var state: DiscoveryState = .idle
    public private(set) var servers: [DiscoveredAMRServer] = []

    private var browser: NWBrowser?
    private var resolutionTasks: [String: Task<Void, Never>] = [:]

    public init() {}

    public func startBrowsing() {
        stopBrowsing()
        servers = []
        state = .browsing

        let params = NWParameters()
        params.includePeerToPeer = false
        let descriptor = NWBrowser.Descriptor.bonjourWithTXTRecord(type: "_amr._tcp.", domain: "local.")
        let nwBrowser = NWBrowser(for: descriptor, using: params)
        self.browser = nwBrowser

        nwBrowser.stateUpdateHandler = { [weak self] newState in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.handleBrowserState(newState)
            }
        }

        nwBrowser.browseResultsChangedHandler = { [weak self] results, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.handleResults(results)
            }
        }

        nwBrowser.start(queue: .main)
    }

    public func stopBrowsing() {
        for task in resolutionTasks.values {
            task.cancel()
        }
        resolutionTasks.removeAll()
        browser?.cancel()
        browser = nil
        if case .browsing = state {
            state = .idle
        }
    }

    private func handleBrowserState(_ newState: NWBrowser.State) {
        switch newState {
        case .ready:
            state = .browsing
        case .waiting(let error):
            if Self.isPolicyDeniedError(error) {
                state = .permissionDenied
            } else {
                state = .failed(error.localizedDescription)
            }
        case .failed(let error):
            if Self.isPolicyDeniedError(error) {
                state = .permissionDenied
            } else {
                state = .failed(error.localizedDescription)
            }
        case .cancelled:
            if case .browsing = state {
                state = .idle
            }
        case .setup:
            break
        @unknown default:
            break
        }
    }

    private func handleResults(_ results: Set<NWBrowser.Result>) {
        var currentIds = Set<String>()
        var updatedList: [DiscoveredAMRServer] = []

        for result in results {
            guard case .service(let serviceName, _, let domain, _) = result.endpoint else {
                continue
            }
            let id = "\(serviceName).\(domain)"
            currentIds.insert(id)

            var txtDict: [String: String] = [:]
            if case .bonjour(let txt) = result.metadata {
                txtDict = txt.dictionary
            }

            let displayName = txtDict["name"]?.nonEmpty ?? serviceName
            let port = txtDict["port"].flatMap(Int.init) ?? 8080
            let host = txtDict["host"]?.nonEmpty
            let version = txtDict["version"]?.nonEmpty
            let platform = txtDict["platform"]?.nonEmpty

            let existing = servers.first(where: { $0.id == id })
            let item = DiscoveredAMRServer(
                id: id,
                name: displayName,
                host: host ?? existing?.host,
                resolvedIP: existing?.resolvedIP,
                port: port,
                version: version,
                platform: platform
            )
            updatedList.append(item)

            if existing?.resolvedIP == nil && resolutionTasks[id] == nil {
                resolveEndpoint(result.endpoint, serverId: id)
            }
        }

        // Cancel stale resolution tasks for servers that disappeared
        for existingId in Array(resolutionTasks.keys) where !currentIds.contains(existingId) {
            resolutionTasks[existingId]?.cancel()
            resolutionTasks.removeValue(forKey: existingId)
        }

        servers = updatedList.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func resolveEndpoint(_ endpoint: NWEndpoint, serverId: String) {
        let task = Task { [weak self] in
            let ip = await Self.probeResolvedIP(endpoint: endpoint)
            await MainActor.run {
                guard let self else { return }
                self.resolutionTasks.removeValue(forKey: serverId)
                guard let ip,
                      let index = self.servers.firstIndex(where: { $0.id == serverId }) else {
                    return
                }
                self.servers[index].resolvedIP = ip
            }
        }
        resolutionTasks[serverId] = task
    }

    private static func probeResolvedIP(endpoint: NWEndpoint) async -> String? {
        await withCheckedContinuation { continuation in
            let box = ProbeResolutionBox(endpoint: endpoint, continuation: continuation)
            box.start()
        }
    }

    nonisolated static func extractIP(from endpoint: NWEndpoint?) -> String? {
        guard let endpoint else { return nil }
        if case .hostPort(let host, _) = endpoint {
            switch host {
            case .ipv4(let ipv4):
                return ipv4.debugDescription.components(separatedBy: "%").first
            case .ipv6(let ipv6):
                let raw = ipv6.debugDescription
                if raw.hasPrefix("fe80") {
                    return raw.contains("%25") ? raw : raw.replacingOccurrences(of: "%", with: "%25")
                }
                return raw.components(separatedBy: "%").first
            case .name(let name, _):
                return name
            @unknown default:
                return nil
            }
        }
        return nil
    }

    private static func isPolicyDeniedError(_ error: NWError) -> Bool {
        if case .dns(let code) = error {
            return code == -65570 // kDNSServiceErr_PolicyDenied
        }
        let message = error.localizedDescription.lowercased()
        return message.contains("policy") || message.contains("-65570")
    }
}

private final class ProbeResolutionBox: @unchecked Sendable {
    private let lock = NSLock()
    private let endpoint: NWEndpoint
    private let continuation: CheckedContinuation<String?, Never>
    private var activeConnection: NWConnection?
    private var startedFallback = false
    private var finished = false
    private var phaseTimeoutWork: DispatchWorkItem?

    init(endpoint: NWEndpoint, continuation: CheckedContinuation<String?, Never>) {
        self.endpoint = endpoint
        self.continuation = continuation
    }

    func start() {
        startProbe(preferIPv4: true, timeout: 1.2)
    }

    private func startProbe(preferIPv4: Bool, timeout: TimeInterval) {
        let shouldStart = lock.withLock { !finished }
        guard shouldStart else { return }

        let params = NWParameters.tcp
        if preferIPv4, let ipOptions = params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ipOptions.version = .v4
        }

        let conn = NWConnection(to: endpoint, using: params)
        let work = DispatchWorkItem { [weak self] in
            self?.handleAttemptFailure(wasIPv4Attempt: preferIPv4, timedOutConn: conn)
        }

        let previous = lock.withLock { () -> NWConnection? in
            let prev = activeConnection
            activeConnection = conn
            phaseTimeoutWork?.cancel()
            phaseTimeoutWork = work
            return prev
        }
        previous?.cancel()

        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: work)

        conn.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                let extracted = BonjourDiscoveryService.extractIP(from: conn.currentPath?.remoteEndpoint)
                self.finish(with: extracted)
            case .failed:
                self.handleAttemptFailure(wasIPv4Attempt: preferIPv4, timedOutConn: conn)
            case .cancelled:
                break
            default:
                break
            }
        }
        conn.start(queue: .main)
    }

    private func handleAttemptFailure(wasIPv4Attempt: Bool, timedOutConn: NWConnection) {
        enum Action { case none, fallback, finishNil }
        let action: Action = lock.withLock {
            guard !finished, activeConnection === timedOutConn else { return .none }
            if wasIPv4Attempt && !startedFallback {
                startedFallback = true
                return .fallback
            }
            return .finishNil
        }

        switch action {
        case .none:
            break
        case .fallback:
            startProbe(preferIPv4: false, timeout: 1.3)
        case .finishNil:
            finish(with: nil)
        }
    }

    private func finish(with ip: String?) {
        let result: (shouldResume: Bool, conn: NWConnection?) = lock.withLock {
            if finished { return (false, nil) }
            finished = true
            phaseTimeoutWork?.cancel()
            phaseTimeoutWork = nil
            let conn = activeConnection
            activeConnection = nil
            return (true, conn)
        }
        guard result.shouldResume else { return }
        result.conn?.cancel()
        continuation.resume(returning: ip)
    }
}

private extension String {
    var nonEmpty: String? {
        isEmpty ? nil : self
    }
}
