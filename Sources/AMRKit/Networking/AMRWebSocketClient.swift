import Foundation
import Network

/// Native WebSocket + HTTP LAN transport talking directly to AMRMac (`WebSocketServer`).
public actor AMRWebSocketClient: AMRTransportProtocol {
    public nonisolated let isDemo: Bool = false
    public nonisolated let events: AsyncStream<AMRIncomingEvent>

    private let eventContinuation: AsyncStream<AMRIncomingEvent>.Continuation
    private let httpClient: AMRHTTPClient
    private let delegateProxy = WebSocketSessionDelegateProxy()
    private let session: URLSession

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
    private var receiveTask: Task<Void, Never>?
    private var heartbeatTask: Task<Void, Never>?
    private var reconnectTask: Task<Void, Never>?
    private var pathMonitor: NWPathMonitor?

    private var isManualDisconnect = false
    private var reconnectAttempt = 0
    private var nextSequenceNumber: Int = 1
    private var lastAuthTimestamp: Date = .distantPast

    private struct PendingWaiter {
        let id: String
        let sequence: Int
        let action: String
        let continuation: CheckedContinuation<AMRRPCEnvelope, Error>
        let timeoutTask: Task<Void, Never>
    }

    private var pendingWaiters: [String: PendingWaiter] = [:]

    public init(httpClient: AMRHTTPClient = AMRHTTPClient()) {
        self.httpClient = httpClient
        var continuation: AsyncStream<AMRIncomingEvent>.Continuation!
        self.events = AsyncStream<AMRIncomingEvent> { cont in
            continuation = cont
        }
        self.eventContinuation = continuation

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 15
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config, delegate: delegateProxy, delegateQueue: nil)
        delegateProxy.bind(to: self)

        Task { [weak self] in
            await self?.startPathMonitor()
        }
    }

    deinit {
        pathMonitor?.cancel()
        eventContinuation.finish()
    }

    public var activeProfile: HostProfile? {
        currentProfile
    }

    public func connect(to profile: HostProfile, registration: AMRClientRegistrationInfo) async {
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
        reconnectAttempt = 0
        reconnectTask?.cancel()
        reconnectTask = nil
        teardownSocket(
            error: AMRTransportError.transportClosed(
                AMRLocalization.string("transport.closed.by_user", en: "Disconnected by user", ru: "Отключено пользователем")
            )
        )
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

    public func updateRegistration(_ registration: AMRClientRegistrationInfo) async {
        registrationInfo = registration
    }

    public func send(action: String, params: [String: AnyCodable]) async throws {
        guard let socketTask else {
            throw AMRTransportError.notConnected
        }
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
            throw AMRTransportError.invalidResponse("Failed to encode JSON payload")
        }
        try await socketTask.send(.string(text))
    }

    public func request(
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
            throw AMRTransportError.invalidResponse("Failed to encode JSON payload")
        }

        return try await withCheckedThrowingContinuation { continuation in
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
            let isSameHost: Bool = {
                guard let profile = currentProfile else { return false }
                return url.host?.caseInsensitiveCompare(profile.effectiveHost) == .orderedSame
                    || url.host?.caseInsensitiveCompare(profile.host) == .orderedSame
            }()
            let headers = isSameHost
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
        delegateProxy.bind(to: self)
        teardownSocket(error: AMRTransportError.transportClosed("Reconnecting"))

        guard let wsURL = profile.webSocketURL else {
            connectionState = .failed(profile, message: AMRTransportError.invalidURL.localizedDescription)
            return
        }

        connectionState = .connecting(profile)
        var request = URLRequest(url: wsURL)
        request.timeoutInterval = 15
        // Deliberately omit Origin header so native LAN clients connect cleanly to AMRMac.

        let task = session.webSocketTask(with: request)
        self.socketTask = task
        task.maximumMessageSize = 32 * 1024 * 1024
        task.resume()

        startReceiveLoop(for: task)
    }

    private func teardownSocket(error: Error) {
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
        reconnectAttempt = 0
        connectionState = .authenticating(profile)
        startHeartbeatLoop()
        await performDeviceRegistration(profile: profile, registration: registration)
    }

    fileprivate func handleWebSocketClosed(
        task: URLSessionWebSocketTask,
        closeCode: URLSessionWebSocketTask.CloseCode,
        reason: Data?
    ) async {
        guard socketTask === task else { return }
        let message = reason.flatMap { String(data: $0, encoding: .utf8) } ?? "Socket closed (\(closeCode.rawValue))"
        handleDisconnect(reason: message)
    }

    private func performDeviceRegistration(profile: HostProfile, registration: AMRClientRegistrationInfo) async {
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

        do {
            let envelope = try await request(action: "register_device", params: params, timeout: .seconds(12))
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
            await applyAuthRecord(auth, for: profile)
        } catch let decodingError as DecodingError {
            if !isManualDisconnect {
                teardownSocket(error: decodingError)
                connectionState = .failed(profile, message: decodingError.localizedDescription)
            }
        } catch {
            if !isManualDisconnect {
                connectionState = .failed(profile, message: error.localizedDescription)
                scheduleReconnect()
            }
        }
    }

    private func applyAuthRecord(_ auth: ClientDeviceAuth, for profile: HostProfile) async {
        eventContinuation.yield(.deviceAuthUpdated(auth))
        if auth.removed {
            connectionState = .failed(
                profile,
                message: AMRLocalization.string(
                    "auth.device_removed",
                    en: "This device was removed from the Mac server.",
                    ru: "Это устройство удалено из списка разрешённых на Mac."
                )
            )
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
            connectionState = .connected(profile)
        } else {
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
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled, let self else { return }
                await self.sendPingTick()
            }
        }
    }

    private func sendPingTick() async {
        guard let socketTask else { return }
        socketTask.sendPing { [weak self] error in
            if let error {
                Task { [weak self] in
                    await self?.handleDisconnect(reason: error.localizedDescription)
                }
            }
        }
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
        let backoffSeconds = min(15.0, pow(2.0, Double(min(reconnectAttempt - 1, 4))))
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
            Task { [weak self] in
                await self?.handleNetworkReachableAgain()
            }
        }
        monitor.start(queue: DispatchQueue.global(qos: .utility))
    }

    private func handleNetworkReachableAgain() async {
        guard !isManualDisconnect, let profile = currentProfile else { return }
        if case .reconnecting = connectionState {
            reconnectAttempt = 0
            reconnectTask?.cancel()
            reconnectTask = nil
            await openSocket(for: profile)
        }
    }

    // MARK: - Incoming Frame Decoding

    private func handleIncomingMessage(_ message: URLSessionWebSocketTask.Message, from task: URLSessionWebSocketTask) async {
        guard socketTask === task else { return }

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
            payloadData = (try? JSONSerialization.data(withJSONObject: rawDataObj, options: [])) ?? Data("{}".utf8)
        } else {
            payloadData = data
        }

        // Complete pending RPC request if matched by explicit id or action fallback
        if let action {
            let envelope = AMRRPCEnvelope(
                action: action,
                event: eventName,
                type: jsonObject["type"] as? String,
                status: status,
                dataJSON: payloadData,
                error: errorMessage
            )
            if resolvePendingWaiter(id: idString, action: action, envelope: envelope) {
                // Continue dispatching important auth/status push events when needed
            }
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
        case "library_updated", "library_changed":
            eventContinuation.yield(.libraryUpdated)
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
            if let message = fullObject["message"] as? String {
                let title = fullObject["title"] as? String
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
            for key in ["bands", "levels", "magnitudes", "rta"] {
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
