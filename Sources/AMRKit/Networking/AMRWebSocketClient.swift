import Foundation
import Network

/// Native WebSocket + HTTP LAN transport talking directly to AMRMac (`WebSocketServer`).
public actor AMRWebSocketClient: AMRTransportProtocol {
    public nonisolated let isDemo: Bool = false
    public nonisolated let events: AsyncStream<AMRIncomingEvent>

    private let eventContinuation: AsyncStream<AMRIncomingEvent>.Continuation
    private let httpClient: AMRHTTPClient
    private let delegateProxy = WebSocketSessionDelegateProxy()
    private var session: URLSession
    private var isSessionInvalidated = false

    private var currentProfile: HostProfile?
    private var registrationInfo: AMRClientRegistrationInfo?
    private var connectionState: AMRConnectionState = .disconnected {
        didSet {
            if connectionState != oldValue {
                eventContinuation.yield(.connectionStateChanged(connectionState))
            }
        }
    }

    private var socketTask: URLSessionWebSocketTask?
    private var handshakeTimeoutTask: Task<Void, Never>?
    private var receiveTask: Task<Void, Never>?
    private var heartbeatTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var pathMonitor: NWPathMonitor?

    private var isManualDisconnect = false
    private var isAwaitingRegistrationResponse = false
    private var isSocketAuthorizedAndReady = false
    private var lastInboundActivityAt: ContinuousClock.Instant? = nil
    private var lastOpenSocketAt: ContinuousClock.Instant = .now - .seconds(10)
    private var reconnectAttempt = 0
    private var nextSequenceNumber: Int = 1
    private var lastAuthTimestamp: Date = .distantPast

    private struct QueuedOutboundCommand {
        let action: String
        let params: [String: AnyCodable]
        let enqueuedAt: ContinuousClock.Instant
    }

    private var pendingOutboundQueue: [QueuedOutboundCommand] = []

    private struct PendingWaiter {
        let id: String
        let sequence: Int
        let action: String
        let continuation: CheckedContinuation<AMRRPCEnvelope, Error>
        let timeoutTask: Task<Void, Never>
    }

    private var pendingWaiters: [String: PendingWaiter] = [:]

    public init(httpClient: AMRHTTPClient = .shared) {
        self.httpClient = httpClient
        var continuation: AsyncStream<AMRIncomingEvent>.Continuation!
        self.events = AsyncStream<AMRIncomingEvent> { cont in
            continuation = cont
        }
        self.eventContinuation = continuation

        self.session = Self.makeSession(delegate: delegateProxy)
        delegateProxy.bind(to: self)

        Task { [weak self] in
            await self?.startPathMonitor()
        }
    }

    private static func makeSession(delegate: URLSessionDelegate) -> URLSession {
        let config = URLSessionConfiguration.ephemeral
        // Keep per-read timeout generous (300s) so `URLSessionWebSocketTask.receive()` never fails
        // with `Operation timed out` during quiet idle intervals; handshake timeout is enforced separately.
        config.timeoutIntervalForRequest = 300
        config.networkServiceType = .responsiveData
        config.waitsForConnectivity = false
        return URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
    }

    deinit {
        handshakeTimeoutTask?.cancel()
        heartbeatTask?.cancel()
        receiveTask?.cancel()
        reconnectTask?.cancel()
        socketTask?.cancel(with: .normalClosure, reason: nil)
        for (_, waiter) in pendingWaiters {
            waiter.timeoutTask.cancel()
            waiter.continuation.resume(throwing: CancellationError())
        }
        delegateProxy.bind(to: nil)
        if !isSessionInvalidated {
            session.invalidateAndCancel()
        }
        pathMonitor?.cancel()
        eventContinuation.finish()
    }

    public var activeProfile: HostProfile? {
        currentProfile
    }

    public var isImmediatelyReadyForCommands: Bool {
        guard socketTask != nil,
              isSocketAuthorizedAndReady,
              let lastInboundActivityAt,
              case .connected = connectionState else {
            return false
        }
        // Keep above the 8s heartbeat ping interval so paused playback stays on the authenticated WebSocket
        // (preserving External Amp TCP auto-wake & warm-up lifecycle) rather than falling back to stateless HTTP.
        return (ContinuousClock.now - lastInboundActivityAt) < .seconds(14)
    }

    public func connect(to profile: HostProfile, registration: AMRClientRegistrationInfo) async {
        if isSessionInvalidated {
            session = Self.makeSession(delegate: delegateProxy)
            isSessionInvalidated = false
            delegateProxy.bind(to: self)
            startPathMonitor()
        }
        isManualDisconnect = false
        currentProfile = profile
        registrationInfo = registration
        reconnectAttempt = 0
        reconnectTask?.cancel()
        reconnectTask = nil
        await openSocket(for: profile)
    }

    public func disconnect() async {
        isManualDisconnect = true
        isSocketAuthorizedAndReady = false
        pendingOutboundQueue.removeAll()
        reconnectAttempt = 0
        reconnectTask?.cancel()
        reconnectTask = nil
        pathMonitor?.cancel()
        pathMonitor = nil
        teardownSocket(
            error: AMRTransportError.transportClosed(
                AMRLocalization.string("transport.closed.by_user", en: "Disconnected by user", ru: "Отключено пользователем")
            )
        )
        delegateProxy.bind(to: nil)
        if !isSessionInvalidated {
            session.invalidateAndCancel()
            isSessionInvalidated = true
        }
        currentProfile = nil
        connectionState = .disconnected
    }

    public func reconnectNow() async {
        guard let profile = currentProfile else { return }
        isManualDisconnect = false
        reconnectAttempt = 0
        reconnectTask?.cancel()
        reconnectTask = nil
        await openSocket(for: profile)
    }

    public func ensureHealthyConnectionOnWake() async {
        guard !isManualDisconnect, let profile = currentProfile else { return }
        switch connectionState {
        case .reconnecting, .failed:
            reconnectAttempt = 0
            reconnectTask?.cancel()
            reconnectTask = nil
            await openSocket(for: profile)
        case .connected:
            if let lastInboundActivityAt, (ContinuousClock.now - lastInboundActivityAt) < .milliseconds(800) {
                return
            }
            do {
                _ = try await requestDirect(action: "ping", params: [:], timeout: .milliseconds(450))
                lastInboundActivityAt = .now
            } catch {
                guard !isManualDisconnect else { return }
                reconnectAttempt = 0
                reconnectTask?.cancel()
                reconnectTask = nil
                await openSocket(for: profile)
            }
        default:
            break
        }
    }

    public func updateRegistration(_ registration: AMRClientRegistrationInfo) async {
        registrationInfo = registration
    }

    public func send(action: String, params: [String: AnyCodable]) async throws {
        guard !isManualDisconnect, let profile = currentProfile else {
            throw AMRTransportError.notConnected
        }

        if let socketTask, isSocketAuthorizedAndReady {
            do {
                try await sendOverActiveSocket(socketTask, action: action, params: params)
                return
            } catch {
                guard !isManualDisconnect, currentProfile?.id == profile.id else {
                    throw AMRTransportError.notConnected
                }
                // Half-open sleep zombie socket: buffer the command and reconnect in 0 ms!
                enqueueOutboundCommand(action: action, params: params)
                reconnectAttempt = 0
                reconnectTask?.cancel()
                reconnectTask = nil
                await openSocket(for: profile)
                return
            }
        }

        // Socket is mid-connect/reconnect: buffer command like PWA `pendingPreOpenQueue` instead of dropping/erroring.
        enqueueOutboundCommand(action: action, params: params)
        switch connectionState {
        case .reconnecting, .failed, .disconnected:
            reconnectAttempt = 0
            reconnectTask?.cancel()
            reconnectTask = nil
            await openSocket(for: profile)
        default:
            break
        }
    }

    private func sendOverActiveSocket(
        _ socketTask: URLSessionWebSocketTask,
        action: String,
        params: [String: AnyCodable]
    ) async throws {
        let seq = nextSequenceNumber
        nextSequenceNumber += 1
        var payload: [String: Any] = [
            "action": action,
            "id": "req-\(seq)"
        ]
        if !params.isEmpty {
            payload["params"] = try encodeParamsDictionary(params)
        }
        let data = try JSONSerialization.data(withJSONObject: payload, options: [])
        guard let text = String(data: data, encoding: .utf8) else {
            throw AMRTransportError.invalidResponse(
                AMRLocalization.string("transport.err.json_encode", en: "Failed to encode command payload.", ru: "Не удалось закодировать команду.")
            )
        }
        try await socketTask.send(.string(text))
    }

    private func enqueueOutboundCommand(action: String, params: [String: AnyCodable]) {
        let now = ContinuousClock.now
        pendingOutboundQueue.removeAll { (now - $0.enqueuedAt) > .seconds(8) }
        let lower = action.lowercased()
        if lower == "set_volume" || lower == "seek" {
            pendingOutboundQueue.removeAll { $0.action.lowercased() == lower }
        } else if ["play", "pause", "play_pause", "next", "previous"].contains(lower) {
            pendingOutboundQueue.removeAll {
                ["play", "pause", "play_pause", "next", "previous"].contains($0.action.lowercased())
            }
        }
        if pendingOutboundQueue.count >= 20 {
            pendingOutboundQueue.removeFirst()
        }
        pendingOutboundQueue.append(QueuedOutboundCommand(action: action, params: params, enqueuedAt: now))
    }

    private func flushOutboundQueueIfReady() async {
        guard let socketTask, isSocketAuthorizedAndReady, !pendingOutboundQueue.isEmpty else { return }
        let now = ContinuousClock.now
        let batch = pendingOutboundQueue.filter { (now - $0.enqueuedAt) <= .seconds(8) }
        pendingOutboundQueue.removeAll()
        for item in batch {
            try? await sendOverActiveSocket(socketTask, action: item.action, params: item.params)
        }
    }

    public func request(
        action: String,
        params: [String: AnyCodable],
        timeout: Duration
    ) async throws -> AMRRPCEnvelope {
        if action != "register_device" && action != "ping" && (!isSocketAuthorizedAndReady || socketTask == nil) {
            if !isManualDisconnect, let profile = currentProfile {
                switch connectionState {
                case .reconnecting, .failed, .disconnected:
                    reconnectAttempt = 0
                    reconnectTask?.cancel()
                    reconnectTask = nil
                    await openSocket(for: profile)
                default:
                    break
                }
                let waitDeadline = ContinuousClock.now + .milliseconds(1600)
                while !isSocketAuthorizedAndReady && ContinuousClock.now < waitDeadline && !isManualDisconnect {
                    try await Task.sleep(for: .milliseconds(35))
                }
            }
            if !isSocketAuthorizedAndReady {
                if case .awaitingApproval = connectionState {
                    throw AMRTransportError.unauthorized(nil)
                }
                throw AMRTransportError.notConnected
            }
        }
        return try await requestDirect(action: action, params: params, timeout: timeout)
    }

    private func requestDirect(
        action: String,
        params: [String: AnyCodable],
        timeout: Duration
    ) async throws -> AMRRPCEnvelope {
        guard let socketTask else {
            throw AMRTransportError.notConnected
        }

        let seq = nextSequenceNumber
        nextSequenceNumber += 1
        let requestId = "req-\(seq)"

        var payload: [String: Any] = [
            "action": action,
            "id": requestId
        ]
        if !params.isEmpty {
            payload["params"] = try encodeParamsDictionary(params)
        }
        let data = try JSONSerialization.data(withJSONObject: payload, options: [])
        guard let text = String(data: data, encoding: .utf8) else {
            throw AMRTransportError.invalidResponse(
                AMRLocalization.string("transport.err.json_encode", en: "Failed to encode command payload.", ru: "Не удалось закодировать команду.")
            )
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                if Task.isCancelled {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                let timeoutTask = Task { [weak self] in
                    try? await Task.sleep(for: timeout)
                    guard !Task.isCancelled else { return }
                    await self?.failPendingWaiter(id: requestId, error: AMRTransportError.timeout(action: action))
                }

                pendingWaiters[requestId] = PendingWaiter(
                    id: requestId,
                    sequence: seq,
                    action: action,
                    continuation: continuation,
                    timeoutTask: timeoutTask
                )

                Task { [weak self] in
                    do {
                        try await socketTask.send(.string(text))
                    } catch {
                        await self?.failPendingWaiter(id: requestId, error: error)
                    }
                }
            }
        } onCancel: {
            Task { [weak self] in
                await self?.failPendingWaiter(id: requestId, error: CancellationError())
            }
        }
    }

    public func fetchHTTPData(pathAndQuery: String) async throws -> Data {
        guard let profile = currentProfile else {
            throw AMRTransportError.notConnected
        }
        return try await httpClient.fetchData(
            profile: profile,
            pathAndQuery: pathAndQuery,
            deviceId: registrationInfo?.deviceId,
            deviceSecret: registrationInfo?.deviceSecret
        )
    }

    public func postHTTPData(
        pathAndQuery: String,
        contentType: String,
        additionalHeaders: [String: String],
        body: Data
    ) async throws -> Data {
        guard let profile = currentProfile else {
            throw AMRTransportError.notConnected
        }
        return try await httpClient.postData(
            profile: profile,
            pathAndQuery: pathAndQuery,
            contentType: contentType,
            additionalHeaders: additionalHeaders,
            body: body,
            deviceId: registrationInfo?.deviceId,
            deviceSecret: registrationInfo?.deviceSecret
        )
    }

    public func resolveAuthenticatedEndpoint(pathOrURL: String) async -> (url: URL, headers: [String: String])? {
        let trimmed = pathOrURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") {
            guard let url = URL(string: trimmed) else { return nil }
            let isSameOrigin: Bool = {
                guard let profile = currentProfile else { return false }
                let hostMatches = url.host?.caseInsensitiveCompare(profile.effectiveHost) == .orderedSame
                    || url.host?.caseInsensitiveCompare(profile.host) == .orderedSame
                let expectedScheme = profile.isTLS ? "https" : "http"
                let schemeMatches = url.scheme?.lowercased() == expectedScheme
                let urlPort = url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80)
                return hostMatches && schemeMatches && (urlPort == profile.port)
            }()
            let headers = isSameOrigin
                ? AMRHTTPClient.authHeaders(deviceId: registrationInfo?.deviceId, deviceSecret: registrationInfo?.deviceSecret)
                : [:]
            return (url, headers)
        }
        guard let profile = currentProfile,
              let base = profile.httpBaseURL,
              let url = httpClient.buildURL(base: base, pathAndQuery: trimmed) else {
            return nil
        }
        let headers = AMRHTTPClient.authHeaders(
            deviceId: registrationInfo?.deviceId,
            deviceSecret: registrationInfo?.deviceSecret
        )
        return (url, headers)
    }

    // MARK: - Socket Lifecycle

    private func openSocket(for profile: HostProfile) async {
        guard !isManualDisconnect, !isSessionInvalidated, currentProfile?.id == profile.id else { return }
        // Coalesce simultaneous wake triggers (`NWPathMonitor` + `ensureHealthyConnectionOnWake` + `scenePhase`)
        // so an already in-progress handshake to the same host isn't torn down mid-flight.
        if socketTask != nil,
           currentProfile?.id == profile.id,
           (ContinuousClock.now - lastOpenSocketAt) < .milliseconds(350) {
            switch connectionState {
            case .connecting, .authenticating:
                return
            default:
                break
            }
        }
        lastOpenSocketAt = .now
        delegateProxy.bind(to: self)
        teardownSocket(
            error: AMRTransportError.transportClosed(
                AMRLocalization.string("transport.closed.reconnecting", en: "Reconnecting…", ru: "Переподключение…")
            )
        )

        guard let wsURL = profile.webSocketURL else {
            connectionState = .failed(profile, message: AMRTransportError.invalidURL.localizedDescription)
            return
        }

        connectionState = .connecting(profile)
        var request = URLRequest(url: wsURL)
        request.timeoutInterval = 300
        // Deliberately omit Origin header so native LAN clients connect cleanly to AMRMac.

        let task = session.webSocketTask(with: request)
        self.socketTask = task
        task.maximumMessageSize = 32 * 1024 * 1024
        task.resume()

        handshakeTimeoutTask?.cancel()
        handshakeTimeoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, let self else { return }
            await self.handleHandshakeTimeout(for: task)
        }

        startReceiveLoop(for: task)
    }

    private func handleHandshakeTimeout(for task: URLSessionWebSocketTask) {
        guard socketTask === task, !isSocketAuthorizedAndReady else { return }
        handleDisconnect(
            reason: AMRLocalization.string(
                "transport.closed.handshake_timeout",
                en: "Connection timed out",
                ru: "Превышено время ожидания подключения"
            )
        )
    }

    private func teardownSocket(error: Error) {
        isSocketAuthorizedAndReady = false
        handshakeTimeoutTask?.cancel()
        handshakeTimeoutTask = nil
        heartbeatTask?.cancel()
        heartbeatTask = nil
        receiveTask?.cancel()
        receiveTask = nil

        let oldTask = socketTask
        socketTask = nil
        oldTask?.cancel(with: .normalClosure, reason: nil)

        failAllPendingWaiters(error: error)
    }

    fileprivate func handleWebSocketOpened(task: URLSessionWebSocketTask) async {
        guard socketTask === task, let profile = currentProfile, let registration = registrationInfo else { return }
        handshakeTimeoutTask?.cancel()
        handshakeTimeoutTask = nil
        reconnectAttempt = 0
        lastInboundActivityAt = .now
        connectionState = .authenticating(profile)
        startHeartbeatLoop()
        await performDeviceRegistration(task: task, profile: profile, registration: registration)
    }

    fileprivate func handleWebSocketClosed(
        task: URLSessionWebSocketTask,
        closeCode: URLSessionWebSocketTask.CloseCode,
        reason: Data?
    ) async {
        guard socketTask === task else { return }
        let message = reason.flatMap { String(data: $0, encoding: .utf8) }
            ?? AMRLocalization.format(
                "transport.closed.code",
                en: "Socket closed (%d)",
                ru: "Сокет закрыт (%d)",
                closeCode.rawValue
            )
        handleDisconnect(reason: message)
    }

    private func performDeviceRegistration(
        task: URLSessionWebSocketTask,
        profile: HostProfile,
        registration: AMRClientRegistrationInfo
    ) async {
        var params: [String: AnyCodable] = [
            "device_id": .string(registration.deviceId),
            "device_name": .string(registration.deviceName),
            "device_type": .string(registration.deviceType.rawValue),
            "lock_screen_controls": .bool(registration.lockScreenControls)
        ]
        if let invite = registration.inviteToken, !invite.isEmpty {
            params["invite_token"] = .string(invite)
        }
        if let secret = registration.deviceSecret, !secret.isEmpty {
            params["device_secret"] = .string(secret)
        }

        isAwaitingRegistrationResponse = true
        defer { isAwaitingRegistrationResponse = false }

        do {
            let envelope = try await request(action: "register_device", params: params, timeout: .seconds(12))
            guard socketTask === task, !isManualDisconnect else { return }
            if envelope.status == "error" {
                let errText = envelope.error ?? AMRLocalization.string(
                    "auth.registration_rejected",
                    en: "Device registration rejected",
                    ru: "Регистрация устройства отклонена"
                )
                teardownSocket(error: AMRTransportError.serverError(action: "register_device", message: errText))
                connectionState = .failed(profile, message: errText)
                return
            }
            let auth = try envelope.decode(ClientDeviceAuth.self)
            let isSpoofRejected = !auth.authorized
                && !auth.removed
                && (auth.deviceSecret ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            if isSpoofRejected {
                eventContinuation.yield(.deviceRegistrationSpoofRejected(auth))
                connectionState = .awaitingApproval(profile, auth: auth)
                return
            }
            await applyAuthRecord(auth, for: profile)
        } catch let decodingError as DecodingError {
            guard socketTask === task, !isManualDisconnect else { return }
            teardownSocket(error: decodingError)
            connectionState = .failed(profile, message: decodingError.localizedDescription)
        } catch {
            guard socketTask === task, !isManualDisconnect else { return }
            connectionState = .failed(profile, message: error.localizedDescription)
            scheduleReconnect()
        }
    }

    private func applyAuthRecord(_ auth: ClientDeviceAuth, for profile: HostProfile) async {
        eventContinuation.yield(.deviceAuthUpdated(auth))
        if auth.removed {
            isManualDisconnect = true
            reconnectTask?.cancel()
            reconnectTask = nil
            let removedMsg = AMRLocalization.string(
                "auth.device_removed",
                en: "This device was removed from the Mac server.",
                ru: "Это устройство удалено из списка разрешённых на Mac."
            )
            teardownSocket(error: AMRTransportError.unauthorized(removedMsg))
            connectionState = .failed(profile, message: removedMsg)
            return
        }
        if let newSecret = auth.deviceSecret, !newSecret.isEmpty, let existing = registrationInfo {
            registrationInfo = AMRClientRegistrationInfo(
                deviceId: existing.deviceId,
                deviceName: existing.deviceName,
                deviceType: existing.deviceType,
                lockScreenControls: auth.lockScreenControls,
                inviteToken: existing.inviteToken,
                deviceSecret: newSecret
            )
        }
        if auth.authorized {
            isSocketAuthorizedAndReady = true
            lastInboundActivityAt = .now
            connectionState = .connected(profile)
            await flushOutboundQueueIfReady()
        } else {
            isSocketAuthorizedAndReady = false
            connectionState = .awaitingApproval(profile, auth: auth)
        }
    }

    private func startReceiveLoop(for task: URLSessionWebSocketTask) {
        receiveTask?.cancel()
        receiveTask = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    let message = try await task.receive()
                    guard let self else { return }
                    await self.handleIncomingMessage(message, from: task)
                } catch {
                    guard let self else { return }
                    await self.handleReceiveFailure(error, from: task)
                    return
                }
            }
        }
    }

    private func startHeartbeatLoop() {
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled, let self else { return }
                await self.sendPingTick()
            }
        }
    }

    private func sendPingTick() async {
        guard let task = socketTask else { return }
        task.sendPing { [weak self] error in
            Task { [weak self] in
                guard let self else { return }
                await self.handlePingResult(error: error, from: task)
            }
        }
    }

    private func handlePingResult(error: Error?, from task: URLSessionWebSocketTask) {
        // Ignore stale callbacks from cancelled sockets so a previous socket's cancellation never kills a new socket!
        guard socketTask === task else { return }
        if let error {
            handleDisconnect(reason: error.localizedDescription)
        } else {
            recordInboundPong()
        }
    }

    private func recordInboundPong() {
        lastInboundActivityAt = .now
    }

    private func handleReceiveFailure(_ error: Error, from task: URLSessionWebSocketTask) async {
        guard socketTask === task else { return }
        handleDisconnect(reason: error.localizedDescription)
    }

    private func handleDisconnect(reason: String) {
        teardownSocket(error: AMRTransportError.transportClosed(reason))
        guard !isManualDisconnect else {
            connectionState = .disconnected
            return
        }
        scheduleReconnect()
    }

    private func scheduleReconnect() {
        guard !isManualDisconnect, let profile = currentProfile else { return }
        reconnectTask?.cancel()
        reconnectAttempt += 1
        let fastSchedule: [Double] = [0.08, 0.22, 0.50, 1.10, 2.20, 4.0, 8.0, 15.0]
        let idx = min(max(0, reconnectAttempt - 1), fastSchedule.count - 1)
        let backoffSeconds = fastSchedule[idx]
        let nextRetry = Date().addingTimeInterval(backoffSeconds)
        connectionState = .reconnecting(profile, attempt: reconnectAttempt, nextRetryAt: nextRetry)

        reconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(backoffSeconds))
            guard !Task.isCancelled, let self else { return }
            await self.openSocket(for: profile)
        }
    }

    // MARK: - Path Monitor

    private func startPathMonitor() {
        let monitor = NWPathMonitor()
        self.pathMonitor = monitor
        monitor.pathUpdateHandler = { [weak self] path in
            guard path.status == .satisfied else { return }
            let hasLANPath = path.usesInterfaceType(.wifi)
                || path.usesInterfaceType(.wiredEthernet)
                || path.usesInterfaceType(.loopback)
                || path.usesInterfaceType(.other)
            Task { [weak self] in
                await self?.handleNetworkReachableAgain(hasLANPath: hasLANPath)
            }
        }
        monitor.start(queue: DispatchQueue.global(qos: .utility))
    }

    private func handleNetworkReachableAgain(hasLANPath: Bool) async {
        guard !isManualDisconnect, let profile = currentProfile else { return }
        // Avoid cellular-only false-positive reconnect storms when targeting a local mDNS / LAN host.
        if !hasLANPath && !profile.isTLS {
            return
        }
        switch connectionState {
        case .reconnecting, .failed:
            reconnectAttempt = 0
            reconnectTask?.cancel()
            reconnectTask = nil
            await openSocket(for: profile)
        default:
            break
        }
    }

    // MARK: - Incoming Frame Decoding

    private func handleIncomingMessage(_ message: URLSessionWebSocketTask.Message, from task: URLSessionWebSocketTask) async {
        guard socketTask === task else { return }
        lastInboundActivityAt = .now

        let data: Data
        switch message {
        case .string(let text):
            guard let utf8 = text.data(using: .utf8) else { return }
            data = utf8
        case .data(let raw):
            data = raw
        @unknown default:
            return
        }

        guard let jsonObject = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] else {
            return
        }

        let action = jsonObject["action"] as? String
        let eventName = (jsonObject["event"] as? String) ?? (jsonObject["type"] as? String)
        let status = (jsonObject["status"] as? String) ?? "ok"
        let errorMessage = jsonObject["error"] as? String
        let idString = (jsonObject["id"] as? String) ?? (jsonObject["id"] as? Int).map(String.init)

        let payloadData: Data
        if let rawDataObj = jsonObject["data"] {
            if JSONSerialization.isValidJSONObject(rawDataObj) {
                payloadData = (try? JSONSerialization.data(withJSONObject: rawDataObj, options: [])) ?? Data("{}".utf8)
            } else if rawDataObj is NSNull {
                payloadData = Data("{}".utf8)
            } else {
                payloadData = (try? JSONSerialization.data(withJSONObject: rawDataObj, options: [.fragmentsAllowed])) ?? Data("{}".utf8)
            }
        } else {
            payloadData = data
        }

        // Complete pending RPC request if matched by explicit id or action fallback
        var wasResolvedByWaiter = false
        if let action {
            let envelope = AMRRPCEnvelope(
                action: action,
                event: eventName,
                type: jsonObject["type"] as? String,
                status: status,
                dataJSON: payloadData,
                error: errorMessage
            )
            wasResolvedByWaiter = resolvePendingWaiter(id: idString, action: action, envelope: envelope)
        }

        // Never decode an error envelope into live state models (`register_device` is handled via `device_auth_status`).
        if status == "error" && action != "register_device" {
            if !wasResolvedByWaiter {
                let errText = errorMessage?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !errText.isEmpty {
                    eventContinuation.yield(.serverError(action: action ?? eventName ?? "rpc", message: errText))
                }
            }
            return
        }
        if status == "cancelled" {
            eventContinuation.yield(.operationCancelled(action: action ?? eventName ?? ""))
            return
        }

        // Broadcast / state-sync dispatch
        let dispatchKey = eventName ?? action ?? ""
        await dispatchIncomingEvent(name: dispatchKey, data: payloadData, fullObject: jsonObject)
    }

    private func dispatchIncomingEvent(name: String, data: Data, fullObject: [String: Any]) async {
        let decoder = JSONDecoder()
        switch name {
        case "device_auth_status", "get_device_status":
            if let auth = try? decoder.decode(ClientDeviceAuth.self, from: data),
               let profile = currentProfile {
                if name == "device_auth_status",
                   isAwaitingRegistrationResponse,
                   !auth.authorized,
                   !auth.removed,
                   (auth.deviceSecret ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    break
                }
                await applyAuthRecord(auth, for: profile)
            }
        case "status_update", "status", "player_status", "player_state_changed":
            if let playerStatus = try? decoder.decode(PlayerStatus.self, from: data) {
                eventContinuation.yield(.statusUpdated(playerStatus))
            }
        case "track_changed":
            if let playerStatus = try? decoder.decode(PlayerStatus.self, from: data) {
                eventContinuation.yield(.trackChanged(playerStatus))
            }
        case "queue_updated", "queue", "queue_changed":
            if let queue = try? decoder.decode(PlaybackQueueInfo.self, from: data) {
                eventContinuation.yield(.queueUpdated(queue))
            }
        case "library_updated":
            eventContinuation.yield(.libraryUpdated)
        case "library_changed":
            if let change = try? decoder.decode(LibraryChangeEvent.self, from: data), !change.type.isEmpty {
                eventContinuation.yield(.libraryChanged(change))
            } else {
                eventContinuation.yield(.libraryUpdated)
            }
        case "playlists_updated":
            eventContinuation.yield(.playlistsUpdated)
        case "playlists_result":
            if let resp = try? decoder.decode(PlaylistsResponse.self, from: data) {
                eventContinuation.yield(.playlistsLoaded(resp.playlists))
            }
        case "albums_result":
            if let resp = try? decoder.decode(AlbumsResponse.self, from: data) {
                eventContinuation.yield(.albumsLoaded(resp.albums))
            }
        case "dsp_settings_updated", "dsp_preset_changed", "dsp_settings":
            if let dsp = try? decoder.decode(DSPSettingsState.self, from: data) {
                eventContinuation.yield(name == "dsp_preset_changed" ? .dspPresetChanged(dsp) : .dspSettingsUpdated(dsp))
            }
        case "room_acoustic_updated", "room_profile_updated", "room_acoustic_settings":
            if let room = try? decoder.decode(RoomAcousticState.self, from: data) {
                eventContinuation.yield(.roomAcousticUpdated(room))
            }
        case "late_night_drc_updated", "late_night_drc_settings":
            if let drc = try? decoder.decode(LateNightDRCState.self, from: data) {
                eventContinuation.yield(.lateNightDRCUpdated(drc))
            }
        case "mastering_restoration_updated", "mastering_restoration_settings":
            if let mastering = try? decoder.decode(MasteringRestorationState.self, from: data) {
                eventContinuation.yield(.masteringRestorationUpdated(mastering))
            }
        case "wled_settings_updated", "wled_updated", "wled_settings":
            if let wled = try? decoder.decode(WLEDSettings.self, from: data) {
                eventContinuation.yield(.wledUpdated(wled))
            }
        case "audio_devices_updated", "audio_device_changed", "audio_devices", "audio_devices_changed":
            if let devices = try? decoder.decode(AudioDevicesResponse.self, from: data) {
                eventContinuation.yield(.audioDevicesUpdated(devices))
            }
        case "signal_path_topology", "get_signal_path_topology", "set_signal_path_topology":
            if let topology = try? decoder.decode(SignalPathTopologyConfig.self, from: data) {
                eventContinuation.yield(.signalPathTopologyUpdated(topology))
            }
        case "ai_curator_settings":
            if let ai = try? decoder.decode(AICuratorSettings.self, from: data) {
                eventContinuation.yield(.aiCuratorUpdated(ai))
            }
        case "artwork_palette_updated":
            if let palette = try? decoder.decode(ArtworkPalette.self, from: data) {
                eventContinuation.yield(.artworkPaletteUpdated(palette))
            }
        case "spectral_rta", "rta_frame", "get_spectral_rta":
            if let levels = decodeSpectralRTABands(from: data) {
                eventContinuation.yield(.spectralRTA(levels))
            }
        case "spectral_analysis":
            if let info = try? decoder.decode(SpectralAnalysisInfo.self, from: data) {
                eventContinuation.yield(.spectralAnalysis(info))
            }
        case "cloud_sync_status":
            if let sync = try? decoder.decode(CloudSyncStatus.self, from: data) {
                eventContinuation.yield(.cloudSyncUpdated(sync))
            }
        case "account_status", "account_health":
            if let health = try? decoder.decode(AccountHealthStatus.self, from: data) {
                eventContinuation.yield(.accountStatusUpdated(health))
            }
        case "search_results":
            if let search = try? decoder.decode(SearchResponse.self, from: data) {
                eventContinuation.yield(.searchResults(search))
            }
        case "ai_curate_result":
            if let ai = try? decoder.decode(AICurateResult.self, from: data) {
                eventContinuation.yield(.aiCurateResult(ai))
            }
        case "sonic_bridge_result":
            if let bridge = try? decoder.decode(SonicBridgeResult.self, from: data) {
                eventContinuation.yield(.sonicBridgeResult(bridge))
            }
        case "toast", "notification":
            let dataDict = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any]
            let isRu = AMRLocalization.currentLanguage == .ru
            let localizedMsg: String? = {
                if isRu {
                    return (dataDict?["message_ru"] as? String)
                        ?? (dataDict?["message"] as? String)
                        ?? (fullObject["message_ru"] as? String)
                        ?? (fullObject["message"] as? String)
                } else {
                    return (dataDict?["message_en"] as? String)
                        ?? (dataDict?["message"] as? String)
                        ?? (fullObject["message_en"] as? String)
                        ?? (fullObject["message"] as? String)
                }
            }()
            if let message = localizedMsg?.trimmingCharacters(in: .whitespacesAndNewlines), !message.isEmpty {
                let title = (dataDict?["title"] as? String) ?? (fullObject["title"] as? String)
                eventContinuation.yield(.serverToast(title: title, message: message))
            }
        case "playlist_tracks":
            if let resp = try? decoder.decode(PlaylistTracksResponse.self, from: data) {
                eventContinuation.yield(.playlistTracksLoaded(resp))
            }
        case "user_token_status":
            if let status = try? decoder.decode(UserTokenStatus.self, from: data) {
                eventContinuation.yield(.userTokenStatusUpdated(status))
            }
        case "tv_library_config":
            if let cfg = try? decoder.decode(TVLibraryConfiguration.self, from: data) {
                eventContinuation.yield(.tvLibraryConfigUpdated(cfg))
            }
        case "share_access_qr":
            if let qr = try? decoder.decode(ShareAccessQRPayload.self, from: data) {
                eventContinuation.yield(.shareAccessQRUpdated(qr))
            }
        case "software_update_status",
             "get_software_update_status",
             "check_for_updates",
             "check_software_update",
             "install_software_update",
             "start_software_update":
            if let swStatus = try? decoder.decode(ServerSoftwareUpdateStatus.self, from: data) {
                eventContinuation.yield(.softwareUpdateStatusUpdated(swStatus))
            }
        case "set_stop_after_current", "toggle_stop_after_current", "stop_after_current":
            if let dict = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] {
                if let enabled = (dict["stop_after_current"] as? Bool) ?? (dict["enabled"] as? Bool) {
                    eventContinuation.yield(.stopAfterCurrentUpdated(enabled))
                }
            }
        case "step_volume", "amp_step_volume":
            if let dict = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] {
                let vol = (dict["volume"] as? NSNumber)?.intValue ?? (dict["amp_volume"] as? NSNumber)?.intValue
                let muted = (dict["muted"] as? Bool) ?? (dict["amp_muted"] as? Bool)
                if vol != nil || muted != nil {
                    eventContinuation.yield(.ampVolumeUpdated(volume: vol, muted: muted))
                }
            }
        case "set_amp_power", "toggle_amp_power":
            if let dict = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any],
               let powered = (dict["powered_on"] as? Bool) ?? (dict["amp_powered_on"] as? Bool) ?? (dict["on"] as? Bool) {
                eventContinuation.yield(.ampPowerUpdated(poweredOn: powered))
            }
        case "track_added_to_library":
            if let dict = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] {
                let rawName = (dict["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let rawId = (dict["id"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if !rawName.isEmpty || !rawId.isEmpty {
                    let artist = (dict["artist"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let album = (dict["album"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let numericId = (dict["track_id"] as? NSNumber)?.intValue ?? (dict["numeric_id"] as? NSNumber)?.intValue
                    let artwork = (dict["artwork"] as? String) ?? ""
                    let track = TrackInfo(
                        id: rawId,
                        numericId: numericId,
                        name: rawName,
                        artist: artist,
                        album: album,
                        artworkUrl: artwork,
                        isLocal: true,
                        inLibrary: true,
                        catalogId: rawId.isEmpty ? nil : rawId
                    )
                    eventContinuation.yield(.trackAddedToLibrary(track))
                }
            }
        case "normalization_policy":
            if let dict = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] {
                let sc = dict["sound_check_enabled"] as? Bool
                let lowVol = dict["low_volume_smart_norm_enabled"] as? Bool
                eventContinuation.yield(.normalizationPolicyUpdated(soundCheckEnabled: sc, lowVolSmartNormEnabled: lowVol))
            }
        case "", "pong", "ping", "register_device", "get_status", "music_app_lifecycle":
            break
        default:
            eventContinuation.yield(.unknown(event: name, rawJSON: data))
        }
    }

    private func decodeSpectralRTABands(from data: Data) -> [Double]? {
        if let direct = try? JSONDecoder().decode([Double].self, from: data) {
            return direct
        }
        if let obj = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any] {
            for key in ["rta_bands", "bands", "levels", "magnitudes", "rta"] {
                if let numbers = obj[key] as? [NSNumber] {
                    return numbers.map(\.doubleValue)
                }
            }
        }
        return nil
    }

    private func resolvePendingWaiter(id: String?, action: String, envelope: AMRRPCEnvelope) -> Bool {
        let matchedKey: String?
        if let id {
            matchedKey = pendingWaiters[id] != nil ? id : nil
        } else {
            matchedKey = pendingWaiters.values
                .filter { $0.action == action }
                .min(by: { $0.sequence < $1.sequence })?
                .id
        }

        guard let key = matchedKey, let waiter = pendingWaiters.removeValue(forKey: key) else {
            return false
        }
        waiter.timeoutTask.cancel()
        if envelope.status == "cancelled" {
            waiter.continuation.resume(throwing: AMRTransportError.requestCancelled(action: action))
        } else if envelope.status == "error" && action != "register_device" {
            waiter.continuation.resume(
                throwing: AMRTransportError.serverError(
                    action: action,
                    message: envelope.error ?? AMRLocalization.string(
                        "transport.error.server_default",
                        en: "Server returned an error",
                        ru: "Сервер вернул ошибку"
                    )
                )
            )
        } else {
            waiter.continuation.resume(returning: envelope)
        }
        return true
    }

    private func failPendingWaiter(id: String, error: Error) {
        guard let waiter = pendingWaiters.removeValue(forKey: id) else { return }
        waiter.timeoutTask.cancel()
        waiter.continuation.resume(throwing: error)
    }

    private func failAllPendingWaiters(error: Error) {
        let copy = pendingWaiters
        pendingWaiters.removeAll()
        for waiter in copy.values {
            waiter.timeoutTask.cancel()
            waiter.continuation.resume(throwing: error)
        }
    }

    private func encodeParamsDictionary(_ params: [String: AnyCodable]) throws -> Any {
        let data = try JSONEncoder().encode(params)
        return try JSONSerialization.jsonObject(with: data, options: [])
    }
}

private final class WebSocketSessionDelegateProxy: NSObject, URLSessionWebSocketDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private weak var owner: AMRWebSocketClient?

    func bind(to client: AMRWebSocketClient?) {
        lock.withLock { owner = client }
    }

    private func currentOwner() -> AMRWebSocketClient? {
        lock.withLock { owner }
    }

    func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didOpenWithProtocol protocol: String?
    ) {
        guard let client = currentOwner() else { return }
        Task { await client.handleWebSocketOpened(task: webSocketTask) }
    }

    func urlSession(
        _ session: URLSession,
        webSocketTask: URLSessionWebSocketTask,
        didCloseWith closeCode: URLSessionWebSocketTask.CloseCode,
        reason: Data?
    ) {
        guard let client = currentOwner() else { return }
        Task { await client.handleWebSocketClosed(task: webSocketTask, closeCode: closeCode, reason: reason) }
    }
}
