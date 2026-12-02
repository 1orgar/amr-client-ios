import CoreGraphics
import Foundation
import Observation

/// Central `@MainActor` coordinator managing host lifecycle, authentication,
/// offline per-host library caching, PLL scrubber state, and App Store Demo Mode.
@MainActor
@Observable
public final class AMRSessionStore {
    public typealias TransportFactory = @Sendable (_ isDemo: Bool) -> any AMRTransportProtocol

    // MARK: - Subsystems

    public let identityStore: KeychainIdentityStore
    public let hostProfileStore: HostProfileStore
    public let libraryCacheStore: LibraryCacheStore
    public let artworkCacheManager: ArtworkCacheManager
    public let bonjourService: BonjourDiscoveryService

    private let transportFactory: TransportFactory

    // MARK: - Connection & Identity State

    public private(set) var connectionState: AMRConnectionState = .disconnected
    public private(set) var activeHostProfile: HostProfile?
    public private(set) var savedProfiles: [HostProfile] = []
    public private(set) var deviceAuth: ClientDeviceAuth?
    public private(set) var deviceId: String = ""
    public private(set) var deviceName: String
    public let deviceType: AMRClientDeviceType
    public var preferLockScreenControls: Bool = true
    public var preferHardwareVolumeControls: Bool = false
    public var uiLanguageRevision: Int = 0
    public private(set) var isInitialStartupComplete: Bool = false

    // MARK: - Live Playback & Catalog State

    public private(set) var playerStatus: PlayerStatus = PlayerStatus()
    public private(set) var ambientRGB: [[Int]] = defaultAmbientRGB {
        didSet {
            if ambientRGB != oldValue {
                syncWLEDPaletteIfEnabled(ambientRGB)
            }
        }
    }
    public private(set) var currentTrackBooklet: BookletInfo?
    public private(set) var currentMotionArtworkURL: URL?
    public private(set) var currentMotionArtworkHeaders: [String: String] = [:]
    public var scrubberClock: ScrubberClockEngine = ScrubberClockEngine()
    public private(set) var queue: PlaybackQueueInfo = PlaybackQueueInfo()
    public private(set) var playlists: [PlaylistInfo] = []
    public private(set) var playlistTracksByKey: [String: [TrackInfo]] = [:]
    public private(set) var artists: [ArtistInfo] = []
    public private(set) var albums: [AlbumInfo] = []
    public private(set) var songs: [TrackInfo] = []
    public private(set) var recentTracks: [TrackInfo] = []
    public private(set) var recentAlbums: [AlbumInfo] = []
    public private(set) var stations: [StationInfo] = []
    public private(set) var catalogCharts: [TrackInfo] = []
    public private(set) var exploreFeed: ExploreFeedResponse?
    public private(set) var tvLibraryConfig: TVLibraryConfiguration = TVLibraryConfiguration()
    public private(set) var isDuckingActive: Bool = false

    // MARK: - DSP, Acoustic & Hardware Telemetry

    public private(set) var dspSettings: DSPSettingsState?
    public private(set) var roomAcousticState: RoomAcousticState?
    public private(set) var lateNightDRC: LateNightDRCState?
    public private(set) var masteringRestoration: MasteringRestorationState?
    public private(set) var audioDevices: AudioDevicesResponse?
    public private(set) var dlnaDiscoveryStatus: DLNADiscoveryStatus = DLNADiscoveryStatus()
    public private(set) var localDMRStatus: LocalDMRStatus = LocalDMRStatus()
    public private(set) var wledSettings: WLEDSettings?
    public private(set) var aiCuratorSettings: AICuratorSettings?
    public private(set) var rtaLevels: [Double] = Array(repeating: 0.05, count: 32)
    public private(set) var accountStatus: AccountHealthStatus?
    public private(set) var userTokenStatus: UserTokenStatus?
    public private(set) var cloudSyncStatus: CloudSyncStatus?
    public private(set) var serverInfo: ServerInfoResponse?
    public private(set) var shareAccessQR: ShareAccessQRPayload?

    // MARK: - Alerts / Transients

    public var bannerError: String?
    public var toastMessage: String?

    private static let defaultAmbientRGB: [[Int]] = [
        [46, 36, 86],
        [28, 56, 110],
        [82, 34, 72],
        [22, 72, 96]
    ]

    private var activeTransport: (any AMRTransportProtocol)?
    private var eventStreamTask: Task<Void, Never>?
    private var hydrationTask: Task<Void, Never>?
    private var paletteTask: Task<Void, Never>?
    private var lastRequestedPaletteURL: String?
    private var lastServerVisionURL: String?
    private var bookletCheckTask: Task<Void, Never>?
    private var lastBookletCheckKey: String?
    private var bookletCache: [String: BookletInfo] = [:]
    private var motionCheckTask: Task<Void, Never>?
    private var lastMotionCheckKey: String?
    private var motionURLCache: [String: String] = [:]
    private var repeatSequence: Int = 1
    private var activeRTAConsumers: Set<UUID> = []
    private var rtaPollingTask: Task<Void, Never>?
    private var volumeThrottleTask: Task<Void, Never>?
    private var lastVolumeSendAt: ContinuousClock.Instant?
    private var pendingThrottledVolume: Int?
    private var preSoftMuteVolume: Int = 50
    private var lastFullHydrationHostId: String?
    private var lastFullHydrationAt: Date?

    public init(
        deviceName: String = "iPhone",
        deviceType: AMRClientDeviceType = .mobile,
        identityStore: KeychainIdentityStore = KeychainIdentityStore(),
        hostProfileStore: HostProfileStore = HostProfileStore(),
        libraryCacheStore: LibraryCacheStore = LibraryCacheStore(),
        artworkCacheManager: ArtworkCacheManager = .shared,
        bonjourService: BonjourDiscoveryService? = nil,
        transportFactory: @escaping TransportFactory = { isDemo in
            isDemo ? DemoAMRTransport() : AMRWebSocketClient()
        }
    ) {
        self.deviceName = deviceName
        self.deviceType = deviceType
        self.identityStore = identityStore
        self.hostProfileStore = hostProfileStore
        self.libraryCacheStore = libraryCacheStore
        self.artworkCacheManager = artworkCacheManager
        self.bonjourService = bonjourService ?? BonjourDiscoveryService()
        self.transportFactory = transportFactory
    }

    // MARK: - Derived Properties

    public var isDemoMode: Bool {
        if case .demo = connectionState { return true }
        return activeTransport?.isDemo == true
    }

    public var shouldShowWelcome: Bool {
        switch connectionState {
        case .disconnected, .failed:
            return activeHostProfile == nil
        case .connecting, .authenticating, .awaitingApproval, .connected, .reconnecting, .demo:
            return false
        }
    }

    public var currentTransport: (any AMRTransportProtocol)? {
        activeTransport
    }

    public var hasCurrentTrackBooklet: Bool {
        currentTrackBooklet?.isAvailable == true
    }

    public var isAICuratorEnabled: Bool {
        aiCuratorSettings?.enabled ?? isDemoMode
    }

    // MARK: - Startup & Host Connection

    public func bootstrapOnLaunch() async {
        do {
            self.deviceId = try await identityStore.deviceId()
            if let customName = try await identityStore.customDeviceName(), !customName.isEmpty {
                self.deviceName = customName
            }
        } catch {
            self.deviceId = UUID().uuidString.lowercased()
        }

        self.preferLockScreenControls = await hostProfileStore.preferLockScreenControls()
        self.preferHardwareVolumeControls = await hostProfileStore.preferHardwareVolumeControls()
        self.savedProfiles = await hostProfileStore.loadProfiles()

        // First launch: no active host saved -> stay cleanly on Welcome screen (do NOT auto-start Bonjour).
        if let lastHost = await hostProfileStore.activeProfile() {
            await connect(to: lastHost, inviteToken: nil)
        }

        self.isInitialStartupComplete = true
    }

    public func connect(to profile: HostProfile, inviteToken: String? = nil) async {
        bonjourService.stopBrowsing()
        bannerError = nil

        if deviceId.isEmpty {
            self.deviceId = (try? await identityStore.deviceId()) ?? UUID().uuidString.lowercased()
        }

        var updated = profile
        updated.lastConnectedAt = Date()
        let persisted = await hostProfileStore.upsert(updated)
        await hostProfileStore.setLastActiveHostId(persisted.id)
        self.savedProfiles = await hostProfileStore.loadProfiles()
        self.activeHostProfile = persisted
        self.deviceAuth = nil

        if let cached = await libraryCacheStore.loadSnapshot(for: persisted.id) {
            applyCachedSnapshot(cached)
        }

        let storedSecret = try? await identityStore.deviceSecret(for: persisted.id)
        let registration = AMRClientRegistrationInfo(
            deviceId: deviceId,
            deviceName: deviceName,
            deviceType: deviceType,
            lockScreenControls: preferLockScreenControls,
            inviteToken: inviteToken,
            deviceSecret: storedSecret
        )

        await teardownTransport()

        let transport = transportFactory(false)
        self.activeTransport = transport
        listenToEvents(from: transport)
        await transport.connect(to: persisted, registration: registration)
    }

    public func connect(invite: ParsedQRInvite) async {
        if invite.kind == .cloudRelay {
            bannerError = AMRLocalization.string(
                "relay.not_supported_yet",
                en: "Encrypted Cloud Relay links will be enabled once your Mac runs AMR Server v4.0. On this LAN, scan the local QR code.",
                ru: "Ссылки облачного Relay заработают с выходом AMR Server v4.0 на Mac. В локальной сети отсканируйте локальный QR-код."
            )
            return
        }
        await connect(to: invite.toHostProfile(), inviteToken: invite.inviteToken)
    }

    public func connectManual(address: String, port: Int = 8080, name: String? = nil) async {
        do {
            var invite = try QRInviteParser.parse(address)
            let validPort = (1...65535).contains(port) ? port : 8080
            if validPort != 8080 && !QRInviteParser.hasExplicitPort(in: address) {
                invite.port = validPort
            }
            if let name, !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                invite.displayName = name.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            await connect(invite: invite)
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func startDemoMode() async {
        bonjourService.stopBrowsing()
        bannerError = nil
        await teardownTransport()

        if deviceId.isEmpty {
            self.deviceId = (try? await identityStore.deviceId()) ?? UUID().uuidString.lowercased()
        }

        let demoProfile = HostProfile(
            id: "amr-demo-mac",
            displayName: "Studio Mac Pro (Demo)",
            host: "127.0.0.1",
            port: 8080,
            resolvedIP: "127.0.0.1",
            mDNSHostname: "studio-mac-pro.local",
            serverVersion: "3.0.1-demo"
        )
        self.activeHostProfile = demoProfile
        self.deviceAuth = nil
        clearTransientCatalogState()

        let registration = AMRClientRegistrationInfo(
            deviceId: deviceId,
            deviceName: deviceName,
            deviceType: deviceType,
            lockScreenControls: preferLockScreenControls
        )

        let transport = transportFactory(true)
        self.activeTransport = transport
        listenToEvents(from: transport)
        await transport.connect(to: demoProfile, registration: registration)
        await hydrateCatalogAndTelemetry()
    }

    public func exitDemoMode() async {
        await disconnectAndReturnToWelcome()
    }

    public func disconnectAndReturnToWelcome() async {
        await teardownTransport()
        await hostProfileStore.setLastActiveHostId(nil)
        activeHostProfile = nil
        deviceAuth = nil
        connectionState = .disconnected
        scrubberClock.reset()
        playerStatus = PlayerStatus()
        clearTransientCatalogState()
    }

    public func reconnectNow() async {
        await activeTransport?.reconnectNow()
    }

    public func forgetHost(_ profile: HostProfile) async {
        if activeHostProfile?.id == profile.id {
            await disconnectAndReturnToWelcome()
        }
        await hostProfileStore.remove(id: profile.id)
        try? await identityStore.removeDeviceSecret(for: profile.id)
        try? await libraryCacheStore.clearSnapshot(for: profile.id)
        savedProfiles = await hostProfileStore.loadProfiles()
    }

    public func handleScenePhaseActive() async {
        guard let activeTransport else { return }
        switch connectionState {
        case .reconnecting:
            await activeTransport.reconnectNow()
        case .connected, .awaitingApproval:
            if let envelope = try? await activeTransport.request(action: "get_status", params: [:]),
               let freshStatus = try? envelope.decode(PlayerStatus.self) {
                applyPlayerStatus(freshStatus, trackChanged: false)
            }
        default:
            break
        }
    }

    public func updateDeviceName(_ newName: String) async {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        deviceName = trimmed
        try? await identityStore.setCustomDeviceName(trimmed)

        if let activeTransport, let host = activeHostProfile {
            let secret = try? await identityStore.deviceSecret(for: host.id)
            let updatedReg = AMRClientRegistrationInfo(
                deviceId: deviceId,
                deviceName: trimmed,
                deviceType: deviceType,
                lockScreenControls: preferLockScreenControls,
                deviceSecret: secret
            )
            await activeTransport.updateRegistration(updatedReg)
            if !isDemoMode {
                _ = try? await activeTransport.request(
                    action: "update_device_settings",
                    params: [
                        "device_id": .string(deviceId),
                        "device_name": .string(trimmed)
                    ]
                )
            }
        }
    }

    public func updateLockScreenControls(_ enabled: Bool) async {
        preferLockScreenControls = enabled
        await hostProfileStore.setPreferLockScreenControls(enabled)
        guard let activeTransport, let host = activeHostProfile else { return }
        let secret = try? await identityStore.deviceSecret(for: host.id)
        let updatedReg = AMRClientRegistrationInfo(
            deviceId: deviceId,
            deviceName: deviceName,
            deviceType: deviceType,
            lockScreenControls: enabled,
            deviceSecret: secret
        )
        await activeTransport.updateRegistration(updatedReg)
        if !isDemoMode {
            if let env = try? await activeTransport.request(
                action: "update_device_settings",
                params: [
                    "device_id": .string(deviceId),
                    "lock_screen_controls": .bool(enabled)
                ]
            ), let updatedAuth = try? env.decode(ClientDeviceAuth.self) {
                self.deviceAuth = updatedAuth
            } else {
                self.deviceAuth?.lockScreenControls = enabled
            }
        } else {
            self.deviceAuth?.lockScreenControls = enabled
        }
    }

    public func updateHardwareVolumeControls(_ enabled: Bool) async {
        preferHardwareVolumeControls = enabled
        await hostProfileStore.setPreferHardwareVolumeControls(enabled)
    }

    public func setLanguagePreference(_ preference: AMRLanguagePreference) {
        AMRLocalization.languagePreference = preference
        uiLanguageRevision &+= 1
    }

    // MARK: - Cloud Catalog (Apple Music) Authorization

    public var isCloudCatalogAuthorized: Bool {
        if let ut = userTokenStatus, ut.hasUserToken {
            return true
        }
        if let acc = accountStatus {
            return acc.isAccountsMatched || acc.status == "synchronized" || acc.status == "healthy"
        }
        return false
    }

    public func refreshCloudCatalogAuth(force: Bool = true) async {
        guard let transport = activeTransport else { return }
        let accParams: [String: AnyCodable] = force ? ["refresh": .bool(true)] : [:]
        async let accEnv = try? transport.request(action: "get_account_status", params: accParams)
        async let tokEnv = try? transport.request(action: "get_user_token_status")
        async let syncEnv = try? transport.request(action: "get_cloud_sync_status")

        if let acc = try? await accEnv?.decode(AccountHealthStatus.self) {
            self.accountStatus = acc
        }
        if let tok = try? await tokEnv?.decode(UserTokenStatus.self) {
            self.userTokenStatus = tok
        }
        if let sy = try? await syncEnv?.decode(CloudSyncStatus.self) {
            self.cloudSyncStatus = sy
        }
    }

    public func fetchAppleMusicDeveloperToken() async throws -> String {
        guard let transport = activeTransport else { throw AMRTransportError.notConnected }
        let env = try await transport.request(action: "get_developer_token")
        struct DevTokenResponse: Decodable { let token: String }
        if let decoded = try? env.decode(DevTokenResponse.self) {
            let trimmed = decoded.token.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty { return trimmed }
        }
        throw AMRTransportError.invalidResponse(
            AMRLocalization.string(
                "cloud_auth.dev_token_unavailable",
                en: "Developer token unavailable",
                ru: "Токен разработчика недоступен"
            )
        )
    }

    public func prepareCloudCatalogAuthRedirectURL() async throws -> URL {
        guard let transport = activeTransport else { throw AMRTransportError.notConnected }
        guard let host = activeHostProfile else { throw AMRTransportError.notConnected }
        let env = try await transport.request(action: "prepare_apple_auth_redirect")
        struct RedirectResponse: Decodable {
            let inviteToken: String
            enum CodingKeys: String, CodingKey { case inviteToken = "invite_token" }
        }
        let invite = try env.decode(RedirectResponse.self).inviteToken.trimmingCharacters(in: .whitespacesAndNewlines)
        var components = URLComponents()
        components.scheme = host.isTLS ? "https" : "http"
        components.host = host.effectiveHost
        components.port = host.port
        components.path = "/"
        if !invite.isEmpty {
            components.queryItems = [URLQueryItem(name: "invite", value: invite)]
        }
        guard let url = components.url else { throw AMRTransportError.invalidURL }
        return url
    }

    public func submitCloudCatalogUserToken(_ userToken: String) async throws {
        guard let transport = activeTransport else { throw AMRTransportError.notConnected }
        let trimmed = userToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let env = try await transport.request(
            action: "set_user_token",
            params: ["user_token": .string(trimmed)]
        )
        if let decoded = try? env.decode(UserTokenStatus.self) {
            self.userTokenStatus = decoded
        } else {
            self.userTokenStatus = UserTokenStatus(hasUserToken: true, storefront: userTokenStatus?.storefront ?? "us")
        }
        await refreshCloudCatalogAuth(force: true)
        await refreshPlaylists()
        await refreshLibrarySections()
        if let ex = try? await transport.request(action: "get_explore").decode(ExploreFeedResponse.self) {
            self.exploreFeed = ex
        }
    }

    public func signOutCloudCatalog() async throws {
        guard let transport = activeTransport else { throw AMRTransportError.notConnected }
        let env = try await transport.request(
            action: "set_user_token",
            params: ["user_token": .string("")]
        )
        if let decoded = try? env.decode(UserTokenStatus.self) {
            self.userTokenStatus = decoded
        } else {
            self.userTokenStatus = UserTokenStatus(hasUserToken: false, storefront: userTokenStatus?.storefront ?? "us")
        }
        await refreshCloudCatalogAuth(force: true)
    }

    // MARK: - Transport Event Loop & Post-Auth Hydration

    private func teardownTransport() async {
        rtaPollingTask?.cancel()
        rtaPollingTask = nil
        hydrationTask?.cancel()
        hydrationTask = nil
        paletteTask?.cancel()
        paletteTask = nil
        lastRequestedPaletteURL = nil
        lastServerVisionURL = nil
        bookletCheckTask?.cancel()
        bookletCheckTask = nil
        lastBookletCheckKey = nil
        currentTrackBooklet = nil
        bookletCache.removeAll()
        motionCheckTask?.cancel()
        motionCheckTask = nil
        lastMotionCheckKey = nil
        currentMotionArtworkURL = nil
        currentMotionArtworkHeaders = [:]
        motionURLCache.removeAll()
        volumeThrottleTask?.cancel()
        volumeThrottleTask = nil
        pendingThrottledVolume = nil
        eventStreamTask?.cancel()
        eventStreamTask = nil
        if let existing = activeTransport {
            await existing.disconnect()
        }
        activeTransport = nil
    }

    private func listenToEvents(from transport: any AMRTransportProtocol) {
        eventStreamTask?.cancel()
        let stream = transport.events
        eventStreamTask = Task { [weak self] in
            for await event in stream {
                guard !Task.isCancelled, let self else { break }
                await self.handleIncomingEvent(event)
            }
        }
    }

    private func handleIncomingEvent(_ event: AMRIncomingEvent) async {
        switch event {
        case .connectionStateChanged(let newState):
            let previous = self.connectionState
            self.connectionState = newState
            reevaluateRTAPolling()
            if case .connected = newState, previous != newState {
                startHydrationTask()
            }

        case .deviceAuthUpdated(let auth):
            self.deviceAuth = auth
            if !isDemoMode, let hostId = activeHostProfile?.id, let secret = auth.deviceSecret, !secret.isEmpty {
                try? await identityStore.setDeviceSecret(secret, for: hostId)
            }
            if auth.authorized, !isDemoMode, preferLockScreenControls, !auth.lockScreenControls, deviceType == .mobile {
                self.deviceAuth?.lockScreenControls = true
                if let activeTransport {
                    let devId = self.deviceId
                    Task { [weak self] in
                        if let env = try? await activeTransport.request(
                            action: "update_device_settings",
                            params: [
                                "device_id": .string(devId),
                                "lock_screen_controls": .bool(true)
                            ]
                        ), let refreshed = try? env.decode(ClientDeviceAuth.self) {
                            self?.deviceAuth = refreshed
                        }
                    }
                }
            }

        case .statusUpdated(let status):
            applyPlayerStatus(status, trackChanged: false)

        case .trackChanged(let status):
            applyPlayerStatus(status, trackChanged: true)

        case .queueUpdated(let updatedQueue):
            self.queue = updatedQueue

        case .libraryUpdated:
            await refreshLibrarySections()

        case .playlistsUpdated:
            await refreshPlaylists()

        case .playlistsLoaded(let list):
            self.playlists = list

        case .playlistTracksLoaded(let payload):
            storeCachedPlaylistTracks(payload.tracks, name: payload.playlist, id: payload.id)

        case .albumsLoaded(let list):
            self.albums = list

        case .dspSettingsUpdated(let dsp), .dspPresetChanged(let dsp):
            self.dspSettings = dsp

        case .roomAcousticUpdated(let room):
            self.roomAcousticState = room

        case .lateNightDRCUpdated(let drc):
            self.lateNightDRC = drc

        case .masteringRestorationUpdated(let mastering):
            self.masteringRestoration = mastering

        case .wledUpdated(let wled):
            self.wledSettings = wled

        case .audioDevicesUpdated(let devices):
            self.audioDevices = devices

        case .aiCuratorUpdated(let settings):
            self.aiCuratorSettings = settings

        case .artworkPaletteUpdated(let palette):
            if !palette.ambientRGB.isEmpty {
                if let art = playerStatus.track?.artworkUrl.trimmingCharacters(in: .whitespacesAndNewlines), !art.isEmpty {
                    self.lastServerVisionURL = art
                }
                self.ambientRGB = palette.ambientRGB
            }

        case .spectralRTA(let levels):
            if rtaLevels != levels {
                self.rtaLevels = levels
            }

        case .spectralAnalysis(let analysis):
            self.playerStatus.spectralAnalysis = analysis

        case .cloudSyncUpdated(let sync):
            self.cloudSyncStatus = sync

        case .accountStatusUpdated(let account):
            self.accountStatus = account

        case .userTokenStatusUpdated(let tokenStatus):
            self.userTokenStatus = tokenStatus

        case .tvLibraryConfigUpdated(let cfg):
            self.tvLibraryConfig = cfg

        case .shareAccessQRUpdated(let qr):
            self.shareAccessQR = qr

        case .serverToast(let title, let message):
            self.toastMessage = title.map { "\($0): \(message)" } ?? message

        case .searchResults, .aiCurateResult, .sonicBridgeResult, .unknown:
            break
        }
    }

    private func applyPlayerStatus(_ incoming: PlayerStatus, trackChanged: Bool) {
        let wasPlaying = playerStatus.isPlaying
        let didTrackChange = trackChanged
            || (incoming.track?.id != playerStatus.track?.id)
            || (incoming.track?.name != playerStatus.track?.name)
        playerStatus = incoming
        scrubberClock.synchronize(
            position: incoming.position,
            duration: incoming.duration,
            isPlaying: incoming.isPlaying,
            trackChanged: didTrackChange
        )
        if wasPlaying != incoming.isPlaying {
            reevaluateRTAPolling()
        }

        let artURL = incoming.track?.artworkUrl.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if artURL != lastRequestedPaletteURL {
            scheduleAIArtworkPaletteRefresh(artworkURL: artURL, trackId: incoming.track?.numericId)
        }

        let bKey = Self.makeBookletLookupKey(
            albumId: incoming.track?.extractedCatalogAlbumId,
            album: incoming.track?.album,
            artist: incoming.track?.artist
        )
        if bKey != lastBookletCheckKey {
            scheduleBookletAvailabilityCheck(for: incoming.track, lookupKey: bKey)
        }

        let mKey = Self.makeMotionLookupKey(for: incoming.track)
        if mKey != lastMotionCheckKey {
            scheduleMotionArtworkCheck(for: incoming.track, lookupKey: mKey)
        }
    }

    public func extractLocalVisionPaletteIfNeeded(from cgImage: CGImage, artworkPath: String) async {
        let trimmed = artworkPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, lastServerVisionURL != trimmed else { return }

        let colors = await AIArtworkPaletteExtractor.shared.extractAmbientRGB(from: cgImage, cacheKey: "local:\(trimmed)")
        guard !colors.isEmpty else { return }

        let currentURL = playerStatus.track?.artworkUrl.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if currentURL == trimmed && lastServerVisionURL != trimmed {
            self.ambientRGB = colors
        }
    }

    private func scheduleAIArtworkPaletteRefresh(artworkURL: String, trackId: Int?) {
        paletteTask?.cancel()
        lastRequestedPaletteURL = artworkURL

        guard !artworkURL.isEmpty else {
            lastServerVisionURL = nil
            ambientRGB = Self.defaultAmbientRGB
            return
        }

        paletteTask = Task { [weak self] in
            guard let self else { return }

            // 1. Primary AI Vision Saliency via Mac Apple Neural Engine (`get_artwork_palette`)
            if !self.isDemoMode, let transport = self.activeTransport {
                var params: [String: AnyCodable] = ["url": .string(artworkURL)]
                if let trackId, trackId > 0 {
                    params["track_id"] = .int(trackId)
                }
                if let env = try? await transport.request(action: "get_artwork_palette", params: params, timeout: .seconds(8)),
                   !Task.isCancelled,
                   let palette = try? env.decode(ArtworkPalette.self),
                   !palette.ambientRGB.isEmpty {
                    let currentURL = self.playerStatus.track?.artworkUrl.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    if currentURL == artworkURL {
                        self.lastServerVisionURL = artworkURL
                        self.ambientRGB = palette.ambientRGB
                    }
                    return
                }
            }

            if Task.isCancelled { return }

            // 2. On-device Apple Vision AI fallback for cached/remote cover images
            if let resolved = try? await self.artworkCacheManager.resolveArtwork(for: artworkURL, transport: self.activeTransport),
               case .imageData(let data) = resolved,
               !Task.isCancelled {
                let aiColors = await AIArtworkPaletteExtractor.shared.extractAmbientRGB(from: data, cacheKey: artworkURL)
                if !Task.isCancelled && !aiColors.isEmpty {
                    let currentURL = self.playerStatus.track?.artworkUrl.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    if currentURL == artworkURL && self.lastServerVisionURL != artworkURL {
                        self.ambientRGB = aiColors
                    }
                }
            }
        }
    }

    // MARK: - Demand-Driven Live RTA Polling

    public var isRTAPollingActive: Bool {
        rtaPollingTask != nil
    }

    /// Registers or unregisters an onscreen RTA spectrometer consumer (`TVModeView`, `SignalPathSheetView`)
    /// so `get_spectral_rta` only runs when visible and playback is active.
    public func setRTAConsumerActive(id: UUID, active: Bool) {
        if active {
            activeRTAConsumers.insert(id)
        } else {
            activeRTAConsumers.remove(id)
        }
        reevaluateRTAPolling()
    }

    private func reevaluateRTAPolling() {
        let isConnectedOrDemo: Bool
        switch connectionState {
        case .connected, .demo:
            isConnectedOrDemo = true
        default:
            isConnectedOrDemo = false
        }

        let shouldPoll = !activeRTAConsumers.isEmpty && isConnectedOrDemo && playerStatus.isPlaying
        if !shouldPoll {
            rtaPollingTask?.cancel()
            rtaPollingTask = nil
            return
        }

        guard rtaPollingTask == nil else { return }
        rtaPollingTask = Task { [weak self] in
            var tick = 0
            while !Task.isCancelled {
                guard let self,
                      !self.activeRTAConsumers.isEmpty,
                      self.playerStatus.isPlaying,
                      let transport = self.activeTransport else {
                    break
                }
                if let env = try? await transport.request(action: "get_spectral_rta", params: [:], timeout: .seconds(2)),
                   !Task.isCancelled,
                   let bands = Self.decodeRTABands(from: env.dataJSON),
                   !bands.isEmpty,
                   self.rtaLevels != bands {
                    self.rtaLevels = bands
                }

                let currentSpec = self.playerStatus.spectralAnalysis
                let needsFastAnalysis = currentSpec == nil
                    || currentSpec?.verdict == "analyzing"
                    || currentSpec?.ttDrScore == nil
                let shouldFetchAnalysis = (tick == 0)
                    || (needsFastAnalysis && tick % 3 == 0)
                    || (tick % 12 == 0)
                if shouldFetchAnalysis,
                   let specEnv = try? await transport.request(action: "get_spectral_analysis", params: [:], timeout: .seconds(3)),
                   !Task.isCancelled,
                   let decodedSpec = try? specEnv.decode(SpectralAnalysisInfo.self),
                   self.playerStatus.spectralAnalysis != decodedSpec {
                    self.playerStatus.spectralAnalysis = decodedSpec
                }

                tick &+= 1
                try? await Task.sleep(for: .milliseconds(88))
            }
            self?.rtaPollingTask = nil
        }
    }

    private static func decodeRTABands(from data: Data) -> [Double]? {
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

    private func startHydrationTask() {
        hydrationTask?.cancel()
        let hostId = activeHostProfile?.id
        let hasInMemoryCatalog = !playlists.isEmpty || !albums.isEmpty || !songs.isEmpty
        let recentlyHydratedSameHost: Bool = {
            guard let hostId,
                  hostId == lastFullHydrationHostId,
                  let lastAt = lastFullHydrationAt else {
                return false
            }
            return Date().timeIntervalSince(lastAt) < 300 && hasInMemoryCatalog
        }()

        hydrationTask = Task { [weak self] in
            await self?.hydrateCatalogAndTelemetry(forceFullCatalog: !recentlyHydratedSameHost)
        }
    }

    public func hydrateCatalogAndTelemetry(forceFullCatalog: Bool = true) async {
        guard let transport = activeTransport else { return }

        async let statusEnv = try? transport.request(action: "get_status")
        async let queueEnv = try? transport.request(action: "get_queue")
        async let dspEnv = try? transport.request(action: "get_dsp_settings")
        async let devicesEnv = try? transport.request(action: "get_audio_devices")
        async let roomEnv = try? transport.request(action: "get_room_acoustic_settings")
        async let drcEnv = try? transport.request(action: "get_late_night_drc_settings")
        async let masteringEnv = try? transport.request(action: "get_mastering_restoration_settings")
        async let wledEnv = try? transport.request(action: "get_wled_settings")
        async let aiEnv = try? transport.request(action: "get_ai_curator_settings")
        async let accountEnv = try? transport.request(action: "get_account_status")
        async let userTokenEnv = try? transport.request(action: "get_user_token_status")
        async let syncEnv = try? transport.request(action: "get_cloud_sync_status")
        async let tvConfigEnv = try? transport.request(action: "get_tv_library_config")
        async let infoEnv = try? transport.request(action: "get_info")
        async let dlnaEnv = try? transport.request(action: "get_dlna_discovery_status")
        async let dmrEnv = try? transport.request(action: "get_local_dmr_status")

        if let s = try? await statusEnv?.decode(PlayerStatus.self) {
            applyPlayerStatus(s, trackChanged: false)
        }
        if let q = try? await queueEnv?.decode(PlaybackQueueInfo.self) {
            self.queue = q
        }
        if let dsp = try? await dspEnv?.decode(DSPSettingsState.self) {
            self.dspSettings = dsp
        }
        if let dev = try? await devicesEnv?.decode(AudioDevicesResponse.self) {
            self.audioDevices = dev
        }
        if let rm = try? await roomEnv?.decode(RoomAcousticState.self) {
            self.roomAcousticState = rm
        }
        if let drc = try? await drcEnv?.decode(LateNightDRCState.self) {
            self.lateNightDRC = drc
        }
        if let mas = try? await masteringEnv?.decode(MasteringRestorationState.self) {
            self.masteringRestoration = mas
        }
        if let wl = try? await wledEnv?.decode(WLEDSettings.self) {
            self.wledSettings = wl
        }
        if let ai = try? await aiEnv?.decode(AICuratorSettings.self) {
            self.aiCuratorSettings = ai
        }
        if let acc = try? await accountEnv?.decode(AccountHealthStatus.self) {
            self.accountStatus = acc
        }
        if let ut = try? await userTokenEnv?.decode(UserTokenStatus.self) {
            self.userTokenStatus = ut
        }
        if let sy = try? await syncEnv?.decode(CloudSyncStatus.self) {
            self.cloudSyncStatus = sy
        }
        if let tv = try? await tvConfigEnv?.decode(TVLibraryConfiguration.self) {
            self.tvLibraryConfig = tv
        }
        if let inf = try? await infoEnv?.decode(ServerInfoResponse.self) {
            self.serverInfo = inf
        }
        if let dlna = try? await dlnaEnv?.decode(DLNADiscoveryStatus.self) {
            self.dlnaDiscoveryStatus = dlna
        }
        if let dmr = try? await dmrEnv?.decode(LocalDMRStatus.self) {
            self.localDMRStatus = dmr
        }

        guard forceFullCatalog else { return }

        async let playlistsEnv = try? transport.request(action: "get_playlists")
        async let artistsEnv = try? transport.request(action: "get_artists")
        async let albumsEnv = try? transport.request(action: "get_albums")
        async let songsEnv = try? transport.request(action: "get_songs")
        async let recentEnv = try? transport.request(action: "get_library_recent")
        async let stationsEnv = try? transport.request(action: "get_stations")
        async let exploreEnv = try? transport.request(action: "get_explore")

        if let pl = try? await playlistsEnv?.decode(PlaylistsResponse.self) {
            self.playlists = pl.playlists
        }
        if let ar = try? await artistsEnv?.decode(ArtistsResponse.self) {
            self.artists = ar.artists
        }
        if let al = try? await albumsEnv?.decode(AlbumsResponse.self) {
            self.albums = al.albums
        }
        if let sg = try? await songsEnv?.decode(SongsResponse.self) {
            self.songs = sg.songs
        }
        if let rc = try? await recentEnv?.decode(LibraryRecentResponse.self) {
            self.recentTracks = rc.songs
            self.recentAlbums = rc.albums
        }
        if let st = try? await stationsEnv?.decode(StationsResponse.self) {
            self.stations = st.stations
        }
        if let ex = try? await exploreEnv?.decode(ExploreFeedResponse.self) {
            self.exploreFeed = ex
        }

        if let hostId = activeHostProfile?.id {
            lastFullHydrationHostId = hostId
            lastFullHydrationAt = Date()
        }
        await persistLibrarySnapshotIfConnected()
    }

    public func refreshPlaylists(force: Bool = false) async {
        guard let transport = activeTransport else { return }
        let params: [String: AnyCodable] = force ? ["refresh": .bool(true)] : [:]
        if let pl = try? await transport.request(action: "get_playlists", params: params).decode(PlaylistsResponse.self) {
            self.playlists = pl.playlists
            await persistLibrarySnapshotIfConnected()
        }
    }

    public func refreshLibrarySections(force: Bool = false) async {
        guard let transport = activeTransport else { return }
        let params: [String: AnyCodable] = force ? ["refresh": .bool(true)] : [:]
        async let artistsEnv = try? transport.request(action: "get_artists", params: params)
        async let albumsEnv = try? transport.request(action: "get_albums", params: params)
        async let songsEnv = try? transport.request(action: "get_songs", params: params)
        async let recentEnv = try? transport.request(action: "get_library_recent", params: params)

        if let ar = try? await artistsEnv?.decode(ArtistsResponse.self) { self.artists = ar.artists }
        if let al = try? await albumsEnv?.decode(AlbumsResponse.self) { self.albums = al.albums }
        if let sg = try? await songsEnv?.decode(SongsResponse.self) { self.songs = sg.songs }
        if let rc = try? await recentEnv?.decode(LibraryRecentResponse.self) {
            self.recentTracks = rc.songs
            self.recentAlbums = rc.albums
        }
        await persistLibrarySnapshotIfConnected()
    }

    private func persistLibrarySnapshotIfConnected() async {
        guard !isDemoMode, let hostId = activeHostProfile?.id else { return }
        let snapshot = CachedLibrarySnapshot(
            playlists: playlists,
            artists: artists,
            albums: albums,
            songs: songs,
            recentTracks: recentTracks,
            recentAlbums: recentAlbums,
            explore: exploreFeed,
            stations: stations
        )
        try? await libraryCacheStore.saveSnapshot(snapshot, for: hostId)
    }

    private func applyCachedSnapshot(_ snapshot: CachedLibrarySnapshot) {
        self.playlists = snapshot.playlists
        self.artists = snapshot.artists
        self.albums = snapshot.albums
        self.songs = snapshot.songs
        self.recentTracks = snapshot.recentTracks
        self.recentAlbums = snapshot.recentAlbums
        self.exploreFeed = snapshot.explore
        self.stations = snapshot.stations
    }

    private func clearTransientCatalogState() {
        queue = PlaybackQueueInfo()
        playlists = []
        artists = []
        albums = []
        songs = []
        recentTracks = []
        recentAlbums = []
        stations = []
        exploreFeed = nil
        dspSettings = nil
        roomAcousticState = nil
        lateNightDRC = nil
        masteringRestoration = nil
        audioDevices = nil
        wledSettings = nil
        aiCuratorSettings = nil
        accountStatus = nil
        userTokenStatus = nil
        cloudSyncStatus = nil
        serverInfo = nil
        shareAccessQR = nil
        catalogCharts = []
        isDuckingActive = false
        tvLibraryConfig = TVLibraryConfiguration()
        dlnaDiscoveryStatus = DLNADiscoveryStatus()
        localDMRStatus = LocalDMRStatus()
        rtaLevels = Array(repeating: 0.05, count: 32)
        lastFullHydrationHostId = nil
        lastFullHydrationAt = nil
        lastRequestedPaletteURL = nil
        lastServerVisionURL = nil
        ambientRGB = Self.defaultAmbientRGB
        bookletCheckTask?.cancel()
        bookletCheckTask = nil
        lastBookletCheckKey = nil
        currentTrackBooklet = nil
        bookletCache.removeAll()
        motionCheckTask?.cancel()
        motionCheckTask = nil
        lastMotionCheckKey = nil
        currentMotionArtworkURL = nil
        currentMotionArtworkHeaders = [:]
        motionURLCache.removeAll()
        volumeThrottleTask?.cancel()
        volumeThrottleTask = nil
        pendingThrottledVolume = nil
    }

    // MARK: - Playback & Remote Control Actions

    public func togglePlayPause() async {
        await sendBestEffort(action: "play_pause")
    }

    public func play() async {
        await sendBestEffort(action: "play")
    }

    public func pause() async {
        await sendBestEffort(action: "pause")
    }

    public func nextTrack() async {
        await sendBestEffort(action: "next")
    }

    public func previousTrack() async {
        await sendBestEffort(action: "previous")
    }

    public func beginScrub() {
        scrubberClock.beginScrubbing()
    }

    public func updateScrub(to seconds: Double) {
        scrubberClock.updateScrubbing(to: seconds)
    }

    public func commitScrub(to seconds: Double) async {
        scrubberClock.commitScrubbing(at: seconds)
        await sendBestEffort(action: "seek", params: ["position": .double(seconds)])
    }

    public func setVolume(_ value: Double) async {
        guard playerStatus.isVolumeControlAvailable else { return }
        volumeThrottleTask?.cancel()
        volumeThrottleTask = nil
        pendingThrottledVolume = nil
        let clampedInt = max(0, min(playerStatus.effectiveMaxVolume, Int(value.rounded())))
        if clampedInt > 0 {
            preSoftMuteVolume = clampedInt
        }
        playerStatus.volume = clampedInt
        playerStatus.ampVolume = clampedInt
        playerStatus.ampMuted = false
        lastVolumeSendAt = ContinuousClock.now
        await sendBestEffort(action: "set_volume", params: ["volume": .int(clampedInt)])
    }

    /// Live-throttled (`60 ms`) volume sender invoked while dragging sliders, matching PWA behavior.
    public func setVolumeLive(_ value: Double) {
        guard playerStatus.isVolumeControlAvailable else { return }
        let clampedInt = max(0, min(playerStatus.effectiveMaxVolume, Int(value.rounded())))
        if clampedInt > 0 {
            preSoftMuteVolume = clampedInt
        }
        playerStatus.volume = clampedInt
        playerStatus.ampVolume = clampedInt
        playerStatus.ampMuted = false
        pendingThrottledVolume = clampedInt

        let now = ContinuousClock.now
        if let lastAt = lastVolumeSendAt, (now - lastAt) < .milliseconds(60) {
            guard volumeThrottleTask == nil else { return }
            volumeThrottleTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled, let self, let target = self.pendingThrottledVolume else { return }
                self.pendingThrottledVolume = nil
                self.volumeThrottleTask = nil
                self.lastVolumeSendAt = ContinuousClock.now
                await self.sendBestEffort(action: "set_volume", params: ["volume": .int(target)])
            }
            return
        }

        pendingThrottledVolume = nil
        lastVolumeSendAt = now
        Task { [weak self] in
            await self?.sendBestEffort(action: "set_volume", params: ["volume": .int(clampedInt)])
        }
    }

    public func stepVolume(by delta: Int) async {
        guard playerStatus.isVolumeControlAvailable else { return }
        let next = max(0, min(playerStatus.effectiveMaxVolume, playerStatus.effectiveVolume + delta))
        await setVolume(Double(next))
    }

    public func toggleMute() async {
        guard playerStatus.isVolumeControlAvailable else { return }
        if playerStatus.isExternalAmpActive {
            let nextMuted = !(playerStatus.ampMuted ?? false)
            playerStatus.ampMuted = nextMuted
            await sendBestEffort(action: "toggle_amp_mute", params: ["muted": .bool(nextMuted)])
        } else {
            let current = playerStatus.effectiveVolume
            if current > 0 {
                preSoftMuteVolume = current
                await setVolume(0)
            } else {
                let restore = max(5, min(playerStatus.effectiveMaxVolume, preSoftMuteVolume))
                await setVolume(Double(restore))
            }
        }
    }

    public func toggleShuffle() async {
        guard !playerStatus.isRadio else { return }
        let nextShuffle = !playerStatus.shuffle
        playerStatus.shuffle = nextShuffle
        guard let transport = activeTransport else { return }
        do {
            let env = try await transport.request(
                action: "set_shuffle",
                params: ["enabled": .bool(nextShuffle)]
            )
            struct ShuffleAck: Decodable { let shuffle: Bool? }
            if let ack = try? env.decode(ShuffleAck.self), let applied = ack.shuffle {
                playerStatus.shuffle = applied
            }
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func cycleRepeat() async {
        let nextMode: String
        if playerStatus.isRadio {
            nextMode = (playerStatus.repeatMode == "one") ? "off" : "one"
        } else {
            switch playerStatus.repeatMode {
            case "off": nextMode = "all"
            case "all": nextMode = "one"
            default: nextMode = "off"
            }
        }
        playerStatus.repeatMode = nextMode
        repeatSequence += 1
        let capturedSeq = repeatSequence
        guard let transport = activeTransport else { return }
        do {
            let env = try await transport.request(
                action: "set_repeat",
                params: [
                    "mode": .string(nextMode),
                    "req_seq": .int(capturedSeq)
                ]
            )
            struct RepeatAck: Decodable {
                let repeatMode: String?
                let reqSeq: Int?
                enum CodingKeys: String, CodingKey {
                    case repeatMode = "repeat"
                    case reqSeq = "req_seq"
                }
            }
            if let ack = try? env.decode(RepeatAck.self),
               (ack.reqSeq == nil || ack.reqSeq == capturedSeq),
               let applied = ack.repeatMode {
                playerStatus.repeatMode = applied
            }
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func toggleFavorite() async {
        let nextFav = !(playerStatus.track?.favorited ?? false)
        if var cur = playerStatus.track {
            cur.favorited = nextFav
            playerStatus.track = cur
        }
        toastMessage = nextFav
            ? AMRLocalization.string("player.fav_added", en: "★ Added to Favorites", ru: "★ Добавлено в избранное")
            : AMRLocalization.string("player.fav_removed", en: "☆ Removed from Favorites", ru: "☆ Удалено из избранного")
        await sendBestEffort(action: "favorite", params: ["favorited": .bool(nextFav)])
    }

    public func playNextInQueue(_ track: TrackInfo) async {
        await sendBestEffort(action: "queue_play_next", params: ["track": Self.trackPayload(track)])
        toastMessage = AMRLocalization.format("queue.playing_next_toast", en: "Playing next: “%@”", ru: "Сыграет следующим: «%@»", track.name)
    }

    public func addTrackToQueue(_ track: TrackInfo) async {
        await sendBestEffort(action: "queue_add", params: ["track": Self.trackPayload(track)])
        toastMessage = AMRLocalization.format("queue.added_toast", en: "Added “%@” to Queue", ru: "«%@» добавлено в очередь", track.name)
    }

    public func playQueueIndex(_ index: Int) async {
        await sendBestEffort(action: "queue_play_index", params: ["index": .int(index)])
    }

    public func playHistoryIndex(_ index: Int) async {
        await sendBestEffort(action: "play_history_index", params: ["index": .int(index)])
    }

    public func removeQueueIndex(_ index: Int) async {
        await sendBestEffort(action: "queue_remove", params: ["index": .int(index)])
    }

    public func clearQueue() async {
        await sendBestEffort(action: "queue_clear")
    }

    public func saveQueueToPlaylist(name: String, tracks: [TrackInfo]) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var params: [String: AnyCodable] = ["name": .string(trimmed)]
        if !tracks.isEmpty {
            params["tracks"] = .array(tracks.map(Self.trackPayload))
        }
        await sendBestEffort(action: "save_queue_to_playlist", params: params)
        await refreshPlaylists(force: true)
    }

    public func playPlaylist(
        _ playlist: PlaylistInfo,
        tracks: [TrackInfo]? = nil,
        trackIndex: Int? = nil,
        trackId: String? = nil,
        shuffle: Bool = false
    ) async {
        var params: [String: AnyCodable] = [
            "playlist": .string(playlist.name),
            "name": .string(playlist.name),
            "shuffle": .bool(shuffle)
        ]
        if let pid = playlist.id, !pid.isEmpty {
            params["id"] = .string(pid)
        }
        if let url = playlist.url, !url.isEmpty {
            params["url"] = .string(url)
        }
        if let isLocal = playlist.isLocal {
            params["is_local"] = .bool(isLocal)
        }
        if let trackIndex, trackIndex > 0 {
            params["track_index"] = .int(trackIndex)
        }
        if let trackId, !trackId.isEmpty {
            params["track_id"] = .string(trackId)
        }
        if let tracks, !tracks.isEmpty {
            params["tracks"] = .array(tracks.map(Self.trackPayload))
        }
        await sendBestEffort(action: "play_playlist", params: params)
    }

    public func playAlbum(
        _ album: AlbumInfo,
        tracks: [TrackInfo]? = nil,
        trackIndex: Int? = nil,
        shuffle: Bool = false,
        source: String? = nil
    ) async {
        var params: [String: AnyCodable] = [
            "id": .string(album.id),
            "album_id": .string(album.id),
            "name": .string(album.name),
            "album": .string(album.name),
            "artist": .string(album.artist),
            "shuffle": .bool(shuffle)
        ]
        if let source, !source.isEmpty {
            params["source"] = .string(source)
        }
        if let trackIndex, trackIndex > 0 {
            params["track_index"] = .int(trackIndex)
        }
        let resolvedTracks = (tracks?.isEmpty == false ? tracks : nil) ?? album.tracks
        if let resolvedTracks, !resolvedTracks.isEmpty {
            params["tracks"] = .array(resolvedTracks.map(Self.trackPayload))
        }
        await sendBestEffort(action: "play_album", params: params)
    }

    public func playStation(_ station: StationInfo) async {
        let lowerName = station.name.lowercased()
        let lowerId = station.id.lowercased()
        if station.url.isEmpty && (station.isPersonal == true || lowerId.contains("personal") || lowerId.contains("discovery") || lowerName.contains("my station") || lowerName.contains("моя станция") || lowerName.contains("discovery") || lowerName.contains("открытий")) {
            let heroIndex = (lowerId.contains("discovery") || lowerName.contains("discovery") || lowerName.contains("открытий")) ? 2 : 1
            await sendBestEffort(
                action: "play_hero_card",
                params: [
                    "index": .int(heroIndex),
                    "id": .string(station.id),
                    "name": .string(station.name),
                    "type": .string("station")
                ]
            )
            return
        }
        var params: [String: AnyCodable] = [
            "id": .string(station.id),
            "name": .string(station.name)
        ]
        if !station.url.isEmpty {
            params["url"] = .string(station.url)
        }
        await sendBestEffort(action: "play_station", params: params)
    }

    public func playHeroCard(_ card: ExploreHeroCard) async {
        var params: [String: AnyCodable] = [
            "index": .int(card.index),
            "name": .string(card.name.isEmpty ? card.title : card.name),
            "artist": .string(card.subtitle),
            "id": .string(card.id),
            "type": .string(card.type)
        ]
        if !card.url.isEmpty {
            params["url"] = .string(card.url)
        }
        await sendBestEffort(action: "play_hero_card", params: params)
    }

    public func playRecommendation(_ item: RecommendationResource) async {
        let lowType = item.type.lowercased()
        if lowType.contains("station") {
            var params: [String: AnyCodable] = ["id": .string(item.id), "name": .string(item.name)]
            if let url = item.url, !url.isEmpty { params["url"] = .string(url) }
            await sendBestEffort(action: "play_station", params: params)
        } else if lowType.contains("playlist") {
            let pl = PlaylistInfo(name: item.name, artworkUrl: item.artworkUrl, id: item.id, url: item.url, curatorName: item.subtitle, isLocal: false)
            await playPlaylist(pl)
        } else if lowType.contains("album") {
            let alb = AlbumInfo(id: item.id, name: item.name, artist: item.subtitle ?? "", artwork: item.artworkUrl ?? "", url: item.url)
            await playAlbum(alb)
        } else {
            var params: [String: AnyCodable] = [
                "id": .string(item.id),
                "name": .string(item.name),
                "artist": .string(item.subtitle ?? ""),
                "type": .string(item.type)
            ]
            if let url = item.url, !url.isEmpty { params["url"] = .string(url) }
            await sendBestEffort(action: "play_cloud", params: params)
        }
    }

    public func playTrack(_ track: TrackInfo) async {
        var params: [String: AnyCodable] = [
            "id": .string(track.catalogId ?? track.id),
            "track_id": .string(track.id),
            "name": .string(track.name),
            "artist": .string(track.artist)
        ]
        if let numId = track.numericId {
            params["numeric_id"] = .int(numId)
        }
        if let isLocal = track.isLocal {
            params["is_local"] = .bool(isLocal)
        }
        if let url = track.url, !url.isEmpty {
            params["url"] = .string(url)
        }
        await sendBestEffort(action: "play_cloud", params: params)
    }

    public func selectAudioDevice(_ device: AudioOutputDevice) async {
        await sendBestEffort(action: "set_audio_device", params: ["uid": .string(device.uid), "id": .int(device.id)])
    }

    public func canSelectDSPPreset(_ preset: DSPPresetSummary) -> Bool {
        let canUserDSP = deviceAuth?.allowDSPPresetSelection ?? isDemoMode
        guard canUserDSP else { return false }
        if (dspSettings?.isDlnaActive ?? false) || (playerStatus.isDlnaActive ?? false) {
            return false
        }
        if preset.mode == "passthrough" || preset.id == "builtin_passthrough" {
            return true
        }
        guard let dsp = dspSettings else { return true }
        guard dsp.usbDacAvailable else { return false }
        if preset.mode == "sdm_dop" {
            return dsp.supportsDsdDop && (dsp.maxDsdRate == 0 || preset.dsdRate <= dsp.maxDsdRate)
        }
        if preset.mode == "hq_nos_pcm" {
            return dsp.supportsNosPcm
        }
        return true
    }

    public func selectDSPPreset(_ preset: DSPPresetSummary) async {
        await sendBestEffort(
            action: "select_dsp_preset",
            params: [
                "preset_id": .string(preset.id),
                "id": .string(preset.id),
                "name": .string(preset.name)
            ]
        )
    }

    public func selectDSPPreset(name: String) async {
        let matched = dspSettings?.presets.first {
            $0.id == name || $0.name.caseInsensitiveCompare(name) == .orderedSame
        }
        let presetId = matched?.id ?? name
        await sendBestEffort(
            action: "select_dsp_preset",
            params: [
                "preset_id": .string(presetId),
                "id": .string(presetId),
                "name": .string(matched?.name ?? name)
            ]
        )
    }

    public func toggleRoomCorrection(_ enabled: Bool) async {
        await sendBestEffort(action: "set_room_correction_enabled", params: ["enabled": .bool(enabled)])
    }

    public func selectRoomProfile(id: String) async {
        await sendBestEffort(action: "select_room_profile", params: ["profile_id": .string(id)])
    }

    public func startRoomTestSignal(duration: Double = 35.0) async {
        guard let transport = activeTransport else { return }
        if let env = try? await transport.request(action: "start_room_test_signal", params: ["duration": .double(duration)]),
           let rm = try? env.decode(RoomAcousticState.self) {
            self.roomAcousticState = rm
        }
    }

    public func stopRoomTestSignal() async {
        guard let transport = activeTransport else { return }
        if let env = try? await transport.request(action: "stop_room_test_signal"),
           let rm = try? env.decode(RoomAcousticState.self) {
            self.roomAcousticState = rm
        }
    }

    @discardableResult
    public func submitRoomMeasurement(name: String, bandsDB: [Double], memsCompensation: Bool = true) async -> Bool {
        guard let transport = activeTransport, bandsDB.count == RoomAcousticState.iso31BandsHz.count else { return false }
        let params: [String: AnyCodable] = [
            "name": .string(name),
            "device_name": .string(deviceName),
            "mems_compensation": .bool(memsCompensation),
            "bands_db": .array(bandsDB.map { .double($0) })
        ]
        do {
            let env = try await transport.request(action: "submit_room_measurement", params: params, timeout: .seconds(20))
            if let rm = try? env.decode(RoomAcousticState.self) {
                self.roomAcousticState = rm
            }
            toastMessage = AMRLocalization.string(
                "room.saved_toast",
                en: "Room Auto-PEQ profile saved and enabled",
                ru: "Профиль Room Auto-PEQ сохранён и включён"
            )
            return true
        } catch {
            bannerError = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func uploadRoomMeasurementAudioFile(data: Data, filename: String, profileName: String? = nil) async -> Bool {
        guard let transport = activeTransport else { return false }
        let ext = (filename as NSString).pathExtension.lowercased()
        let contentType: String = {
            switch ext {
            case "wav": return "audio/wav"
            case "caf": return "audio/x-caf"
            case "aiff", "aif": return "audio/aiff"
            default: return "audio/mp4"
            }
        }()
        var queryItems: [URLQueryItem] = [
            URLQueryItem(name: "ext", value: ext.isEmpty ? "m4a" : ext),
            URLQueryItem(name: "device_name", value: deviceName)
        ]
        if let profileName, !profileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            queryItems.append(URLQueryItem(name: "name", value: profileName))
        }
        var comps = URLComponents()
        comps.path = "/api/room-measurement/analyze"
        comps.queryItems = queryItems
        let pathAndQuery = comps.string ?? "/api/room-measurement/analyze"
        do {
            let respData = try await transport.postHTTPData(
                pathAndQuery: pathAndQuery,
                contentType: contentType,
                additionalHeaders: [:],
                body: data
            )
            if let wrapped = try? JSONSerialization.jsonObject(with: respData) as? [String: Any],
               let inner = wrapped["data"] ?? wrapped as Any?,
               let innerData = try? JSONSerialization.data(withJSONObject: inner),
               let rm = try? JSONDecoder().decode(RoomAcousticState.self, from: innerData) {
                self.roomAcousticState = rm
            } else if let env = try? await transport.request(action: "get_room_acoustic_settings"),
                      let rm = try? env.decode(RoomAcousticState.self) {
                self.roomAcousticState = rm
            }
            toastMessage = AMRLocalization.string(
                "room.uploaded_toast",
                en: "Audio sweep analyzed — Auto-PEQ enabled",
                ru: "Аудиозапись проанализирована — Auto-PEQ включён"
            )
            return true
        } catch {
            bannerError = error.localizedDescription
            return false
        }
    }

    public func renameRoomProfile(id: String, newName: String) async {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty, !trimmed.isEmpty, let transport = activeTransport else { return }
        do {
            let env = try await transport.request(
                action: "rename_room_profile",
                params: ["profile_id": .string(id), "name": .string(trimmed)]
            )
            if let rm = try? env.decode(RoomAcousticState.self) {
                self.roomAcousticState = rm
            }
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func deleteRoomProfile(id: String) async {
        guard !id.isEmpty, let transport = activeTransport else { return }
        do {
            let env = try await transport.request(
                action: "delete_room_profile",
                params: ["profile_id": .string(id)]
            )
            if let rm = try? env.decode(RoomAcousticState.self) {
                self.roomAcousticState = rm
            }
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func toggleLateNightDRC(_ enabled: Bool) async {
        await sendBestEffort(action: "set_late_night_drc", params: ["enabled": .bool(enabled)])
    }

    public func setLateNightDRCMode(_ mode: String) async {
        await sendBestEffort(action: "set_late_night_drc", params: ["mode": .string(mode)])
    }

    public func setMasteringDeclipMode(_ mode: String) async {
        await sendBestEffort(action: "set_mastering_restoration", params: ["declip_mode": .string(mode)])
    }

    public func setMasteringDeesserMode(_ mode: String) async {
        await sendBestEffort(action: "set_mastering_restoration", params: ["deesser_mode": .string(mode)])
    }

    public func setLockVolume100(_ locked: Bool) async {
        playerStatus.isVolumeLockedTo100 = locked
        await sendBestEffort(action: "set_lock_volume_100", params: ["enabled": .bool(locked)])
    }

    public func setDACMutingGuard(_ enabled: Bool) async {
        playerStatus.isDacMutingGuardEnabled = enabled
        await sendBestEffort(action: "set_dac_muting_guard", params: ["enabled": .bool(enabled)])
    }

    public func setDLNADiscovery(_ enabled: Bool) async {
        dlnaDiscoveryStatus.enabled = enabled
        guard let transport = activeTransport else { return }
        do {
            _ = try await transport.request(action: "set_dlna_discovery", params: ["enabled": .bool(enabled)])
            if let env = try? await transport.request(action: "get_dlna_discovery_status"),
               let status = try? env.decode(DLNADiscoveryStatus.self) {
                self.dlnaDiscoveryStatus = status
            }
            if let devEnv = try? await transport.request(action: "get_audio_devices"),
               let devs = try? devEnv.decode(AudioDevicesResponse.self) {
                self.audioDevices = devs
            }
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func setLocalDMR(_ enabled: Bool) async {
        localDMRStatus.enabled = enabled
        guard let transport = activeTransport else { return }
        do {
            _ = try await transport.request(action: "set_local_dmr", params: ["enabled": .bool(enabled)])
            if let env = try? await transport.request(action: "get_local_dmr_status"),
               let status = try? env.decode(LocalDMRStatus.self) {
                self.localDMRStatus = status
            }
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func updateWLEDSettings(
        enabled: Bool? = nil,
        mode: String? = nil,
        brightness: Int? = nil,
        idleAutoOffSeconds: Int? = nil
    ) async {
        guard let transport = activeTransport else { return }
        var params: [String: AnyCodable] = [:]
        if let enabled { params["enabled"] = .bool(enabled) }
        if let mode { params["mode"] = .string(mode) }
        if let brightness { params["brightness"] = .double(Double(brightness)) }
        if let idleAutoOffSeconds { params["idle_auto_off_seconds"] = .int(idleAutoOffSeconds) }
        do {
            let env = try await transport.request(action: "set_wled_settings", params: params)
            if let updated = try? env.decode(WLEDSettings.self) {
                self.wledSettings = updated
            }
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func requestShareAccessQR() async throws -> ShareAccessQRPayload {
        guard let transport = activeTransport else { throw AMRTransportError.notConnected }
        let env = try await transport.request(action: "get_share_access_qr")
        let qr = try env.decode(ShareAccessQRPayload.self)
        self.shareAccessQR = qr
        return qr
    }

    public func refreshExploreFeed() async {
        guard let transport = activeTransport else { return }
        async let exploreEnv = try? transport.request(action: "get_explore")
        async let stationsEnv = try? transport.request(action: "get_stations")
        if let ex = try? await exploreEnv?.decode(ExploreFeedResponse.self) {
            self.exploreFeed = ex
        }
        if let st = try? await stationsEnv?.decode(StationsResponse.self) {
            self.stations = st.stations
        }
    }

    public func refreshAIPrompts() async {
        guard let transport = activeTransport else { return }
        let existing = (aiCuratorSettings?.suggestions ?? []).map(\.prompt)
        let params: [String: AnyCodable] = existing.isEmpty ? [:] : ["exclude_prompts": .array(existing.map { .string($0) })]
        if let env = try? await transport.request(action: "refresh_ai_prompts", params: params),
           let updated = try? env.decode(AICuratorSettings.self) {
            self.aiCuratorSettings = updated
        }
    }

    public func fetchAlbumDetail(for album: AlbumInfo, source: String? = nil) async throws -> AlbumInfo {
        guard let transport = activeTransport else { throw AMRTransportError.notConnected }
        var params: [String: AnyCodable] = ["name": .string(album.name), "artist": .string(album.artist)]
        let resolvedAlbumId = (album.catalogAlbumId?.isEmpty == false ? album.catalogAlbumId : nil) ?? album.id
        if !resolvedAlbumId.isEmpty {
            params["id"] = .string(resolvedAlbumId)
            params["album_id"] = .string(resolvedAlbumId)
        }
        if let sf = accountStatus?.storefront, !sf.isEmpty {
            params["country"] = .string(sf)
        }
        if let source, !source.isEmpty {
            params["source"] = .string(source)
        }
        let env = try await transport.request(action: "get_album", params: params)
        let decoded: AlbumInfo
        if let wrapped = try? env.decode(AlbumDetailEnvelope.self), let inner = wrapped.album {
            decoded = inner
        } else {
            decoded = try env.decode(AlbumInfo.self)
        }
        return Self.mergeAlbum(decoded, fallback: album)
    }

    public func fetchAlbumDetail(forTrack track: TrackInfo, source: String? = "catalog") async throws -> AlbumInfo {
        let stub = AlbumInfo(
            id: track.extractedCatalogAlbumId ?? "",
            name: track.album,
            artist: track.artist,
            artwork: track.artworkUrl
        )
        return try await fetchAlbumDetail(for: stub, source: source)
    }

    public func fetchLibraryArtistDetail(artist: String) async throws -> ArtistLibraryDetailResponse {
        guard let transport = activeTransport else { throw AMRTransportError.notConnected }
        let env = try await transport.request(
            action: "get_library_artist_detail",
            params: ["artist": .string(artist)]
        )
        return try env.decode(ArtistLibraryDetailResponse.self)
    }

    private static func mergeAlbum(_ decoded: AlbumInfo, fallback: AlbumInfo) -> AlbumInfo {
        var merged = decoded
        if merged.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            merged.id = fallback.id
        }
        if merged.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            merged.name = fallback.name
        }
        if merged.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            merged.artist = fallback.artist
        }
        if merged.artwork.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            merged.artwork = fallback.artwork
        }
        if (merged.releaseDate ?? "").isEmpty {
            merged.releaseDate = fallback.releaseDate
        }
        if (merged.genre ?? "").isEmpty {
            merged.genre = fallback.genre
        }
        if (merged.url ?? "").isEmpty {
            merged.url = fallback.url
        }
        if (merged.catalogAlbumId ?? "").isEmpty {
            merged.catalogAlbumId = fallback.catalogAlbumId
        }
        if (merged.tracks?.isEmpty ?? true), let fallbackTracks = fallback.tracks, !fallbackTracks.isEmpty {
            merged.tracks = fallbackTracks
        }
        if merged.trackCount == nil || merged.trackCount == 0 {
            merged.trackCount = merged.tracks?.count ?? fallback.trackCount
        }
        return merged
    }

    public func createRadioFromTrack(_ track: TrackInfo) async {
        await sendBestEffort(
            action: "play_station",
            params: [
                "type": .string("track"),
                "title": .string(track.name),
                "artist": .string(track.artist),
                "name": .string(AMRLocalization.format("radio.station_name", en: "Radio “%@”", ru: "Радио «%@»", track.name))
            ]
        )
    }

    public func createRadioFromArtist(_ artist: String) async {
        await sendBestEffort(
            action: "play_station",
            params: [
                "type": .string("artist"),
                "artist": .string(artist),
                "name": .string(AMRLocalization.format("radio.station_name", en: "Radio “%@”", ru: "Радио «%@»", artist))
            ]
        )
    }

    public func curateAIFromTrack(_ track: TrackInfo, autoPlay: Bool = true, requestId: Int = Int.random(in: 100...99999)) async throws -> AICurateResult {
        guard let transport = activeTransport else { throw AMRTransportError.notConnected }
        let env = try await transport.request(
            action: "ai_curate_from_track",
            params: [
                "name": .string(track.name),
                "artist": .string(track.artist),
                "album": .string(track.album),
                "auto_play": .bool(autoPlay),
                "request_id": .int(requestId)
            ],
            timeout: .seconds(45)
        )
        return try env.decode(AICurateResult.self)
    }

    public func addToLibrary(_ track: TrackInfo) async {
        var params: [String: AnyCodable] = [
            "id": .string(track.catalogId ?? track.id),
            "name": .string(track.name),
            "artist": .string(track.artist),
            "album": .string(track.album)
        ]
        if let url = track.url, !url.isEmpty {
            params["url"] = .string(url)
        }
        await sendBestEffort(action: "add_to_library", params: params)
        toastMessage = AMRLocalization.format("library.added_track", en: "Added “%@” to Library", ru: "«%@» добавлено в медиатеку", track.name)
        await refreshLibrarySections(force: true)
    }

    public func removeFromLibrary(_ track: TrackInfo) async {
        await sendBestEffort(
            action: "remove_from_library",
            params: [
                "type": .string("track"),
                "id": .string(track.catalogId ?? track.id),
                "name": .string(track.name),
                "artist": .string(track.artist),
                "album": .string(track.album)
            ]
        )
        toastMessage = AMRLocalization.format("library.removed_track", en: "Removed “%@” from Library", ru: "«%@» удалено из медиатеки", track.name)
        await refreshLibrarySections(force: true)
    }

    public func addAlbumToLibrary(_ album: AlbumInfo, tracks: [TrackInfo]? = nil) async {
        let isPartialLibrarySlice = (album.isLibraryView == true && album.isCompleteInLibrary == false)
        let resolvedTracks = isPartialLibrarySlice ? [] : (tracks ?? album.tracks ?? [])
        let targetId = (album.catalogAlbumId?.isEmpty == false ? album.catalogAlbumId : nil) ?? album.id
        var params: [String: AnyCodable] = [
            "id": .string(targetId),
            "album_id": .string(targetId),
            "name": .string(album.name),
            "artist": .string(album.artist),
            "artwork": .string(album.artwork),
            "is_album": .bool(true)
        ]
        if let total = album.catalogTrackCount ?? album.trackCount, total > 0 {
            params["track_count"] = .int(total)
        }
        if !resolvedTracks.isEmpty {
            params["tracks"] = .array(resolvedTracks.map(Self.trackPayload))
        }
        await sendBestEffort(action: "add_playlist_to_library", params: params)
        toastMessage = AMRLocalization.format("library.added_album", en: "Added album “%@” to Library", ru: "Альбом «%@» добавлен в медиатеку", album.name)
        await refreshLibrarySections(force: true)
    }

    public func removeAlbumFromLibrary(_ album: AlbumInfo) async {
        await sendBestEffort(
            action: "remove_from_library",
            params: [
                "type": .string("album"),
                "id": .string(album.id),
                "album_id": .string(album.id),
                "name": .string(album.name),
                "artist": .string(album.artist)
            ]
        )
        albums.removeAll { $0.id == album.id || ($0.name.caseInsensitiveCompare(album.name) == .orderedSame && $0.artist.caseInsensitiveCompare(album.artist) == .orderedSame) }
        recentAlbums.removeAll { $0.id == album.id || ($0.name.caseInsensitiveCompare(album.name) == .orderedSame && $0.artist.caseInsensitiveCompare(album.artist) == .orderedSame) }
        toastMessage = AMRLocalization.format("library.removed_album", en: "Removed album “%@”", ru: "Альбом «%@» удалён из медиатеки", album.name)
        await refreshLibrarySections(force: true)
    }

    public func addCatalogPlaylistToLibrary(_ playlist: PlaylistInfo, tracks: [TrackInfo]? = nil) async {
        var params: [String: AnyCodable] = [
            "name": .string(playlist.name),
            "is_album": .bool(false)
        ]
        if let id = playlist.catalogId ?? playlist.id, !id.isEmpty {
            params["id"] = .string(id)
            params["playlist_id"] = .string(id)
        }
        if let art = playlist.artworkUrl, !art.isEmpty {
            params["artwork"] = .string(art)
        }
        if let tracks, !tracks.isEmpty {
            params["tracks"] = .array(tracks.map(Self.trackPayload))
        }
        await sendBestEffort(action: "add_playlist_to_library", params: params)
        toastMessage = AMRLocalization.format("library.added_playlist", en: "Added playlist “%@”", ru: "Плейлист «%@» добавлен", playlist.name)
        await refreshPlaylists(force: true)
    }

    public func removePlaylistFromLibrary(_ playlist: PlaylistInfo) async {
        guard !playlist.isProtectedSystemPlaylist else {
            bannerError = AMRLocalization.string(
                "library.protected_playlist",
                en: "System playlists cannot be deleted.",
                ru: "Системный плейлист нельзя удалить."
            )
            return
        }
        var params: [String: AnyCodable] = [
            "type": .string("playlist"),
            "name": .string(playlist.name)
        ]
        if let id = playlist.id, !id.isEmpty {
            params["id"] = .string(id)
            params["playlist_id"] = .string(id)
        }
        await sendBestEffort(action: "remove_from_library", params: params)
        playlists.removeAll { $0.stableId == playlist.stableId || $0.name.caseInsensitiveCompare(playlist.name) == .orderedSame }
        toastMessage = AMRLocalization.format("library.removed_playlist", en: "Removed playlist “%@”", ru: "Плейлист «%@» удалён", playlist.name)
        await refreshPlaylists(force: true)
    }

    public func removeArtistFromLibrary(artist: String, id: String? = nil) async {
        let trimmed = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        var params: [String: AnyCodable] = [
            "type": .string("artist"),
            "artist": .string(trimmed),
            "name": .string(trimmed)
        ]
        if let id, !id.isEmpty {
            params["id"] = .string(id)
        }
        await sendBestEffort(action: "remove_from_library", params: params)
        artists.removeAll { $0.name.caseInsensitiveCompare(trimmed) == .orderedSame }
        albums.removeAll { $0.artist.caseInsensitiveCompare(trimmed) == .orderedSame }
        toastMessage = AMRLocalization.format("library.removed_artist", en: "Removed artist “%@” from Library", ru: "Артист «%@» удалён из медиатеки", trimmed)
        await refreshLibrarySections(force: true)
    }

    public func isTrackInLibrary(_ track: TrackInfo) -> Bool {
        if track.isLocal == true { return true }
        return songs.contains {
            ($0.id == track.id && !track.id.isEmpty)
                || ($0.name.caseInsensitiveCompare(track.name) == .orderedSame
                    && $0.artist.caseInsensitiveCompare(track.artist) == .orderedSame)
        }
    }

    public func isAlbumInLibrary(_ album: AlbumInfo) -> Bool {
        if album.inLibrary == true || album.isCompleteInLibrary == true || album.isLibraryView == true {
            return true
        }
        return albums.contains {
            (!$0.id.isEmpty && $0.id == album.id)
                || ($0.name.caseInsensitiveCompare(album.name) == .orderedSame
                    && $0.artist.caseInsensitiveCompare(album.artist) == .orderedSame)
        }
    }

    public func isPlaylistInLibrary(_ playlist: PlaylistInfo) -> Bool {
        if playlist.isLocal == true || playlist.inLibrary == true { return true }
        return playlists.contains {
            $0.name.caseInsensitiveCompare(playlist.name) == .orderedSame
                || ($0.id != nil && $0.id == playlist.id)
        }
    }

    public func fetchPlaylistTracks(_ playlist: PlaylistInfo) async throws -> [TrackInfo] {
        guard let transport = activeTransport else { throw AMRTransportError.notConnected }
        var params: [String: AnyCodable] = ["name": .string(playlist.name)]
        if let id = playlist.id, !id.isEmpty {
            params["id"] = .string(id)
        }
        if let url = playlist.url, !url.isEmpty {
            params["url"] = .string(url)
        }
        let env = try await transport.request(action: "get_playlist_tracks", params: params)
        let response = try env.decode(PlaylistTracksResponse.self)
        if !response.tracks.isEmpty {
            storeCachedPlaylistTracks(response.tracks, name: playlist.name, id: response.id ?? playlist.id)
        } else if let cached = cachedPlaylistTracks(for: playlist), !cached.isEmpty {
            return cached
        }
        return response.tracks
    }

    public func cachedPlaylistTracks(for playlist: PlaylistInfo) -> [TrackInfo]? {
        if let idKey = playlistCacheIdKey(playlist.id), let tracks = playlistTracksByKey[idKey], !tracks.isEmpty {
            return tracks
        }
        let nameKey = playlistCacheNameKey(playlist.name)
        if let tracks = playlistTracksByKey[nameKey], !tracks.isEmpty {
            return tracks
        }
        return nil
    }

    private func storeCachedPlaylistTracks(_ tracks: [TrackInfo], name: String, id: String?) {
        guard !tracks.isEmpty else { return }
        if let idKey = playlistCacheIdKey(id) {
            playlistTracksByKey[idKey] = tracks
        }
        let nameKey = playlistCacheNameKey(name)
        if nameKey != "name:" {
            playlistTracksByKey[nameKey] = tracks
        }
    }

    private func playlistCacheIdKey(_ id: String?) -> String? {
        guard let trimmed = id?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return "id:\(trimmed.lowercased())"
    }

    private func playlistCacheNameKey(_ name: String) -> String {
        "name:\(name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())"
    }

    public func search(
        query: String,
        scope: String = "all",
        offset: Int = 0,
        limit: Int = 25,
        requestId: Int
    ) async throws -> SearchResponse {
        guard let transport = activeTransport else { throw AMRTransportError.notConnected }
        let env = try await transport.request(
            action: "search",
            params: [
                "query": .string(query),
                "scope": .string(scope),
                "offset": .int(offset),
                "limit": .int(limit),
                "request_id": .int(requestId)
            ]
        )
        return try env.decode(SearchResponse.self)
    }

    public func curateAI(prompt: String, autoPlay: Bool = false, requestId: Int) async throws -> AICurateResult {
        guard let transport = activeTransport else { throw AMRTransportError.notConnected }
        let env = try await transport.request(
            action: "ai_curate",
            params: [
                "prompt": .string(prompt),
                "auto_play": .bool(autoPlay),
                "request_id": .int(requestId)
            ],
            timeout: .seconds(45)
        )
        return try env.decode(AICurateResult.self)
    }

    public func buildSonicBridge(
        from: String,
        to: String,
        steps: Int = 12,
        autoPlay: Bool = false,
        requestId: Int
    ) async throws -> SonicBridgeResult {
        guard let transport = activeTransport else { throw AMRTransportError.notConnected }
        let env = try await transport.request(
            action: "build_sonic_bridge",
            params: [
                "from_query": .string(from),
                "to_query": .string(to),
                "step_count": .int(steps),
                "auto_play": .bool(autoPlay),
                "request_id": .int(requestId)
            ],
            timeout: .seconds(45)
        )
        return try env.decode(SonicBridgeResult.self)
    }

    /// Plays an explicit list of search/AI/Sonic Bridge tracks matching `AMRMac` `play_search_results`.
    public func playSearchResults(
        tracks: [TrackInfo],
        startIndex: Int? = 0,
        shuffle: Bool = false,
        queueName: String? = nil,
        query: String? = nil,
        curatorPrompt: String? = nil
    ) async {
        guard !tracks.isEmpty else { return }
        let effectiveStart = shuffle ? (startIndex ?? -1) : max(0, startIndex ?? 0)
        var params: [String: AnyCodable] = [
            "tracks": .array(tracks.map(Self.trackPayload)),
            "startIndex": .int(effectiveStart),
            "pin_start_track": .bool(!shuffle || startIndex != nil),
            "shuffle": .bool(shuffle)
        ]
        if let queueName, !queueName.isEmpty {
            params["queue_name"] = .string(queueName)
        }
        if let query, !query.isEmpty {
            params["query"] = .string(query)
        }
        if let curatorPrompt, !curatorPrompt.isEmpty {
            params["curator_prompt"] = .string(curatorPrompt)
        }
        await sendBestEffort(action: "play_search_results", params: params)
    }

    /// Plays a bounded slice around `index` (matching PWA `playLibrarySongsWindow`) so large
    /// libraries never serialize thousands of tracks over WebSocket while preserving prev/next queue context.
    public func playTrackWindow(
        tracks: [TrackInfo],
        at index: Int,
        shuffle: Bool = false,
        queueName: String? = nil
    ) async {
        guard !tracks.isEmpty else { return }
        let clamped = max(0, min(tracks.count - 1, index))
        let windowRadius = 100
        let lower = max(0, clamped - 25)
        let upper = min(tracks.count, clamped + windowRadius)
        let slice = Array(tracks[lower..<upper])
        await playSearchResults(
            tracks: slice,
            startIndex: shuffle ? nil : (clamped - lower),
            shuffle: shuffle,
            queueName: queueName
        )
    }

    /// Saves a generated AI or Sonic Bridge track list into the user's Music library playlists.
    public func savePlaylistToLibrary(name: String, tracks: [TrackInfo]) async {
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !tracks.isEmpty else { return }
        await sendBestEffort(
            action: "add_playlist_to_library",
            params: [
                "name": .string(name),
                "tracks": .array(tracks.map(Self.trackPayload))
            ]
        )
        await refreshPlaylists()
    }

    /// Toggles pinned state of an AI Curator prompt on the Mac server.
    public func togglePinAIPrompt(_ item: AIPromptItem) async {
        guard let transport = activeTransport else { return }
        let params: [String: AnyCodable] = [
            "prompt": .string(item.prompt),
            "label": .string(item.label),
            "label_ru": .string(item.labelRU ?? item.label),
            "prompt_ru": .string(item.promptRU ?? item.prompt),
            "label_en": .string(item.labelEN ?? item.label),
            "prompt_en": .string(item.promptEN ?? item.prompt)
        ]
        if let env = try? await transport.request(action: "toggle_ai_pin_prompt", params: params),
           let updated = try? env.decode(AICuratorSettings.self),
           (!updated.suggestions.isEmpty || !updated.pinned.isEmpty) {
            self.aiCuratorSettings = updated
            return
        }
        // Fallback: toggle locally and keep server notified cleanly
        if var settings = self.aiCuratorSettings {
            let clean = item.prompt.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let idx = settings.pinned.firstIndex(where: { $0.prompt.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == clean }) {
                settings.pinned.remove(at: idx)
            } else {
                var pinnedCopy = item
                pinnedCopy.isPinned = true
                settings.pinned.insert(pinnedCopy, at: 0)
            }
            for i in settings.suggestions.indices {
                let pKey = settings.suggestions[i].prompt.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                settings.suggestions[i].isPinned = settings.pinned.contains {
                    $0.prompt.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == pKey
                }
            }
            self.aiCuratorSettings = settings
        }
    }

    private static func trackPayload(_ track: TrackInfo) -> AnyCodable {
        var dict: [String: AnyCodable] = [
            "id": .string(track.id),
            "name": .string(track.name),
            "artist": .string(track.artist),
            "album": .string(track.album),
            "duration": .double(track.duration),
            "artwork": .string(track.artworkUrl),
            "artwork_url": .string(track.artworkUrl),
            "has_artwork": .bool(!track.artworkUrl.isEmpty || track.hasArtwork),
            "is_local": .bool(track.isLocal ?? false)
        ]
        if let numericId = track.numericId {
            dict["numeric_id"] = .int(numericId)
        }
        if let catalogId = track.catalogId, !catalogId.isEmpty {
            dict["catalog_id"] = .string(catalogId)
        }
        if let url = track.url {
            dict["url"] = .string(url)
        }
        return .dictionary(dict)
    }

    public func fetchBooklet(
        albumId: String? = nil,
        album: String? = nil,
        artist: String? = nil,
        trackName: String? = nil,
        forceRefresh: Bool = false
    ) async throws -> BookletInfo {
        guard let transport = activeTransport else { throw AMRTransportError.notConnected }
        var params: [String: AnyCodable] = [:]
        if let albumId, !albumId.isEmpty {
            params["album_id"] = .string(albumId)
        }
        if let album, !album.isEmpty {
            params["album"] = .string(album)
        }
        if let artist, !artist.isEmpty {
            params["artist"] = .string(artist)
        }
        if let trackName, !trackName.isEmpty {
            params["track"] = .string(trackName)
        }
        if forceRefresh {
            params["refresh"] = .bool(true)
        }
        let env = try await transport.request(action: "get_digital_booklet", params: params)
        let decoded = try env.decode(BookletInfo.self)
        let key = Self.makeBookletLookupKey(
            albumId: albumId ?? decoded.albumId,
            album: album ?? decoded.albumName,
            artist: artist ?? decoded.artistName
        )
        if !key.isEmpty {
            storeBookletCache(decoded, for: key)
        }
        return decoded
    }

    public func fetchBookletPDFData(pdfURLString: String) async throws -> Data {
        guard let transport = activeTransport else { throw AMRTransportError.notConnected }
        return try await transport.fetchHTTPData(pathAndQuery: pdfURLString)
    }

    private static func makeMotionLookupKey(for track: TrackInfo?) -> String {
        guard let track else { return "" }
        let album = track.album.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let artist = track.artist.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let title = track.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !title.isEmpty || !album.isEmpty else { return "" }
        return "\(album)|\(artist)|\(title)"
    }

    private func scheduleMotionArtworkCheck(for track: TrackInfo?, lookupKey: String) {
        motionCheckTask?.cancel()
        lastMotionCheckKey = lookupKey

        guard let track, !lookupKey.isEmpty, !isDemoMode else {
            currentMotionArtworkURL = nil
            currentMotionArtworkHeaders = [:]
            return
        }

        if let cachedPath = motionURLCache[lookupKey] {
            if cachedPath.isEmpty {
                currentMotionArtworkURL = nil
                currentMotionArtworkHeaders = [:]
            } else {
                Task { [weak self] in
                    await self?.applyResolvedMotionPath(cachedPath, expectedKey: lookupKey)
                }
            }
            return
        }

        currentMotionArtworkURL = nil
        currentMotionArtworkHeaders = [:]
        // CRITICAL: Never pass `track.catalogId` (a song ID!) as `album_id` — only pass a real extracted album ID if available.
        let reqAlbumId = track.extractedCatalogAlbumId
        let reqTrack = track.name
        let reqArtist = track.artist
        let reqAlbum = track.album

        motionCheckTask = Task { [weak self] in
            guard let self, let transport = self.activeTransport else { return }
            var params: [String: AnyCodable] = [
                "track": .string(reqTrack),
                "artist": .string(reqArtist),
                "album": .string(reqAlbum)
            ]
            if let reqAlbumId, !reqAlbumId.isEmpty {
                params["album_id"] = .string(reqAlbumId)
            }
            guard let env = try? await transport.request(action: "get_motion_artwork", params: params, timeout: .seconds(12)),
                  !Task.isCancelled,
                  let resp = try? env.decode(MotionArtworkResponse.self) else {
                return
            }
            let cleanURL = resp.motionURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if self.motionURLCache.count >= 200 {
                self.motionURLCache.removeAll()
            }
            self.motionURLCache[lookupKey] = cleanURL
            await self.applyResolvedMotionPath(cleanURL, expectedKey: lookupKey)
        }
    }

    public func resolveRawArtworkData(for artworkPath: String?) async -> Data? {
        guard let raw = artworkPath?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let resolved = try? await artworkCacheManager.resolveArtwork(for: raw, transport: activeTransport),
           case .imageData(let data) = resolved {
            return data
        }
        return nil
    }

    private func applyResolvedMotionPath(_ rawPath: String, expectedKey: String) async {
        guard !rawPath.isEmpty,
              let transport = activeTransport,
              let resolved = await transport.resolveAuthenticatedEndpoint(pathOrURL: rawPath) else {
            if Self.makeMotionLookupKey(for: playerStatus.track) == expectedKey {
                currentMotionArtworkURL = nil
                currentMotionArtworkHeaders = [:]
            }
            return
        }
        if Self.makeMotionLookupKey(for: playerStatus.track) == expectedKey {
            currentMotionArtworkURL = resolved.url
            currentMotionArtworkHeaders = resolved.headers
        }
    }

    public func cachedOrFetchBooklet(
        albumId: String?,
        album: String?,
        artist: String?,
        trackName: String? = nil
    ) async -> BookletInfo? {
        let key = Self.makeBookletLookupKey(albumId: albumId, album: album, artist: artist)
        guard !key.isEmpty else { return nil }
        if let hit = bookletCache[key] {
            return hit
        }
        do {
            return try await fetchBooklet(albumId: albumId, album: album, artist: artist, trackName: trackName)
        } catch {
            return nil
        }
    }

    private func scheduleBookletAvailabilityCheck(for track: TrackInfo?, lookupKey: String) {
        bookletCheckTask?.cancel()
        lastBookletCheckKey = lookupKey

        let cleanAlbum = track?.album.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard let track, !cleanAlbum.isEmpty, !lookupKey.isEmpty else {
            currentTrackBooklet = nil
            return
        }

        if let cached = bookletCache[lookupKey] {
            currentTrackBooklet = cached.isAvailable ? cached : nil
            return
        }

        // Clear stale booklet button immediately while checking new release
        currentTrackBooklet = nil

        let trackAlbumId = track.extractedCatalogAlbumId
        let trackAlbum = track.album
        let trackArtist = track.artist
        let trackTitle = track.name

        bookletCheckTask = Task { [weak self] in
            guard let self else { return }
            let fetched = await self.cachedOrFetchBooklet(
                albumId: trackAlbumId,
                album: trackAlbum,
                artist: trackArtist,
                trackName: trackTitle
            )
            guard !Task.isCancelled else { return }
            let activeKey = Self.makeBookletLookupKey(
                albumId: self.playerStatus.track?.extractedCatalogAlbumId,
                album: self.playerStatus.track?.album,
                artist: self.playerStatus.track?.artist
            )
            if activeKey == lookupKey {
                self.currentTrackBooklet = (fetched?.isAvailable == true) ? fetched : nil
            }
        }
    }

    private func storeBookletCache(_ info: BookletInfo, for key: String) {
        if bookletCache.count >= 150 {
            bookletCache.removeAll()
        }
        bookletCache[key] = info
    }

    private static func makeBookletLookupKey(albumId: String?, album: String?, artist: String?) -> String {
        let cleanAlbum = (album ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanArtist = (artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if !cleanAlbum.isEmpty {
            return "\(cleanAlbum)|\(cleanArtist)"
        }
        let cleanId = (albumId ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return cleanId
    }

    // MARK: - Additional Server Parity & Shortcut Actions

    private func syncWLEDPaletteIfEnabled(_ colors: [[Int]]) {
        guard !isDemoMode,
              wledSettings?.enabled == true,
              !colors.isEmpty,
              let transport = activeTransport else {
            return
        }
        let encodedColors: [AnyCodable] = colors.prefix(4).map { rgb in
            .array(rgb.prefix(3).map { .int($0) })
        }
        Task {
            try? await transport.send(action: "update_wled_palette", params: ["colors": .array(encodedColors)])
        }
    }

    public func fetchCatalogCharts() async {
        guard let transport = activeTransport else { return }
        struct ChartsEnvelope: Decodable {
            let songs: [TrackInfo]
        }
        do {
            let env = try await transport.request(action: "get_catalog_charts", params: [:], timeout: .seconds(12))
            if let decoded = try? env.decode(ChartsEnvelope.self), !decoded.songs.isEmpty {
                self.catalogCharts = decoded.songs
            }
        } catch {
            // Best-effort catalog charts hydration
        }
    }

    public func appendTracksToQueue(_ tracks: [TrackInfo]) async {
        guard !tracks.isEmpty else { return }
        let payload = tracks.map(Self.trackPayload)
        await sendBestEffort(action: "append_search_results", params: ["tracks": .array(payload)])
        toastMessage = AMRLocalization.format(
            "queue.appended_many",
            en: "Added %d tracks to end of queue",
            ru: "Добавлено в конец очереди: %d",
            tracks.count
        )
        if let qEnv = try? await activeTransport?.request(action: "get_queue"),
           let q = try? qEnv.decode(PlaybackQueueInfo.self) {
            self.queue = q
        }
    }

    public func deselectDLNARenderer() async {
        guard let transport = activeTransport else { return }
        do {
            _ = try await transport.request(action: "deselect_dlna_renderer")
            if let devEnv = try? await transport.request(action: "get_audio_devices"),
               let devices = try? devEnv.decode(AudioDevicesResponse.self) {
                self.audioDevices = devices
            }
            if let statusEnv = try? await transport.request(action: "get_status"),
               let updatedStatus = try? statusEnv.decode(PlayerStatus.self) {
                applyPlayerStatus(updatedStatus, trackChanged: false)
            }
            toastMessage = AMRLocalization.string(
                "signal.dlna_disconnected",
                en: "Switched back to local Mac DAC",
                ru: "Вывод возвращён на локальный ЦАП Mac"
            )
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func setVoiceDucking(_ enabled: Bool, reductionPercent: Double = 80.0) async {
        guard let transport = activeTransport else { return }
        isDuckingActive = enabled
        do {
            let env = try await transport.request(
                action: "set_ducking",
                params: [
                    "enabled": .bool(enabled),
                    "reduction": .double(reductionPercent)
                ]
            )
            struct DuckResponse: Decodable {
                let is_ducked: Bool?
                let volume: Int?
            }
            if let resp = try? env.decode(DuckResponse.self) {
                isDuckingActive = resp.is_ducked ?? enabled
                if let vol = resp.volume {
                    playerStatus.volume = vol
                }
            }
            toastMessage = enabled
                ? AMRLocalization.string("signal.duck_on", en: "Audio ducking enabled (-80%)", ru: "Приглушение звука включено (-80%)")
                : AMRLocalization.string("signal.duck_off", en: "Volume restored", ru: "Громкость восстановлена")
        } catch {
            isDuckingActive = !enabled
            bannerError = error.localizedDescription
        }
    }

    public func toggleVoiceDucking() async {
        await setVoiceDucking(!isDuckingActive)
    }

    public func updateTVLibraryConfiguration(_ config: TVLibraryConfiguration) async {
        guard let transport = activeTransport else { return }
        tvLibraryConfig = config
        let albumDicts: [AnyCodable] = config.selectedAlbums.map { item in
            .dictionary([
                "name": .string(item.name),
                "artist": .string(item.artist)
            ])
        }
        let params: [String: AnyCodable] = [
            "show_my_station": .bool(config.showMyStation),
            "show_discovery_station": .bool(config.showDiscoveryStation),
            "show_favorites_mix": .bool(config.showFavoritesMix),
            "show_heavy_rotation": .bool(config.showHeavyRotation),
            "playlists_mode": .string(config.playlistsMode),
            "selected_playlist_names": .array(config.selectedPlaylistNames.map { .string($0) }),
            "albums_mode": .string(config.albumsMode),
            "selected_albums": .array(albumDicts)
        ]
        do {
            let env = try await transport.request(action: "set_tv_library_config", params: params)
            if let updated = try? env.decode(TVLibraryConfiguration.self) {
                self.tvLibraryConfig = updated
            }
            toastMessage = AMRLocalization.string(
                "tv.config_saved",
                en: "StandBy TV library updated",
                ru: "Библиотека ТВ-режима обновлена"
            )
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func triggerCloudSyncNow() async {
        guard let transport = activeTransport else { return }
        do {
            let env = try await transport.request(action: "trigger_cloud_sync", params: [:], timeout: .seconds(15))
            if let updated = try? env.decode(CloudSyncStatus.self) {
                self.cloudSyncStatus = updated
            }
            toastMessage = AMRLocalization.string(
                "cloud.sync_triggered",
                en: "Cloud settings synchronized",
                ru: "Облачные настройки синхронизированы"
            )
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func playMyPersonalStation() async {
        let card = ExploreHeroCard(
            index: 0,
            title: AMRLocalization.string("plaque.personal_title", en: "My Station", ru: "Моя станция"),
            subtitle: "Apple Music",
            tag: "RADIO STATION",
            id: "station_personal",
            type: "station",
            artwork: "/assets/stations/personal.png"
        )
        await playHeroCard(card)
    }

    public func toggleLateNightDRCQuick() async {
        let isCurrentlyOn = lateNightDRC?.enabled == true
        let nextMode = isCurrentlyOn ? "off" : "gentle"
        await setLateNightDRCMode(nextMode)
    }

    private func sendBestEffort(action: String, params: [String: AnyCodable] = [:]) async {
        guard let transport = activeTransport else { return }
        do {
            try await transport.send(action: action, params: params)
        } catch {
            bannerError = error.localizedDescription
        }
    }
}
