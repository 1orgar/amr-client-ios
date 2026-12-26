import Foundation

/// Connection lifecycle state exposed by any `AMRTransportProtocol` backend.
public enum AMRConnectionState: Sendable, Equatable {
    case disconnected
    case connecting(HostProfile)
    case authenticating(HostProfile)
    case awaitingApproval(HostProfile, auth: ClientDeviceAuth)
    case connected(HostProfile)
    case reconnecting(HostProfile, attempt: Int, nextRetryAt: Date)
    case failed(HostProfile?, message: String)
    case demo
}

/// Transport and RPC error space shared across WebSocket, HTTP, and Demo transports.
public enum AMRTransportError: Error, LocalizedError, Sendable, Equatable {
    case invalidURL
    case notConnected
    case unauthorized(String?)
    case serverError(action: String, message: String)
    case requestCancelled(action: String)
    case timeout(action: String)
    case invalidResponse(String)
    case transportClosed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL:
            return AMRLocalization.string("transport.error.invalid_url", en: "Invalid server URL.", ru: "Некорректный адрес сервера.")
        case .notConnected:
            return AMRLocalization.string("transport.error.not_connected", en: "Not connected to AMR server.", ru: "Нет подключения к серверу AMR.")
        case .unauthorized(let detail):
            return detail ?? AMRLocalization.string("transport.error.unauthorized", en: "Device authorization required.", ru: "Требуется авторизация устройства на Mac.")
        case .serverError(_, let message):
            return message
        case .requestCancelled:
            return AMRLocalization.string(
                "transport.error.cancelled_clean",
                en: "Request was cancelled.",
                ru: "Запрос отменён."
            )
        case .timeout:
            return AMRLocalization.string(
                "transport.error.timeout_clean",
                en: "AMR server did not respond in time.",
                ru: "Сервер AMR не ответил вовремя."
            )
        case .invalidResponse(let detail):
            return AMRLocalization.format(
                "transport.error.invalid_response",
                en: "Invalid server response: %@",
                ru: "Некорректный ответ сервера: %@",
                detail
            )
        case .transportClosed(let detail):
            return AMRLocalization.format(
                "transport.error.closed",
                en: "Connection closed: %@",
                ru: "Соединение закрыто: %@",
                detail
            )
        }
    }
}

/// Decoded RPC response envelope matching AMRMac's `{action, status, data, error}` contract.
public struct AMRRPCEnvelope: Sendable {
    public let action: String
    public let event: String?
    public let type: String?
    public let status: String
    public let dataJSON: Data
    public let error: String?

    public init(
        action: String,
        event: String? = nil,
        type: String? = nil,
        status: String = "ok",
        dataJSON: Data = Data("{}".utf8),
        error: String? = nil
    ) {
        self.action = action
        self.event = event
        self.type = type
        self.status = status
        self.dataJSON = dataJSON
        self.error = error
    }

    public func decode<T: Decodable>(_ type: T.Type) throws -> T {
        let decoder = JSONDecoder()
        return try decoder.decode(type, from: dataJSON)
    }

    /// Decodes large catalog payloads on a background executor so `@MainActor` UI scrolling stays smooth.
    public func decodeOffMainThread<T: Decodable & Sendable>(_ type: T.Type) async throws -> T {
        let payload = dataJSON
        return try await Task.detached(priority: .userInitiated) {
            try JSONDecoder().decode(T.self, from: payload)
        }.value
    }

    public static func encoding<T: Encodable>(_ value: T, action: String, status: String = "ok") throws -> AMRRPCEnvelope {
        let data = try JSONEncoder().encode(value)
        return AMRRPCEnvelope(action: action, status: status, dataJSON: data)
    }
}

public struct LibraryChangeEvent: Codable, Sendable, Equatable {
    public var status: String?
    public var type: String
    public var deletedCount: Int?
    public var playlistDeleted: Bool?
    public var id: String?
    public var catalogId: String?
    public var name: String?
    public var localName: String?
    public var artist: String?
    public var album: String?

    enum CodingKeys: String, CodingKey {
        case status, type, id, name, artist, album
        case deletedCount = "deleted_count"
        case playlistDeleted = "playlist_deleted"
        case catalogId = "catalog_id"
        case localName = "local_name"
    }

    public init(
        status: String? = nil,
        type: String = "",
        deletedCount: Int? = nil,
        playlistDeleted: Bool? = nil,
        id: String? = nil,
        catalogId: String? = nil,
        name: String? = nil,
        localName: String? = nil,
        artist: String? = nil,
        album: String? = nil
    ) {
        self.status = status
        self.type = type
        self.deletedCount = deletedCount
        self.playlistDeleted = playlistDeleted
        self.id = id
        self.catalogId = catalogId
        self.name = name
        self.localName = localName
        self.artist = artist
        self.album = album
    }
}

/// Typed stream events pushed from AMRMac WebSocket or generated by Demo mode.
public enum AMRIncomingEvent: Sendable {
    case connectionStateChanged(AMRConnectionState)
    case deviceAuthUpdated(ClientDeviceAuth)
    case deviceRegistrationSpoofRejected(ClientDeviceAuth)
    case statusUpdated(PlayerStatus)
    case trackChanged(PlayerStatus)
    case queueUpdated(PlaybackQueueInfo)
    case libraryUpdated
    case libraryChanged(LibraryChangeEvent)
    case trackAddedToLibrary(TrackInfo)
    case playlistsUpdated
    case playlistsLoaded([PlaylistInfo])
    case playlistTracksLoaded(PlaylistTracksResponse)
    case albumsLoaded([AlbumInfo])
    case dspSettingsUpdated(DSPSettingsState)
    case dspPresetChanged(DSPSettingsState)
    case roomAcousticUpdated(RoomAcousticState)
    case lateNightDRCUpdated(LateNightDRCState)
    case masteringRestorationUpdated(MasteringRestorationState)
    case wledUpdated(WLEDSettings)
    case audioDevicesUpdated(AudioDevicesResponse)
    case signalPathTopologyUpdated(SignalPathTopologyConfig)
    case aiCuratorUpdated(AICuratorSettings)
    case artworkPaletteUpdated(ArtworkPalette)
    case spectralRTA([Double])
    case spectralAnalysis(SpectralAnalysisInfo)
    case cloudSyncUpdated(CloudSyncStatus)
    case accountStatusUpdated(AccountHealthStatus)
    case userTokenStatusUpdated(UserTokenStatus)
    case tvLibraryConfigUpdated(TVLibraryConfiguration)
    case shareAccessQRUpdated(ShareAccessQRPayload)
    case softwareUpdateStatusUpdated(ServerSoftwareUpdateStatus)
    case stopAfterCurrentUpdated(Bool)
    case ampVolumeUpdated(volume: Int?, muted: Bool?)
    case ampPowerUpdated(poweredOn: Bool)
    case normalizationPolicyUpdated(soundCheckEnabled: Bool?, lowVolSmartNormEnabled: Bool?)
    case operationCancelled(action: String)
    case searchResults(SearchResponse)
    case aiCurateResult(AICurateResult)
    case sonicBridgeResult(SonicBridgeResult)
    case serverToast(title: String?, message: String)
    case serverError(action: String, message: String)
    case unknown(event: String, rawJSON: Data)
}

/// Payload used when registering the iOS/iPadOS client on connect (`register_device`).
public struct AMRClientRegistrationInfo: Sendable, Equatable {
    public let deviceId: String
    public let deviceName: String
    public let deviceType: AMRClientDeviceType
    public let lockScreenControls: Bool
    public let inviteToken: String?
    public let deviceSecret: String?

    public init(
        deviceId: String,
        deviceName: String,
        deviceType: AMRClientDeviceType = .mobile,
        lockScreenControls: Bool = false,
        inviteToken: String? = nil,
        deviceSecret: String? = nil
    ) {
        self.deviceId = deviceId
        self.deviceName = deviceName
        self.deviceType = deviceType
        self.lockScreenControls = lockScreenControls
        self.inviteToken = inviteToken
        self.deviceSecret = deviceSecret
    }
}

/// Abstract transport interface enabling seamless switching between LAN WebSocket,
/// future E2EE Cloud Relay, and App Store Review Demo Mode.
public protocol AMRTransportProtocol: AnyObject, Sendable {
    var isDemo: Bool { get }
    var activeProfile: HostProfile? { get async }
    var isImmediatelyReadyForCommands: Bool { get async }
    var events: AsyncStream<AMRIncomingEvent> { get }

    func connect(to profile: HostProfile, registration: AMRClientRegistrationInfo) async
    func disconnect() async
    func reconnectNow() async
    func ensureHealthyConnectionOnWake() async
    func updateRegistration(_ registration: AMRClientRegistrationInfo) async
    func send(action: String, params: [String: AnyCodable]) async throws
    func request(action: String, params: [String: AnyCodable], timeout: Duration) async throws -> AMRRPCEnvelope
    func fetchHTTPData(pathAndQuery: String) async throws -> Data
    func postHTTPData(pathAndQuery: String, contentType: String, additionalHeaders: [String: String], body: Data) async throws -> Data
    func resolveAuthenticatedEndpoint(pathOrURL: String) async -> (url: URL, headers: [String: String])?
}

public extension AMRTransportProtocol {
    var isImmediatelyReadyForCommands: Bool {
        get async { true }
    }

    func ensureHealthyConnectionOnWake() async {}
    func send(action: String) async throws {
        try await send(action: action, params: [:])
    }

    func request(action: String, params: [String: AnyCodable] = [:]) async throws -> AMRRPCEnvelope {
        try await request(action: action, params: params, timeout: .seconds(15))
    }

    func postHTTPData(pathAndQuery: String, contentType: String, additionalHeaders: [String: String] = [:], body: Data) async throws -> Data {
        throw AMRTransportError.invalidURL
    }

    func resolveAuthenticatedEndpoint(pathOrURL: String) async -> (url: URL, headers: [String: String])? {
        let trimmed = pathOrURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://"), let url = URL(string: trimmed) {
            return (url, [:])
        }
        return nil
    }
}
