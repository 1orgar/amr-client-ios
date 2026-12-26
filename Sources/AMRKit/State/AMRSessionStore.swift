import CoreGraphics
import Foundation
import Observation

public enum AMRSleepTimerMode: Equatable, Sendable {
    case off
    case countdown(endDate: Date, originalMinutes: Int)
    case endOfTrack
    case endOfAlbum(albumSignature: String)

    public var isActive: Bool {
        if case .off = self { return false }
        return true
    }
}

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
    private let reconnectGraceDuration: Duration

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
    public private(set) var isInitialStartupComplete: Bool = false
    public private(set) var hasEstablishedSessionForActiveHost: Bool = false
    public private(set) var isInitialConnectPending: Bool = false
    public private(set) var isColdLaunchHandshakeMaskActive: Bool = false
    public private(set) var isReconnectGraceActive: Bool = false
    public private(set) var isManualReconnectPending: Bool = false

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
    public private(set) var isSceneForeground: Bool = true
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
    public private(set) var signalPathTopology: SignalPathTopologyConfig = SignalPathTopologyConfig()
    public private(set) var signalPathTopologyLoaded: Bool = false
    public private(set) var stopAfterCurrent: Bool = false
    public private(set) var isAmpManualReconnectPending: Bool = false
    public private(set) var isAmpOfflineBannerVisible: Bool = false
    public private(set) var roomAcousticState: RoomAcousticState?
    public private(set) var lateNightDRC: LateNightDRCState?
    public private(set) var masteringRestoration: MasteringRestorationState?
    public private(set) var audioDevices: AudioDevicesResponse?
    public private(set) var dlnaDiscoveryStatus: DLNADiscoveryStatus = DLNADiscoveryStatus()
    public private(set) var localDMRStatus: LocalDMRStatus = LocalDMRStatus()
    public private(set) var wledSettings: WLEDSettings?
    public private(set) var aiCuratorSettings: AICuratorSettings?
    public private(set) var rtaLevels: [Double] = Array(repeating: 0.05, count: 32)
    public private(set) var liveSpectralAnalysis: SpectralAnalysisInfo?
    public private(set) var accountStatus: AccountHealthStatus?
    public private(set) var userTokenStatus: UserTokenStatus?
    public private(set) var cloudSyncStatus: CloudSyncStatus?
    public private(set) var serverInfo: ServerInfoResponse?
    public private(set) var softwareUpdateStatus: ServerSoftwareUpdateStatus?
    public private(set) var isServerRestartingForUpdate: Bool = false
    public private(set) var shareAccessQR: ShareAccessQRPayload?

    // MARK: - Alerts / Transients

    public var bannerError: String?
    public var toastMessage: String?
    public var pendingDeepLinkTarget: String?
    public private(set) var hasReceivedInitialPlayerStatus: Bool = false
    public private(set) var hasUserInitiatedPlaybackInCurrentSession: Bool = false
    public private(set) var playerPresentationRequestToken: Int = 0
    public private(set) var foregroundLandingCheckToken: Int = 0
    public var onSystemMediaSyncRequested: (@MainActor (AMRSessionStore) -> Void)?
    private var isSystemMediaSyncScheduled: Bool = false
    private var trackBoundaryWatchdogTask: Task<Void, Never>?
    private var transientStopRecoveryTask: Task<Void, Never>?

    // MARK: - Sleep Timer State
    public private(set) var sleepTimerMode: AMRSleepTimerMode = .off
    public private(set) var sleepTimerRemainingSec: Int? = nil
    public var sleepTimerFadeOutEnabled: Bool = true
    public var sleepTimerAmpStandbyEnabled: Bool = false
    private var sleepTimerTask: Task<Void, Never>?
    private var sleepTimerPreFadeVolume: Int? = nil
    private var lastWidgetSnapshotSignature: String = ""
    private var lastWidgetArtworkSignature: String = ""

    public func requestNowPlayingPresentation() {
        playerPresentationRequestToken &+= 1
    }

    private func notifySystemMediaChanged() {
        syncWidgetSnapshotIfNeeded()
        guard onSystemMediaSyncRequested != nil, !isSystemMediaSyncScheduled else { return }
        isSystemMediaSyncScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isSystemMediaSyncScheduled = false
            self.onSystemMediaSyncRequested?(self)
        }
    }

    public func syncWidgetSnapshotIfNeeded() {
        let track = playerStatus.track
        let quality = playerStatus.pwaQualityBadgeText
        let artPath = track?.resolvedArtworkPath ?? ""
        let artSig = track?.canonicalTrackSignature ?? artPath
        let activePresetName: String = {
            if let dsp = dspSettings,
               let preset = dsp.presets.first(where: { $0.id == dsp.activePresetId || $0.id == dsp.configuredPresetId }) {
                return preset.name
            }
            return ""
        }()
        let isDSDActive = (playerStatus.dspMode?.lowercased() == "sdm_dop") || (dspSettings?.mode.lowercased() == "sdm_dop")
        let isHiResActive = isDSDActive
            || (playerStatus.sourceSampleRate ?? 0) > 48_000
            || playerStatus.audioQuality.localizedCaseInsensitiveContains("Hi-Res")
            || (playerStatus.dspMode?.lowercased() == "hq_nos_pcm")
        let isSdmActive = (dspSettings?.isSdmLink == true)
            || (audioDevices?.currentDevice?.isSDMLink == true)
        let snapshot = AMRWidgetSnapshot(
            trackTitle: track?.name ?? "",
            artist: track?.artist ?? "",
            album: track?.album ?? "",
            isPlaying: playerStatus.isPlaying,
            qualityLabel: quality,
            isHiRes: isHiResActive,
            isDSD: isDSDActive,
            isSDMLink: isSdmActive,
            volume: playerStatus.effectiveVolume,
            isExternalAmpActive: playerStatus.isExternalAmpActive,
            ampPoweredOn: playerStatus.ampPoweredOn != false,
            stopAfterCurrent: stopAfterCurrent,
            lateNightEnabled: lateNightDRC?.enabled == true,
            isDucked: isDuckingActive,
            dspMode: dspSettings?.mode ?? playerStatus.dspMode ?? "passthrough",
            dspPresetName: activePresetName,
            hostName: activeHostProfile?.displayName ?? (isDemoMode ? "Demo Mac" : ""),
            artworkSignature: artSig,
            updatedAt: Date()
        )
        let sig = snapshot.dedupSignature
        if sig != lastWidgetSnapshotSignature {
            lastWidgetSnapshotSignature = sig
            AMRWidgetSnapshotStore.save(snapshot, reloadTimelines: true)
        }
        if artSig != lastWidgetArtworkSignature {
            lastWidgetArtworkSignature = artSig
            if artPath.isEmpty {
                AMRWidgetSnapshotStore.saveArtworkData(nil, reloadTimelines: true)
            } else {
                Task.detached(priority: .utility) { [weak self] in
                    guard let self else { return }
                    let rawData = await self.resolveRawArtworkData(for: artPath)
                    AMRWidgetSnapshotStore.saveArtworkData(rawData, reloadTimelines: true)
                }
            }
        }
    }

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
    private var lastRequestedPaletteTrackSig: String?
    private var lastServerVisionURL: String?
    private var lastServerVisionTrackSig: String?
    private var lastTrackChangeAt: ContinuousClock.Instant?
    private var pendingPauseUntil: ContinuousClock.Instant?
    private var rtaSpectralResetCounter: Int = 0
    private var foregroundSpectralPollTask: Task<Void, Never>?
    private var bookletCheckTask: Task<Void, Never>?
    private var lastBookletCheckKey: String?
    private var bookletCache: [String: BookletInfo] = [:]
    private var motionCheckTask: Task<Void, Never>?
    private var lastMotionCheckKey: String?
    private var motionURLCache: [String: String] = [:]
    private var repeatSequence: Int = 1
    private var activeRTAConsumers: Set<UUID> = []
    private var rtaPollingTask: Task<Void, Never>?
    private var rtaPollingToken = UUID()
    private var volumeThrottleTask: Task<Void, Never>?
    private var lastVolumeSendAt: ContinuousClock.Instant?
    private var pendingThrottledVolume: Int?
    private var preSoftMuteVolume: Int = 25
    private var hasReceivedAmpStatusFromServer: Bool = false
    private var pendingAmpPowerUntil: ContinuousClock.Instant?
    private var pendingStopAfterUntil: ContinuousClock.Instant?
    private var ampManualReconnectTask: Task<Void, Never>?
    private var ampOfflineGraceTask: Task<Void, Never>?
    private var queueMutationSeq: Int = 0
    private var pendingQueueMutations: Int = 0
    private var lastQueueMutationSentAt: ContinuousClock.Instant?
    private var isQueueDragActive: Bool = false
    private var deferredQueueDuringDrag: PlaybackQueueInfo?
    private var lastFullHydrationHostId: String?
    private var lastFullHydrationAt: Date?
    private var didRotateIdentityForCurrentConnect: Bool = false
    private var lastConnectInviteToken: String?
    private var pendingForegroundLandingCheck: Bool = false
    private var bootstrapInFlightTask: Task<Void, Never>?
    private var initialConnectTask: Task<Void, Never>?
    private var coldLaunchMaskTask: Task<Void, Never>?
    private var reconnectGraceTask: Task<Void, Never>?
    private var manualRetryIndicatorTask: Task<Void, Never>?
    private var serverUpdateRestartGraceTask: Task<Void, Never>?
    private var preRestartServerVersion: String?
    private var lastNotifiedServerUpdateVersion: String?
    private var hasCompletedInitialSoftwareUpdateHydration: Bool = false
    private var lastForegroundWakeAt: ContinuousClock.Instant?
    private var connectionGeneration: UInt64 = 0

    private struct OptimisticPlaybackLaunch {
        let startedAt: ContinuousClock.Instant
        let previousStatus: PlayerStatus
        let targetName: String
        let isRadio: Bool
    }
    private var activeOptimisticLaunch: OptimisticPlaybackLaunch?
    private var optimisticLaunchTask: Task<Void, Never>?

    private struct OptimisticAddedTrackEntry {
        let track: TrackInfo
        let addedAt: Date
    }
    private var optimisticAddedTracks: [OptimisticAddedTrackEntry] = []
    private static let optimisticAddedTrackTTL: TimeInterval = 300
    private static let maxOptimisticAddedTracks = 100

    public init(
        deviceName: String = "iPhone",
        deviceType: AMRClientDeviceType = .mobile,
        identityStore: KeychainIdentityStore = KeychainIdentityStore(),
        hostProfileStore: HostProfileStore = HostProfileStore(),
        libraryCacheStore: LibraryCacheStore = LibraryCacheStore(),
        artworkCacheManager: ArtworkCacheManager = .shared,
        bonjourService: BonjourDiscoveryService? = nil,
        reconnectGraceDuration: Duration = .milliseconds(2500),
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
        self.reconnectGraceDuration = reconnectGraceDuration
        self.transportFactory = transportFactory
    }

    // MARK: - Derived Properties

    public var isDemoMode: Bool {
        if case .demo = connectionState { return true }
        return activeTransport?.isDemo == true
    }

    /// True only while a live server session (`.connected` / `.demo`) is active,
    /// or during the bounded ~2.5s silent wake/reconnect grace window of an already-connected session
    /// (extended automatically while the Mac server restarts after an OTA update).
    public var canDisplayConnectedShell: Bool {
        if isDemoMode { return true }
        if case .connected = connectionState { return true }
        guard activeHostProfile != nil,
              deviceAuth?.removed != true,
              hasEstablishedSessionForActiveHost,
              (isReconnectGraceActive || isServerRestartingForUpdate) else {
            return false
        }
        return true
    }

    public var effectiveServerVersion: String {
        let candidates: [String?] = [
            softwareUpdateStatus?.currentVersion,
            serverInfo?.version,
            activeHostProfile?.serverVersion
        ]
        for raw in candidates {
            if let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
                return trimmed
            }
        }
        return "3.1.0"
    }

    public var hasAvailableServerUpdate: Bool {
        if isDemoMode { return false }
        if let sw = softwareUpdateStatus {
            return sw.updateAvailable
        }
        return serverInfo?.updateAvailable == true
    }

    public var shouldShowServerUpdateIndicator: Bool {
        guard !isDemoMode else { return false }
        if isServerRestartingForUpdate { return true }
        if let sw = softwareUpdateStatus, sw.phase.isInstallingOrRestarting {
            return true
        }
        return hasAvailableServerUpdate
    }

    public var canRemoteInstallServerUpdate: Bool {
        guard !isDemoMode, hasAvailableServerUpdate else { return false }
        let canModifyLibrary = deviceAuth?.allowLibraryModification ?? true
        let canSelectDAC = deviceAuth?.allowDACSelection ?? true
        let canInstallServer = softwareUpdateStatus?.canInstallRemotely ?? true
        return canModifyLibrary && canSelectDAC && canInstallServer
    }

    /// True when a saved host profile is targeted, Demo Mode is off, and the initial connection attempt
    /// or silent reconnect grace window has expired without reaching the server.
    public var isServerUnreachable: Bool {
        guard activeHostProfile != nil, !isDemoMode else { return false }
        switch connectionState {
        case .connected, .demo, .awaitingApproval:
            return false
        case .connecting, .authenticating, .reconnecting, .failed, .disconnected:
            return !canDisplayConnectedShell && !isInitialConnectPending
        }
    }

    private func beginInitialConnectWindow() {
        initialConnectTask?.cancel()
        isInitialConnectPending = true
        let window = reconnectGraceDuration
        initialConnectTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: window)
            guard !Task.isCancelled, let self else { return }
            self.isInitialConnectPending = false
            self.notifySystemMediaChanged()
        }
    }

    private func clearInitialConnectWindow() {
        initialConnectTask?.cancel()
        initialConnectTask = nil
        isInitialConnectPending = false
        coldLaunchMaskTask?.cancel()
        coldLaunchMaskTask = nil
        isColdLaunchHandshakeMaskActive = false
    }

    private func beginColdLaunchHandshakeMask() {
        coldLaunchMaskTask?.cancel()
        isColdLaunchHandshakeMaskActive = true
        coldLaunchMaskTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(750))
            guard !Task.isCancelled, let self else { return }
            self.isColdLaunchHandshakeMaskActive = false
        }
    }

    private func beginReconnectGraceWindow(duration: Duration? = nil) {
        reconnectGraceTask?.cancel()
        isReconnectGraceActive = true
        let window = duration ?? reconnectGraceDuration
        reconnectGraceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: window)
            guard !Task.isCancelled, let self else { return }
            self.expireReconnectGraceNow()
        }
    }

    private func clearReconnectGraceOnConnected() {
        clearInitialConnectWindow()
        reconnectGraceTask?.cancel()
        reconnectGraceTask = nil
        isReconnectGraceActive = false
        manualRetryIndicatorTask?.cancel()
        manualRetryIndicatorTask = nil
        isManualReconnectPending = false
    }

    private func expireReconnectGraceNow() {
        reconnectGraceTask?.cancel()
        reconnectGraceTask = nil
        isReconnectGraceActive = false
        defer { notifySystemMediaChanged() }
        if case .connected = connectionState { return }
        if isDemoMode { return }
        if playerStatus.isPlaying {
            let frozenPos = scrubberClock.position()
            playerStatus.position = frozenPos
            playerStatus.playerState = "paused"
            scrubberClock.synchronize(
                position: frozenPos,
                duration: playerStatus.duration,
                isPlaying: false
            )
        }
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
        if isInitialStartupComplete { return }
        if let inFlight = bootstrapInFlightTask {
            await inFlight.value
            return
        }
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performBootstrapOnLaunch()
        }
        bootstrapInFlightTask = task
        await task.value
        bootstrapInFlightTask = nil
    }

    private func performBootstrapOnLaunch() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--demo") {
            await startDemoMode()
            return
        }
        #endif
        UserDefaults.standard.removeObject(forKey: "amr.preferred_language.v1")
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
        var loadedProfiles = await hostProfileStore.loadProfiles()
        if loadedProfiles.isEmpty,
           let backup = try? await identityStore.loadHostProfilesBackup(),
           !backup.profiles.isEmpty {
            for profile in backup.profiles.reversed() {
                _ = await hostProfileStore.upsert(profile)
            }
            await hostProfileStore.setLastActiveHostId(backup.lastActiveHostId)
            loadedProfiles = await hostProfileStore.loadProfiles()
        }
        self.savedProfiles = loadedProfiles

        // First launch: no active host saved -> stay cleanly on Welcome screen (do NOT auto-start Bonjour).
        if let lastHost = await hostProfileStore.activeProfile() {
            beginColdLaunchHandshakeMask()
            await connect(to: lastHost, inviteToken: nil)
        }

        self.isInitialStartupComplete = true
    }

    public func connect(to profile: HostProfile, inviteToken: String? = nil) async {
        await performConnect(to: profile, inviteToken: inviteToken, isIdentityRotationRetry: false)
    }

    private func performConnect(
        to profile: HostProfile,
        inviteToken: String?,
        isIdentityRotationRetry: Bool
    ) async {
        connectionGeneration &+= 1
        let gen = connectionGeneration

        bonjourService.stopBrowsing()
        bannerError = nil
        if !isIdentityRotationRetry {
            didRotateIdentityForCurrentConnect = false
        }
        lastConnectInviteToken = inviteToken

        if deviceId.isEmpty {
            let resolvedId = (try? await identityStore.deviceId()) ?? UUID().uuidString.lowercased()
            guard connectionGeneration == gen else { return }
            self.deviceId = resolvedId
        }

        var updated = profile
        updated.lastConnectedAt = Date()
        let persisted = await hostProfileStore.upsert(updated)
        guard connectionGeneration == gen else { return }
        await hostProfileStore.setLastActiveHostId(persisted.id)
        guard connectionGeneration == gen else { return }
        self.savedProfiles = await hostProfileStore.loadProfiles()
        guard connectionGeneration == gen else { return }
        try? await identityStore.saveHostProfilesBackup(self.savedProfiles, lastActiveHostId: persisted.id)
        guard connectionGeneration == gen else { return }
        let isSwitchingHosts = activeHostProfile?.id != persisted.id
        self.activeHostProfile = persisted
        self.deviceAuth = nil

        await teardownTransport()
        guard connectionGeneration == gen else { return }
        if isSwitchingHosts {
            playerStatus = PlayerStatus()
            scrubberClock.reset()
            clearTransientCatalogState()
        }

        let cachedSnapshot = await libraryCacheStore.loadSnapshot(for: persisted.id)
        guard connectionGeneration == gen else { return }
        if let cachedSnapshot {
            applyCachedSnapshot(cachedSnapshot)
        }

        let storedSecret = try? await identityStore.resolveDeviceSecret(for: persisted)
        guard connectionGeneration == gen else { return }
        self.hasEstablishedSessionForActiveHost = (storedSecret != nil || cachedSnapshot != nil)
        expireReconnectGraceNow()
        beginInitialConnectWindow()

        let registration = AMRClientRegistrationInfo(
            deviceId: deviceId,
            deviceName: deviceName,
            deviceType: deviceType,
            lockScreenControls: preferLockScreenControls,
            inviteToken: inviteToken,
            deviceSecret: storedSecret
        )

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
        connectionGeneration &+= 1
        let gen = connectionGeneration
        self.isInitialStartupComplete = true
        bonjourService.stopBrowsing()
        bannerError = nil
        await teardownTransport()
        guard connectionGeneration == gen else { return }

        if deviceId.isEmpty {
            let resolvedId = (try? await identityStore.deviceId()) ?? UUID().uuidString.lowercased()
            guard connectionGeneration == gen else { return }
            self.deviceId = resolvedId
        }

        let demoProfile = HostProfile(
            id: "amr-demo-mac",
            displayName: "Studio Mac Pro (Demo)",
            host: "127.0.0.1",
            port: 8080,
            resolvedIP: "127.0.0.1",
            mDNSHostname: "studio-mac-pro.local",
            serverVersion: "3.1.0-demo"
        )
        self.activeHostProfile = demoProfile
        self.deviceAuth = nil
        self.hasEstablishedSessionForActiveHost = true
        clearReconnectGraceOnConnected()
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
        connectionGeneration &+= 1
        let gen = connectionGeneration
        let wasDemo = isDemoMode
        await teardownTransport()
        guard connectionGeneration == gen else { return }
        await hostProfileStore.setLastActiveHostId(nil)
        guard connectionGeneration == gen else { return }
        if !wasDemo {
            let profiles = await hostProfileStore.loadProfiles()
            guard connectionGeneration == gen else { return }
            self.savedProfiles = profiles
            try? await identityStore.saveHostProfilesBackup(profiles, lastActiveHostId: nil)
            guard connectionGeneration == gen else { return }
        }
        activeHostProfile = nil
        deviceAuth = nil
        hasEstablishedSessionForActiveHost = false
        clearReconnectGraceOnConnected()
        connectionState = .disconnected
        scrubberClock.reset()
        playerStatus = PlayerStatus()
        clearTransientCatalogState()
        notifySystemMediaChanged()
    }

    public func reconnectNow() async {
        guard !isDemoMode else { return }
        manualRetryIndicatorTask?.cancel()
        isManualReconnectPending = true
        let window = reconnectGraceDuration
        manualRetryIndicatorTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: window)
            guard !Task.isCancelled, let self else { return }
            self.isManualReconnectPending = false
        }
        if let activeTransport {
            await activeTransport.reconnectNow()
        } else if let host = activeHostProfile {
            await connect(to: host, inviteToken: nil)
            clearInitialConnectWindow()
            expireReconnectGraceNow()
        }
    }

    public func forgetHost(_ profile: HostProfile) async {
        if activeHostProfile?.id == profile.id {
            await disconnectAndReturnToWelcome()
        }
        await hostProfileStore.remove(id: profile.id)
        try? await identityStore.removeDeviceSecrets(for: profile)
        try? await libraryCacheStore.clearSnapshot(for: profile.id)
        savedProfiles = await hostProfileStore.loadProfiles()
        let nextActiveId = await hostProfileStore.lastActiveHostId()
        try? await identityStore.saveHostProfilesBackup(savedProfiles, lastActiveHostId: nextActiveId)
    }

    public func setSceneForeground(_ foreground: Bool) {
        guard isSceneForeground != foreground else { return }
        isSceneForeground = foreground
        reevaluateRTAPolling()
        reevaluateForegroundSpectralPolling()
        if !foreground {
            motionCheckTask?.cancel()
            motionCheckTask = nil
            currentMotionArtworkURL = nil
            currentMotionArtworkHeaders = [:]
            lastMotionCheckKey = ""
        } else {
            let artURL = playerStatus.track?.resolvedArtworkPath ?? ""
            let trackSig = playerStatus.track?.canonicalTrackSignature ?? ""
            let isSameTrackAlreadyRequested = !trackSig.isEmpty && trackSig == lastRequestedPaletteTrackSig
            if !isSameTrackAlreadyRequested && artURL != lastRequestedPaletteURL {
                scheduleAIArtworkPaletteRefresh(artworkURL: artURL, trackId: playerStatus.track?.numericId, trackSignature: trackSig)
            }
            let bKey = Self.makeBookletLookupKey(
                albumId: playerStatus.track?.extractedCatalogAlbumId,
                album: playerStatus.track?.album,
                artist: playerStatus.track?.artist
            )
            if bKey != lastBookletCheckKey {
                scheduleBookletAvailabilityCheck(for: playerStatus.track, lookupKey: bKey)
            }
            let mKey = Self.makeMotionLookupKey(for: playerStatus.track)
            if mKey != lastMotionCheckKey {
                scheduleMotionArtworkCheck(for: playerStatus.track, lookupKey: mKey)
            }
        }
    }

    public func handleScenePhaseActive() async {
        setSceneForeground(true)
        guard let activeTransport else { return }
        lastForegroundWakeAt = .now
        pendingForegroundLandingCheck = true
        if isDemoMode {
            pendingForegroundLandingCheck = false
            foregroundLandingCheckToken &+= 1
            return
        }

        if case .awaitingApproval = connectionState {
            do {
                _ = try await activeTransport.request(action: "get_device_status", params: [:], timeout: .milliseconds(2500))
            } catch {
                await activeTransport.reconnectNow()
            }
            return
        }

        guard deviceAuth?.removed != true else { return }

        // 1. Probe or immediately reconnect half-open / sleeping WebSocket with zero backoff delay
        await activeTransport.ensureHealthyConnectionOnWake()

        // 2. Fetch live PlayerStatus immediately via ready WebSocket or stateless HTTP fast-path (< 15 ms)
        if await activeTransport.isImmediatelyReadyForCommands {
            do {
                let envelope = try await activeTransport.request(action: "get_status", params: [:], timeout: .milliseconds(1500))
                if let freshStatus = try? envelope.decode(PlayerStatus.self) {
                    applyPlayerStatus(freshStatus, trackChanged: false)
                    hasReceivedInitialPlayerStatus = true
                    if pendingForegroundLandingCheck {
                        pendingForegroundLandingCheck = false
                        foregroundLandingCheckToken &+= 1
                    }
                    return
                }
            } catch {
                await activeTransport.reconnectNow()
            }
        }

        if let host = activeHostProfile {
            let secret = try? await identityStore.resolveDeviceSecret(for: host)
            if let freshHTTPStatus = try? await AMRHTTPClient.shared.fetchPlayerStatus(
                profile: host,
                deviceId: deviceId,
                deviceSecret: secret
            ) {
                applyPlayerStatus(freshHTTPStatus, trackChanged: false)
                hasReceivedInitialPlayerStatus = true
                if pendingForegroundLandingCheck {
                    pendingForegroundLandingCheck = false
                    foregroundLandingCheckToken &+= 1
                }
            }
        }
    }

    private func loadPersistedHostAndIdentityIfNeeded() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--demo") {
            return
        }
        #endif
        if deviceId.isEmpty {
            self.deviceId = (try? await identityStore.deviceId()) ?? UUID().uuidString.lowercased()
            if let customName = try? await identityStore.customDeviceName(), !customName.isEmpty {
                self.deviceName = customName
            }
        }
        if activeHostProfile == nil && !isDemoMode {
            self.preferLockScreenControls = await hostProfileStore.preferLockScreenControls()
            self.preferHardwareVolumeControls = await hostProfileStore.preferHardwareVolumeControls()
            var loadedProfiles = await hostProfileStore.loadProfiles()
            if loadedProfiles.isEmpty,
               let backup = try? await identityStore.loadHostProfilesBackup(),
               !backup.profiles.isEmpty {
                for profile in backup.profiles.reversed() {
                    _ = await hostProfileStore.upsert(profile)
                }
                await hostProfileStore.setLastActiveHostId(backup.lastActiveHostId)
                loadedProfiles = await hostProfileStore.loadProfiles()
            }
            self.savedProfiles = loadedProfiles
            if let lastHost = await hostProfileStore.activeProfile() {
                self.activeHostProfile = lastHost
                let secret = try? await identityStore.resolveDeviceSecret(for: lastHost)
                self.hasEstablishedSessionForActiveHost = (secret != nil)
            }
        }
    }

    private func wakeTransportNonBlocking() {
        Task { @MainActor [weak self] in
            guard let self, !self.isDemoMode, self.deviceAuth?.removed != true else { return }
            if let activeTransport = self.activeTransport {
                await activeTransport.ensureHealthyConnectionOnWake()
            } else if let host = self.activeHostProfile {
                await self.connect(to: host, inviteToken: nil)
                self.isInitialStartupComplete = true
            }
        }
    }

    /// Executes Lock Screen Live Activity, Dynamic Island, Control Center, and Siri Shortcut commands
    /// over stateless HTTP `/api/media` (`5–12 ms`) when waking from sleep so dead TCP WebSockets never cause lag.
    public func executeBackgroundIntentCommand(_ command: AMRPlaybackIntentCommand) async {
        await loadPersistedHostAndIdentityIfNeeded()

        if isDemoMode {
            switch command {
            case .playPause: await togglePlayPause()
            case .nextTrack: await nextTrack()
            case .previousTrack: await previousTrack()
            case .toggleFavorite: await toggleFavorite()
            case .playPersonalStation: await playMyPersonalStation()
            case .toggleLateNightDRC: await toggleLateNightDRCQuick()
            case .toggleVoiceDucking: await toggleVoiceDucking()
            case .toggleStopAfterCurrent: await toggleStopAfterCurrent()
            case .toggleAmpPower: await toggleAmpPower()
            case .cycleDSPPreset: await cycleDSPPresetQuick()
            }
            return
        }

        if let host = activeHostProfile {
            let secret = try? await identityStore.resolveDeviceSecret(for: host)
            let devId = deviceId

            let fastHTTPTarget: (endpoint: String, params: [String: AnyCodable], isTrackSkip: Bool)? = {
                switch command {
                case .playPause:
                    let resolvedEndpoint: String = {
                        guard playerStatus.track != nil else { return "play_pause" }
                        return playerStatus.isPlaying ? "pause" : "play"
                    }()
                    return (resolvedEndpoint, [:], false)
                case .nextTrack:
                    return ("next", [:], true)
                case .previousTrack:
                    return ("previous", [:], true)
                case .toggleVoiceDucking:
                    let nextDuck = !isDuckingActive
                    return ("set_ducking", ["enabled": .bool(nextDuck), "reduction": .double(80.0)], false)
                case .toggleFavorite, .playPersonalStation, .toggleLateNightDRC, .toggleStopAfterCurrent, .toggleAmpPower, .cycleDSPPreset:
                    return nil
                }
            }()

            if let target = fastHTTPTarget {
                let priorPlayerState = playerStatus.playerState
                let priorPos = playerStatus.position
                let priorDucking = isDuckingActive

                if command == .playPause, playerStatus.track != nil {
                    let wasPlayingBeforeTap = playerStatus.isPlaying
                    if wasPlayingBeforeTap {
                        clearOptimisticPlaybackLaunch()
                        pendingPauseUntil = ContinuousClock.now + .seconds(2)
                        playerStatus.isBuffering = false
                        playerStatus.isStagingBuffer = false
                        playerStatus.loadingStage = nil
                    } else {
                        pendingPauseUntil = nil
                    }
                    let livePos = scrubberClock.position()
                    playerStatus.position = livePos
                    playerStatus.playerState = wasPlayingBeforeTap ? "paused" : "playing"
                    scrubberClock.synchronize(
                        position: livePos,
                        duration: playerStatus.duration,
                        isPlaying: playerStatus.isPlaying
                    )
                } else if command == .toggleVoiceDucking {
                    isDuckingActive.toggle()
                }

                wakeTransportNonBlocking()

                if (try? await AMRHTTPClient.shared.postMediaCommand(
                    profile: host,
                    endpoint: target.endpoint,
                    params: target.params,
                    deviceId: devId,
                    deviceSecret: secret
                )) != nil {
                    beginReconnectGraceWindow()
                    try? await Task.sleep(for: .milliseconds(target.isTrackSkip ? 260 : 250))
                    guard !self.isDemoMode, self.activeHostProfile?.id == host.id else { return }
                    if let fresh = try? await AMRHTTPClient.shared.fetchPlayerStatus(
                        profile: host,
                        deviceId: devId,
                        deviceSecret: secret
                    ) {
                        guard !self.isDemoMode, self.activeHostProfile?.id == host.id else { return }
                        applyPlayerStatus(fresh, trackChanged: target.isTrackSkip)
                    }
                    return
                }

                // Revert optimistic state if stateless HTTP failed so an unreachable server never fakes playback
                pendingPauseUntil = nil
                playerStatus.playerState = priorPlayerState
                playerStatus.position = priorPos
                scrubberClock.synchronize(
                    position: priorPos,
                    duration: playerStatus.duration,
                    isPlaying: playerStatus.isPlaying
                )
                isDuckingActive = priorDucking
            }
        }

        await ensureReadyForBackgroundIntent()
        if !isDemoMode {
            if case .connected = connectionState {
                // Connected over WebSocket — proceed to dispatch command
            } else {
                expireReconnectGraceNow()
                return
            }
        }
        switch command {
        case .playPause:
            await togglePlayPause()
        case .nextTrack:
            await nextTrack()
        case .previousTrack:
            await previousTrack()
        case .toggleFavorite:
            await toggleFavorite(awaitAck: true)
        case .playPersonalStation:
            await playMyPersonalStation(awaitAck: true)
        case .toggleLateNightDRC:
            await toggleLateNightDRCQuick(awaitAck: true)
        case .toggleVoiceDucking:
            await toggleVoiceDucking()
        case .toggleStopAfterCurrent:
            await toggleStopAfterCurrent()
        case .toggleAmpPower:
            await toggleAmpPower()
        case .cycleDSPPreset:
            await cycleDSPPresetQuick()
        }
    }

    public func executeSetAmpPowerIntent(poweredOn: Bool) async {
        await loadPersistedHostAndIdentityIfNeeded()
        if !isDemoMode {
            await ensureReadyForBackgroundIntent()
        }
        await toggleAmpPower(on: poweredOn)
    }

    public func executeSetVolumeIntent(volume: Int) async {
        await loadPersistedHostAndIdentityIfNeeded()
        let clamped = max(0, min(playerStatus.effectiveMaxVolume, volume))
        if !isDemoMode {
            await ensureReadyForBackgroundIntent()
        }
        await setVolume(Double(clamped))
    }

    public func executeSelectDSPPresetIntent(option: AMRDSPPresetIntentOption) async {
        await loadPersistedHostAndIdentityIfNeeded()
        if !isDemoMode {
            await ensureReadyForBackgroundIntent()
        }
        if option == .cycle {
            await cycleDSPPresetQuick()
            return
        }
        guard let presets = dspSettings?.presets, !presets.isEmpty else {
            if option == .passthrough {
                await selectDSPPreset(name: "builtin_passthrough")
            }
            return
        }
        let target: DSPPresetSummary? = {
            switch option {
            case .passthrough:
                return presets.first { $0.mode.lowercased() == "passthrough" }
            case .hqNos:
                return presets.first { $0.mode.lowercased() == "hq_nos_pcm" && canSelectDSPPreset($0) }
            case .dsd128:
                return presets.first { $0.mode.lowercased() == "sdm_dop" && $0.dsdRate == 128 && canSelectDSPPreset($0) }
            case .dsd256:
                return presets.first { $0.mode.lowercased() == "sdm_dop" && $0.dsdRate == 256 && canSelectDSPPreset($0) }
            case .dsd512:
                return presets.first { $0.mode.lowercased() == "sdm_dop" && $0.dsdRate == 512 && canSelectDSPPreset($0) }
            case .cycle:
                return nil
            }
        }()
        if let target {
            await selectDSPPreset(target)
        }
    }

    public func executePlayPlaylistIntent(named rawName: String) async {
        let query = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        await loadPersistedHostAndIdentityIfNeeded()
        if !isDemoMode {
            await ensureReadyForBackgroundIntent()
        }
        if playlists.isEmpty {
            await refreshPlaylists(force: false)
        }
        if let exact = playlists.first(where: { $0.name.caseInsensitiveCompare(query) == .orderedSame })
            ?? playlists.first(where: { $0.name.localizedCaseInsensitiveContains(query) }) {
            await playPlaylist(exact)
        }
    }

    public func cycleDSPPresetQuick() async {
        guard let dsp = dspSettings else { return }
        let selectable = dsp.presets.filter { canSelectDSPPreset($0) }
        guard selectable.count >= 2 else { return }
        let currentId = dsp.configuredPresetId.isEmpty ? dsp.activePresetId : dsp.configuredPresetId
        let nextIndex: Int = {
            if let idx = selectable.firstIndex(where: { $0.id == currentId }) {
                return (idx + 1) % selectable.count
            }
            return 0
        }()
        await selectDSPPreset(selectable[nextIndex])
    }

    /// Ensures the transport is bootstrapped and connected when woken in the background by a Lock Screen,
    /// Control Center, Home Screen Widget, or Siri Shortcut intent.
    public func ensureReadyForBackgroundIntent() async {
        if !isInitialStartupComplete && activeTransport == nil {
            await bootstrapOnLaunch()
        } else if let activeTransport {
            await activeTransport.ensureHealthyConnectionOnWake()
        } else if let host = activeHostProfile {
            await connect(to: host, inviteToken: nil)
        }
        // Wait up to ~4.5s on cold Wi-Fi wake so ARP + TCP + WebSocket upgrade + `register_device` can complete.
        for _ in 0..<90 {
            switch connectionState {
            case .connected, .demo:
                return
            case .connecting, .authenticating, .reconnecting:
                try? await Task.sleep(for: .milliseconds(50))
            default:
                return
            }
        }
    }

    public func updateDeviceName(_ newName: String) async {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        deviceName = trimmed
        try? await identityStore.setCustomDeviceName(trimmed)

        if let activeTransport, let host = activeHostProfile {
            let secret = try? await identityStore.resolveDeviceSecret(for: host)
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
        notifySystemMediaChanged()
        await hostProfileStore.setPreferLockScreenControls(enabled)
        guard let activeTransport, let host = activeHostProfile else { return }
        let secret = try? await identityStore.resolveDeviceSecret(for: host)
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
        notifySystemMediaChanged()
        await hostProfileStore.setPreferHardwareVolumeControls(enabled)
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
        guard let baseURL = host.httpBaseURL,
              var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw AMRTransportError.invalidURL
        }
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
        clearOptimisticPlaybackLaunch()
        ampManualReconnectTask?.cancel()
        ampManualReconnectTask = nil
        ampOfflineGraceTask?.cancel()
        ampOfflineGraceTask = nil
        isAmpOfflineBannerVisible = false
        manualRetryIndicatorTask?.cancel()
        manualRetryIndicatorTask = nil
        isManualReconnectPending = false
        trackBoundaryWatchdogTask?.cancel()
        trackBoundaryWatchdogTask = nil
        transientStopRecoveryTask?.cancel()
        transientStopRecoveryTask = nil
        rtaPollingTask?.cancel()
        rtaPollingTask = nil
        foregroundSpectralPollTask?.cancel()
        foregroundSpectralPollTask = nil
        hydrationTask?.cancel()
        hydrationTask = nil
        paletteTask?.cancel()
        paletteTask = nil
        lastRequestedPaletteURL = nil
        lastRequestedPaletteTrackSig = nil
        lastServerVisionURL = nil
        lastServerVisionTrackSig = nil
        lastTrackChangeAt = nil
        pendingPauseUntil = nil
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
            if case .connected = newState {
                self.hasEstablishedSessionForActiveHost = true
                self.bannerError = nil
                clearReconnectGraceOnConnected()
            } else if case .demo = newState {
                clearReconnectGraceOnConnected()
            } else if case .awaitingApproval = newState {
                self.hasEstablishedSessionForActiveHost = false
                clearInitialConnectWindow()
                manualRetryIndicatorTask?.cancel()
                manualRetryIndicatorTask = nil
                isManualReconnectPending = false
                expireReconnectGraceNow()
            } else if self.deviceAuth?.removed == true {
                clearInitialConnectWindow()
                manualRetryIndicatorTask?.cancel()
                manualRetryIndicatorTask = nil
                isManualReconnectPending = false
                expireReconnectGraceNow()
            } else if case .connected = previous,
                      self.activeHostProfile != nil,
                      self.hasEstablishedSessionForActiveHost {
                if self.isServerRestartingForUpdate {
                    if var sw = self.softwareUpdateStatus {
                        sw.phase = .restarting
                        sw.progress = 1.0
                        sw.isBusy = true
                        self.softwareUpdateStatus = sw
                    }
                    beginReconnectGraceWindow(duration: .seconds(45))
                } else {
                    let remainingWindow: Duration
                    if let wakeAt = lastForegroundWakeAt {
                        let elapsed = ContinuousClock.now - wakeAt
                        if elapsed < reconnectGraceDuration {
                            remainingWindow = max(.milliseconds(400), reconnectGraceDuration - elapsed)
                        } else {
                            remainingWindow = reconnectGraceDuration
                        }
                    } else {
                        remainingWindow = reconnectGraceDuration
                    }
                    beginReconnectGraceWindow(duration: remainingWindow)
                }
            }
            reevaluateRTAPolling()
            notifySystemMediaChanged()
            if case .connected = newState, previous != newState {
                startHydrationTask()
            }

        case .deviceAuthUpdated(let auth):
            self.deviceAuth = auth
            notifySystemMediaChanged()
            if auth.removed == true || !auth.authorized {
                optimisticLaunchTask?.cancel()
                optimisticLaunchTask = nil
                activeOptimisticLaunch = nil
                if playerStatus.ampWarmingUp == true {
                    playerStatus.ampWarmingUp = false
                    playerStatus.ampWarmupRemainingSec = nil
                }
            }
            if auth.removed == true {
                self.hasEstablishedSessionForActiveHost = false
                clearInitialConnectWindow()
                manualRetryIndicatorTask?.cancel()
                manualRetryIndicatorTask = nil
                isManualReconnectPending = false
                expireReconnectGraceNow()
            } else if auth.authorized {
                self.hasEstablishedSessionForActiveHost = true
            }
            if !isDemoMode, let host = activeHostProfile, let secret = auth.deviceSecret, !secret.isEmpty {
                try? await identityStore.setDeviceSecret(secret, for: host)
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

        case .deviceRegistrationSpoofRejected(let auth):
            self.deviceAuth = auth
            if !isDemoMode, let host = activeHostProfile, !didRotateIdentityForCurrentConnect {
                didRotateIdentityForCurrentConnect = true
                let preservedInvite = lastConnectInviteToken
                try? await identityStore.removeDeviceSecrets(for: host)
                self.deviceId = (try? await identityStore.rotateDeviceId()) ?? UUID().uuidString.lowercased()
                await performConnect(to: host, inviteToken: preservedInvite, isIdentityRotationRetry: true)
            }

        case .statusUpdated(let status):
            applyPlayerStatus(status, trackChanged: false)

        case .trackChanged(let status):
            applyPlayerStatus(status, trackChanged: true)

        case .queueUpdated(let updatedQueue):
            applyQueueSnapshot(updatedQueue)

        case .libraryUpdated:
            await refreshLibrarySections(force: true)

        case .libraryChanged(let change):
            applyLibraryChangeBroadcast(change)
            if change.type.lowercased() == "playlist" {
                await refreshPlaylists(force: true)
            } else {
                await refreshLibrarySections(force: true)
            }

        case .trackAddedToLibrary(let track):
            recordOptimisticAddedTrack(track)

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
            if self.wledSettings != wled {
                self.wledSettings = wled
            }

        case .audioDevicesUpdated(let devices):
            // `audio_devices_changed` from CoreAudio observer emits local CoreAudio devices only (`currentDevice == nil`, no DLNA/SDM-Link).
            // Never wipe active `currentDevice` or network renderers; fetch a complete snapshot instead.
            if devices.currentDevice == nil, let existing = self.audioDevices, existing.currentDevice != nil || existing.devices.contains(where: \.isDLNA) {
                Task { [weak self] in
                    guard let self, let transport = self.activeTransport else { return }
                    if let env = try? await transport.request(action: "get_audio_devices", params: [:], timeout: .seconds(5)),
                       let full = try? env.decode(AudioDevicesResponse.self) {
                        self.applyFullAudioDevicesSnapshot(full)
                    }
                }
            } else {
                applyFullAudioDevicesSnapshot(devices)
            }

        case .signalPathTopologyUpdated(let topology):
            self.signalPathTopology = topology
            self.signalPathTopologyLoaded = true

        case .aiCuratorUpdated(let settings):
            self.aiCuratorSettings = settings

        case .artworkPaletteUpdated(let palette):
            if !palette.ambientRGB.isEmpty {
                let curArt = playerStatus.track?.resolvedArtworkPath ?? ""
                if !curArt.isEmpty {
                    self.lastServerVisionURL = curArt
                }
                let curSig = playerStatus.track?.canonicalTrackSignature ?? ""
                if !curSig.isEmpty {
                    self.lastServerVisionTrackSig = curSig
                }
                self.ambientRGB = palette.ambientRGB
            }

        case .spectralRTA(let levels):
            let q = Self.quantizeRTABands(levels)
            if rtaLevels != q {
                self.rtaLevels = q
            }

        case .spectralAnalysis(let analysis):
            applySpectralAnalysisUpdate(analysis)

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

        case .softwareUpdateStatusUpdated(let swStatus):
            applySoftwareUpdateStatus(swStatus, isManualCheck: false, isLivePush: true)

        case .stopAfterCurrentUpdated(let enabled):
            pendingStopAfterUntil = nil
            stopAfterCurrent = enabled
            playerStatus.stopAfterCurrent = enabled
            queue.stopAfterCurrent = enabled

        case .ampVolumeUpdated(let vol, let muted):
            if let vol {
                if playerStatus.isExternalAmpActive {
                    playerStatus.ampVolume = max(0, min(playerStatus.effectiveMaxVolume, vol))
                } else {
                    playerStatus.volume = max(0, min(100, vol))
                }
            }
            if let muted {
                playerStatus.ampMuted = muted
            }

        case .ampPowerUpdated(let poweredOn):
            pendingAmpPowerUntil = nil
            playerStatus.ampPoweredOn = poweredOn
            if !poweredOn {
                playerStatus.ampWarmingUp = false
                playerStatus.ampWarmupRemainingSec = 0
            }

        case .normalizationPolicyUpdated(let sc, let lowVol):
            if let sc { playerStatus.ampSoundCheckEnabled = sc }
            if let lowVol { playerStatus.ampLowVolSmartNormEnabled = lowVol }

        case .operationCancelled:
            clearOptimisticPlaybackLaunch(revertIfStillPending: true)
            if playerStatus.ampWarmingUp == true {
                playerStatus.ampWarmingUp = false
                playerStatus.ampWarmupRemainingSec = 0
            }

        case .serverToast(let title, let message):
            self.toastMessage = title.map { "\($0): \(message)" } ?? message

        case .serverError(let action, let message):
            clearOptimisticPlaybackLaunch(revertIfStillPending: true)
            if playerStatus.ampWarmingUp == true {
                playerStatus.ampWarmingUp = false
                playerStatus.ampWarmupRemainingSec = 0
            }
            if pendingQueueMutations > 0 && action.hasPrefix("queue_") {
                pendingQueueMutations = 0
                Task { [weak self] in await self?.refreshQueueSnapshot() }
            }
            let silentErrorActions: Set<String> = [
                "get_signal_path_topology",
                "signal_path_topology",
                "get_software_update_status",
                "software_update_status",
                "get_spectral_rta",
                "spectral_rta",
                "get_spectral_analysis",
                "spectral_analysis",
                "get_tv_library_config",
                "tv_library_config",
                "get_booklet_info",
                "get_lyrics",
                "get_artwork",
                "get_developer_token",
                "prepare_apple_auth_redirect",
                "device_auth_status",
                "register_device",
                "client_log"
            ]
            if !silentErrorActions.contains(action) {
                self.bannerError = message
            }

        case .searchResults, .aiCurateResult, .sonicBridgeResult, .unknown:
            break
        }
    }

    private func beginOptimisticPlaybackPending(
        id: String,
        title: String,
        subtitle: String,
        album: String = "",
        artworkUrl: String = "",
        duration: Double = 0,
        isRadio: Bool = false
    ) {
        hasUserInitiatedPlaybackInCurrentSession = true
        guard !isDemoMode else { return }

        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }
        let cleanSub = subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedSub: String = {
            if !cleanSub.isEmpty { return cleanSub }
            return isRadio
                ? AMRLocalization.string("player.starting_station", en: "Starting station…", ru: "Запуск станции…")
                : AMRLocalization.string("player.loading_stream", en: "Loading…", ru: "Загрузка…")
        }()

        let baselineStatus = activeOptimisticLaunch?.previousStatus ?? playerStatus
        optimisticLaunchTask?.cancel()
        activeOptimisticLaunch = OptimisticPlaybackLaunch(
            startedAt: .now,
            previousStatus: baselineStatus,
            targetName: cleanTitle,
            isRadio: isRadio
        )

        var nextStatus = playerStatus
        nextStatus.playerState = "playing"
        nextStatus.position = 0
        nextStatus.duration = max(0, duration)
        nextStatus.isRadio = isRadio
        nextStatus.isBuffering = true
        nextStatus.isStagingBuffer = true
        nextStatus.loadingStage = isRadio ? "station" : "loading"
        nextStatus.track = TrackInfo(
            id: id.isEmpty ? cleanTitle : id,
            name: cleanTitle,
            artist: resolvedSub,
            album: album,
            duration: max(0, duration),
            artworkUrl: artworkUrl
        )
        playerStatus = nextStatus
        scrubberClock.synchronize(
            position: 0,
            duration: max(0, duration),
            isPlaying: false,
            trackChanged: true
        )
        notifySystemMediaChanged()

        let extraWarmupMs: Int = (playerStatus.isExternalAmpActive && (playerStatus.ampPoweredOn == false || playerStatus.ampWarmingUp == true))
            ? (((playerStatus.ampPowerOnDelaySec ?? 5) + 8) * 1000)
            : 0
        let totalTimeoutMs = 5500 + extraWarmupMs

        optimisticLaunchTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(totalTimeoutMs))
            guard !Task.isCancelled, let self, self.activeOptimisticLaunch != nil else { return }
            self.clearOptimisticPlaybackLaunch(revertIfStillPending: true)
            self.notifySystemMediaChanged()
        }
    }

    private func clearOptimisticPlaybackLaunch(revertIfStillPending: Bool = false) {
        let pending = activeOptimisticLaunch
        optimisticLaunchTask?.cancel()
        optimisticLaunchTask = nil
        activeOptimisticLaunch = nil
        if revertIfStillPending, let pending {
            playerStatus = pending.previousStatus
            scrubberClock.synchronize(
                position: pending.previousStatus.position,
                duration: pending.previousStatus.duration,
                isPlaying: pending.previousStatus.isPlaying,
                trackChanged: true
            )
            notifySystemMediaChanged()
        }
    }

    private func applyPlayerStatus(_ incoming: PlayerStatus, trackChanged: Bool) {
        if let launch = activeOptimisticLaunch {
            let elapsed = ContinuousClock.now - launch.startedAt
            let serverIsStaging = (incoming.isBuffering ?? false) || (incoming.isStagingBuffer ?? false)
            let incName = incoming.track?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let prevName = launch.previousStatus.track?.name.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let serverStartedNewStream = incoming.isPlaying && !incName.isEmpty && (
                launch.previousStatus.track == nil
                || !launch.previousStatus.isPlaying
                || incName.caseInsensitiveCompare(prevName) != .orderedSame
                || (incoming.track?.id ?? "") != (launch.previousStatus.track?.id ?? "")
                || incName.caseInsensitiveCompare(launch.targetName) == .orderedSame
                || (launch.previousStatus.position > 3.5 && incoming.position < 2.0)
            )

            let launchGraceMs: Int = (playerStatus.isExternalAmpActive && (playerStatus.ampPoweredOn == false || playerStatus.ampWarmingUp == true || incoming.ampWarmingUp == true))
                ? (((incoming.ampPowerOnDelaySec ?? playerStatus.ampPowerOnDelaySec ?? 5) + 8) * 1000)
                : 4500
            let launchGrace = Duration.milliseconds(launchGraceMs)

            if serverStartedNewStream {
                clearOptimisticPlaybackLaunch()
            } else if serverIsStaging || incoming.ampWarmingUp == true {
                if !incName.isEmpty && incName.caseInsensitiveCompare(prevName) != .orderedSame {
                    clearOptimisticPlaybackLaunch()
                } else if elapsed < launchGrace {
                    if lastVolumeSendAt == nil || (ContinuousClock.now - (lastVolumeSendAt ?? .now)) >= .milliseconds(850) {
                        playerStatus.volume = incoming.volume
                        playerStatus.ampVolume = incoming.ampVolume
                        playerStatus.ampMuted = incoming.ampMuted
                    }
                    if incoming.ampWarmingUp == true {
                        playerStatus.ampWarmingUp = true
                        playerStatus.ampWarmupRemainingSec = incoming.ampWarmupRemainingSec
                    }
                    return
                } else {
                    clearOptimisticPlaybackLaunch()
                }
            } else if elapsed < launchGrace {
                if lastVolumeSendAt == nil || (ContinuousClock.now - (lastVolumeSendAt ?? .now)) >= .milliseconds(850) {
                    playerStatus.volume = incoming.volume
                    playerStatus.ampVolume = incoming.ampVolume
                    playerStatus.ampMuted = incoming.ampMuted
                }
                return
            } else {
                clearOptimisticPlaybackLaunch()
            }
        }

        let now = ContinuousClock.now
        let wasPlaying = playerStatus.isPlaying
        let wasDlnaActive = playerStatus.isDlnaActive == true
        let isPendingPause = pendingPauseUntil.map { now < $0 } ?? false

        var merged = incoming
        // Protect user-initiated pause from transient in-flight `playing` status packets
        if isPendingPause && merged.isPlaying && !trackChanged {
            merged.playerState = "paused"
        }

        // Suppress transient `stopped + track: nil` pulses during DAC clock-grid switch (< 2.5s after track start)
        let incomingTrackEmpty = (merged.track == nil) || (merged.track?.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true)
        let recentlySwitchedTrack = lastTrackChangeAt.map { (now - $0) < .milliseconds(2500) } ?? false
        if !isDemoMode,
           wasPlaying,
           !isPendingPause,
           recentlySwitchedTrack,
           scrubberClock.position() < 2.5,
           merged.playerState.lowercased() == "stopped",
           incomingTrackEmpty,
           let preservedTrack = playerStatus.track {
            merged.playerState = "playing"
            merged.track = preservedTrack
            if merged.duration <= 0 {
                merged.duration = playerStatus.duration
            }
        }

        // Keep playing visual state intact while External Amp is warming up relay
        if merged.ampWarmingUp == true && wasPlaying && !isPendingPause && merged.playerState.lowercased() == "stopped" {
            merged.playerState = "playing"
        }

        let didTrackChange: Bool = {
            if trackChanged { return true }
            switch (playerStatus.track, merged.track) {
            case (nil, nil):
                return false
            case (.some(let oldT), .some(let newT)):
                return !oldT.matchesTrack(newT)
            default:
                return true
            }
        }()
        if didTrackChange {
            lastTrackChangeAt = now
            rtaSpectralResetCounter &+= 1
        }

        let wasInitialized = hasReceivedInitialPlayerStatus
        if let lastVolAt = lastVolumeSendAt, (now - lastVolAt) < .milliseconds(850) {
            merged.volume = playerStatus.volume
            merged.ampVolume = playerStatus.ampVolume
            merged.ampMuted = playerStatus.ampMuted
        }
        if let pendingPowerUntil = pendingAmpPowerUntil, now < pendingPowerUntil {
            merged.ampPoweredOn = playerStatus.ampPoweredOn
        }
        if let pendingStopUntil = pendingStopAfterUntil, now < pendingStopUntil {
            merged.stopAfterCurrent = stopAfterCurrent
        } else if let serverStopAfter = merged.stopAfterCurrent {
            stopAfterCurrent = serverStopAfter
        }
        if merged.ampConnected != nil || merged.ampVolumeControlEnabled == false {
            hasReceivedAmpStatusFromServer = true
        }
        updateAmpOfflineBannerState(for: merged)

        // Sync DSP transport flags & reset DSD512 -> Passthrough when leaving a network DSD renderer for a local DAC
        if let incomingDlna = merged.isDlnaActive, incomingDlna != wasDlnaActive {
            syncDSPStateForNetworkTransition(wasDlnaActive: wasDlnaActive, isNowDlnaActive: incomingDlna)
        }

        if didTrackChange {
            if let incomingSpec = merged.spectralAnalysis, incomingSpec.isCached && !incomingSpec.verdict.isEmpty {
                let quantized = Self.quantizeSpectral(incomingSpec)
                liveSpectralAnalysis = quantized
                merged.spectralAnalysis = quantized
            } else {
                let prevEnabled = (merged.spectralAnalysis?.isEnabled ?? playerStatus.spectralAnalysis?.isEnabled ?? liveSpectralAnalysis?.isEnabled) ?? false
                let resetSpec = SpectralAnalysisInfo(
                    isEnabled: prevEnabled,
                    isCached: false,
                    verdict: prevEnabled ? "analyzing" : "disabled",
                    analyzedFramesCount: 0
                )
                liveSpectralAnalysis = prevEnabled ? resetSpec : nil
                merged.spectralAnalysis = prevEnabled ? resetSpec : nil
            }
        } else if let incomingSpec = merged.spectralAnalysis {
            let quantized = Self.quantizeSpectral(incomingSpec)
            if liveSpectralAnalysis != quantized {
                liveSpectralAnalysis = quantized
            }
            if !Self.hasStaticSpectralChange(playerStatus.spectralAnalysis, quantized) {
                merged.spectralAnalysis = playerStatus.spectralAnalysis
            } else {
                merged.spectralAnalysis = quantized
            }
        }

        let isStagedOrBuffering = (merged.isBuffering ?? false)
            || (merged.isStagingBuffer ?? false)
            || (merged.isStreamStalled ?? false)
            || merged.isAmpWarmingUp
        var nextClock = scrubberClock
        nextClock.synchronize(
            position: merged.position,
            duration: merged.duration,
            isPlaying: merged.isPlaying && !isStagedOrBuffering,
            trackChanged: didTrackChange
        )
        let didClockResync = nextClock != scrubberClock
        if didClockResync {
            scrubberClock = nextClock
        }

        let previousStatus = playerStatus
        let isHeartbeatPositionOnly = wasInitialized
            && !didTrackChange
            && merged.isPlaying
            && merged.isPlaying == wasPlaying
            && abs(merged.position - previousStatus.position) < 14.0
            && merged.isEquivalentExcludingVolatileTelemetry(to: previousStatus)

        if !isHeartbeatPositionOnly {
            playerStatus = merged
        }
        let didNowPlayingMetadataChange = !wasInitialized
            || didTrackChange
            || didClockResync
            || !merged.isNowPlayingMetadataEquivalent(to: previousStatus)
        if didNowPlayingMetadataChange {
            notifySystemMediaChanged()
        }
        if merged.isPlaying {
            transientStopRecoveryTask?.cancel()
            transientStopRecoveryTask = nil
        } else if wasPlaying && !isDemoMode {
            let mergedTrackEmpty = (merged.track?.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false)
            if merged.playerState.lowercased() == "stopped" || mergedTrackEmpty {
                scheduleTransientStopRecoveryPolls(previousId: previousStatus.track?.id ?? "")
            }
        }
        scheduleTrackBoundaryWatchdogIfNeeded()
        if isDuckingActive != merged.isDucked {
            isDuckingActive = merged.isDucked
        }
        if !hasReceivedInitialPlayerStatus {
            hasReceivedInitialPlayerStatus = true
        }
        evaluateSleepTimerOnStatusUpdate(previousStatus: previousStatus, currentStatus: merged, didTrackChange: didTrackChange)
        if pendingForegroundLandingCheck {
            pendingForegroundLandingCheck = false
            foregroundLandingCheckToken &+= 1
        }
        if wasPlaying != merged.isPlaying {
            reevaluateRTAPolling()
        }
        if wasPlaying != merged.isPlaying || didTrackChange {
            reevaluateForegroundSpectralPolling()
        }

        // Avoid waking Apple Vision Neural Engine, WLED UDP, and Booklet RPCs while suspended/locked in background;
        // `setSceneForeground(true)` catches up immediately when the user opens the app.
        guard isSceneForeground else { return }

        let artURL = merged.track?.resolvedArtworkPath ?? ""
        let trackSig = merged.track?.canonicalTrackSignature ?? ""
        let alreadyRequestedSameTrack = !trackSig.isEmpty && trackSig == lastRequestedPaletteTrackSig
        if !alreadyRequestedSameTrack && artURL != lastRequestedPaletteURL {
            scheduleAIArtworkPaletteRefresh(artworkURL: artURL, trackId: merged.track?.numericId, trackSignature: trackSig)
        }

        let bKey = Self.makeBookletLookupKey(
            albumId: merged.track?.extractedCatalogAlbumId,
            album: merged.track?.album,
            artist: merged.track?.artist
        )
        if bKey != lastBookletCheckKey {
            scheduleBookletAvailabilityCheck(for: merged.track, lookupKey: bKey)
        }

        let mKey = Self.makeMotionLookupKey(for: merged.track)
        if mKey != lastMotionCheckKey {
            scheduleMotionArtworkCheck(for: merged.track, lookupKey: mKey)
        }
    }

    private func scheduleTrackBoundaryWatchdogIfNeeded() {
        trackBoundaryWatchdogTask?.cancel()
        trackBoundaryWatchdogTask = nil
        guard !isDemoMode,
              playerStatus.isPlaying,
              playerStatus.duration > 1.5,
              let track = playerStatus.track else {
            return
        }
        let expectedId = track.id
        let expectedName = track.name
        guard !expectedName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }

        let livePos = min(max(0, scrubberClock.position()), playerStatus.duration)
        let remaining = max(0.5, playerStatus.duration - livePos)
        let firstWaitMs = Int(((remaining + 0.75) * 1000).rounded())

        trackBoundaryWatchdogTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(firstWaitMs))
            guard !Task.isCancelled, let self else { return }
            await self.pollTrackBoundaryIfStillOnSameTrack(expectedId: expectedId, expectedName: expectedName)
            try? await Task.sleep(for: .milliseconds(1600))
            guard !Task.isCancelled else { return }
            await self.pollTrackBoundaryIfStillOnSameTrack(expectedId: expectedId, expectedName: expectedName)
        }
    }

    private func pollTrackBoundaryIfStillOnSameTrack(expectedId: String, expectedName: String) async {
        guard !isDemoMode else { return }
        let cur = playerStatus.track
        let isStillSameOrStopped = (cur == nil)
            || (cur?.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true)
            || playerStatus.playerState.lowercased() == "stopped"
            || (cur?.id == expectedId && cur?.name == expectedName)
        guard isStillSameOrStopped else { return }
        await pollFreshServerPlayerStatus(previousTrackId: expectedId, previousTrackName: expectedName)
    }

    private func scheduleTransientStopRecoveryPolls(previousId: String) {
        transientStopRecoveryTask?.cancel()
        transientStopRecoveryTask = Task { @MainActor [weak self] in
            for delayMs in [550, 950, 1500] {
                try? await Task.sleep(for: .milliseconds(delayMs))
                guard !Task.isCancelled, let self, !self.isDemoMode else { return }
                if self.playerStatus.isPlaying,
                   (self.playerStatus.track?.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) {
                    return
                }
                await self.pollFreshServerPlayerStatus(previousTrackId: previousId, previousTrackName: "")
            }
        }
    }

    private func pollFreshServerPlayerStatus(previousTrackId: String, previousTrackName: String) async {
        if let activeTransport {
            await activeTransport.ensureHealthyConnectionOnWake()
            if await activeTransport.isImmediatelyReadyForCommands,
               let env = try? await activeTransport.request(action: "get_status", params: [:], timeout: .milliseconds(1400)),
               let fresh = try? env.decode(PlayerStatus.self) {
                let changed = fresh.track?.id != previousTrackId || (!previousTrackName.isEmpty && fresh.track?.name != previousTrackName)
                applyPlayerStatus(fresh, trackChanged: changed)
                return
            }
        }
        if let host = activeHostProfile {
            let secret = try? await identityStore.resolveDeviceSecret(for: host)
            if let freshHTTP = try? await AMRHTTPClient.shared.fetchPlayerStatus(
                profile: host,
                deviceId: deviceId,
                deviceSecret: secret
            ) {
                let changed = freshHTTP.track?.id != previousTrackId || (!previousTrackName.isEmpty && freshHTTP.track?.name != previousTrackName)
                applyPlayerStatus(freshHTTP, trackChanged: changed)
            }
        }
    }

    public func extractLocalVisionPaletteIfNeeded(from cgImage: CGImage, artworkPath: String) async {
        let trimmed = artworkPath.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentSig = playerStatus.track?.canonicalTrackSignature ?? ""
        guard !trimmed.isEmpty,
              lastServerVisionURL != trimmed,
              (currentSig.isEmpty || lastServerVisionTrackSig != currentSig) else { return }

        let colors = await AIArtworkPaletteExtractor.shared.extractAmbientRGB(from: cgImage, cacheKey: "local:\(trimmed)")
        guard !colors.isEmpty else { return }

        let latestURL = playerStatus.track?.resolvedArtworkPath ?? ""
        let latestSig = playerStatus.track?.canonicalTrackSignature ?? ""
        let matchesTrack = (!currentSig.isEmpty && latestSig == currentSig) || latestURL == trimmed
        let serverAlreadyApplied = lastServerVisionURL == trimmed || (!latestSig.isEmpty && lastServerVisionTrackSig == latestSig)
        if matchesTrack && !serverAlreadyApplied {
            self.ambientRGB = colors
        }
    }

    private func scheduleAIArtworkPaletteRefresh(artworkURL: String, trackId: Int?, trackSignature: String = "") {
        paletteTask?.cancel()
        lastRequestedPaletteURL = artworkURL
        if !trackSignature.isEmpty {
            lastRequestedPaletteTrackSig = trackSignature
        }

        guard !artworkURL.isEmpty else {
            lastServerVisionURL = nil
            lastServerVisionTrackSig = nil
            ambientRGB = Self.defaultAmbientRGB
            return
        }

        paletteTask = Task { [weak self] in
            guard let self else { return }

            // 1. Primary AI Vision Saliency via Mac Apple Neural Engine (`get_artwork_palette`)
            if !self.isDemoMode, self.isAICuratorEnabled, let transport = self.activeTransport {
                var params: [String: AnyCodable] = ["url": .string(artworkURL)]
                if let trackId, trackId > 0 {
                    params["track_id"] = .int(trackId)
                }
                if let env = try? await transport.request(action: "get_artwork_palette", params: params, timeout: .seconds(8)),
                   !Task.isCancelled,
                   let palette = try? env.decode(ArtworkPalette.self),
                   !palette.ambientRGB.isEmpty {
                    let currentURL = self.playerStatus.track?.resolvedArtworkPath ?? ""
                    let currentSig = self.playerStatus.track?.canonicalTrackSignature ?? ""
                    let stillSameTrack = (!trackSignature.isEmpty && currentSig == trackSignature) || currentURL == artworkURL
                    if stillSameTrack {
                        self.lastServerVisionURL = currentURL.isEmpty ? artworkURL : currentURL
                        if !currentSig.isEmpty {
                            self.lastServerVisionTrackSig = currentSig
                        }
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
                    let currentURL = self.playerStatus.track?.resolvedArtworkPath ?? ""
                    let currentSig = self.playerStatus.track?.canonicalTrackSignature ?? ""
                    let stillSameTrack = (!trackSignature.isEmpty && currentSig == trackSignature) || currentURL == artworkURL
                    let serverAlreadyApplied = self.lastServerVisionURL == artworkURL
                        || (!currentSig.isEmpty && self.lastServerVisionTrackSig == currentSig)
                    if stillSameTrack && !serverAlreadyApplied {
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
        reevaluateForegroundSpectralPolling()
    }

    private func reevaluateRTAPolling() {
        let isConnectedOrDemo: Bool
        switch connectionState {
        case .connected, .demo:
            isConnectedOrDemo = true
        default:
            isConnectedOrDemo = false
        }

        let shouldPoll = isSceneForeground && !activeRTAConsumers.isEmpty && isConnectedOrDemo && playerStatus.isPlaying
        if !shouldPoll {
            rtaPollingToken = UUID()
            rtaPollingTask?.cancel()
            rtaPollingTask = nil
            return
        }

        guard rtaPollingTask == nil else { return }
        let currentToken = UUID()
        rtaPollingToken = currentToken
        rtaPollingTask = Task { [weak self] in
            var tick = 0
            var seenResetCounter = self?.rtaSpectralResetCounter ?? 0
            while !Task.isCancelled {
                guard let self,
                      self.rtaPollingToken == currentToken,
                      self.isSceneForeground,
                      !self.activeRTAConsumers.isEmpty,
                      self.playerStatus.isPlaying,
                      let transport = self.activeTransport else {
                    break
                }
                if self.rtaSpectralResetCounter != seenResetCounter {
                    seenResetCounter = self.rtaSpectralResetCounter
                    tick = 0
                }
                if let env = try? await transport.request(action: "get_spectral_rta", params: [:], timeout: .milliseconds(1200)),
                   !Task.isCancelled {
                    let parsed = Self.parseRTAPacketOffMain(from: env.dataJSON)
                    if let bands = parsed.bands, !bands.isEmpty, self.rtaLevels != bands {
                        self.rtaLevels = bands
                    }
                    self.applyCompactRTATelemetry(parsed.telemetry)
                }

                let currentSpec = self.liveSpectralAnalysis ?? self.playerStatus.spectralAnalysis
                let needsFastAnalysis = currentSpec == nil
                    || currentSpec?.verdict == "analyzing"
                    || currentSpec?.ttDrScore == nil
                let shouldFetchAnalysis = (tick == 0)
                    || (needsFastAnalysis && tick % 5 == 0)
                    || (tick % 20 == 0)
                if shouldFetchAnalysis,
                   let specEnv = try? await transport.request(action: "get_spectral_analysis", params: [:], timeout: .seconds(3)),
                   !Task.isCancelled,
                   let decodedSpec = try? specEnv.decode(SpectralAnalysisInfo.self) {
                    self.applySpectralAnalysisUpdate(decodedSpec)
                }

                tick &+= 1
                try? await Task.sleep(for: .milliseconds(72))
            }
            if let self, self.rtaPollingToken == currentToken {
                self.rtaPollingTask = nil
            }
        }
    }

    /// Lightweight foreground spectral verdict / DR poller matching PWA `11-spectral-polling-devices-and-auth.js`.
    /// Populates the Now Playing DR badge and quality verification color without requiring Signal Path to be open.
    private func reevaluateForegroundSpectralPolling() {
        foregroundSpectralPollTask?.cancel()
        foregroundSpectralPollTask = nil

        let isConnectedOrDemo: Bool
        switch connectionState {
        case .connected, .demo:
            isConnectedOrDemo = true
        default:
            isConnectedOrDemo = false
        }
        guard isSceneForeground,
              isConnectedOrDemo,
              playerStatus.isPlaying,
              activeRTAConsumers.isEmpty,
              !isDemoMode else {
            return
        }

        let currentSpec = liveSpectralAnalysis ?? playerStatus.spectralAnalysis
        let needsVerdict = (currentSpec?.isEnabled != false)
            && (currentSpec == nil || currentSpec?.verdict == "analyzing" || currentSpec?.ttDrScore == nil)
        let needsSoundCheckGain = (playerStatus.ampSoundCheckEnabled == true && playerStatus.ampSoundCheckGainDb == nil)
        guard needsVerdict || needsSoundCheckGain else { return }

        foregroundSpectralPollTask = Task { [weak self] in
            for tick in 0..<24 {
                guard !Task.isCancelled, let self else { return }
                guard self.isSceneForeground,
                      self.playerStatus.isPlaying,
                      self.activeRTAConsumers.isEmpty,
                      let transport = self.activeTransport else {
                    return
                }
                if tick > 0 {
                    try? await Task.sleep(for: .milliseconds(450))
                    guard !Task.isCancelled else { return }
                }
                if let specEnv = try? await transport.request(action: "get_spectral_analysis", params: [:], timeout: .seconds(2)),
                   !Task.isCancelled,
                   let decoded = try? specEnv.decode(SpectralAnalysisInfo.self) {
                    self.applySpectralAnalysisUpdate(decoded)
                    let doneVerdict = !decoded.isEnabled || (decoded.verdict != "analyzing" && decoded.ttDrScore != nil)
                    let doneSoundCheck = !(self.playerStatus.ampSoundCheckEnabled == true && self.playerStatus.ampSoundCheckGainDb == nil)
                    if doneVerdict && doneSoundCheck {
                        return
                    }
                }
            }
        }
    }

    private func applyFullAudioDevicesSnapshot(_ devices: AudioDevicesResponse) {
        let prevDevice = self.audioDevices?.currentDevice ?? self.audioDevices?.devices.first(where: \.isDefault)
        let nextDevice = devices.currentDevice ?? devices.devices.first(where: \.isDefault)
        let wasDlna = (prevDevice?.isDLNA == true) || (playerStatus.isDlnaActive == true)
        let isNowDlna = nextDevice?.isDLNA == true

        self.audioDevices = devices
        if wasDlna != isNowDlna || nextDevice?.uid != prevDevice?.uid || isNowDlna {
            syncDSPStateForNetworkTransition(wasDlnaActive: wasDlna, isNowDlnaActive: isNowDlna, targetDevice: nextDevice)
        }
        if nextDevice?.uid != prevDevice?.uid {
            Task { [weak self] in
                await self?.loadSignalPathTopology(force: true)
            }
        }
    }

    private func syncDSPStateForNetworkTransition(
        wasDlnaActive: Bool,
        isNowDlnaActive: Bool,
        targetDevice: AudioOutputDevice? = nil
    ) {
        if !isNowDlnaActive {
            playerStatus.isUpnpNativeDsd = false
        }
        guard var dsp = dspSettings else { return }
        dsp.isDlnaActive = isNowDlnaActive
        if isNowDlnaActive, let dev = targetDevice {
            dsp.isUpnpNativeDsd = dev.isTrueNativeDSD
            dsp.isSdmLink = dev.isSDMLink
        } else if !isNowDlnaActive {
            dsp.isUpnpNativeDsd = false
            dsp.isSdmLink = false
        }
        if wasDlnaActive && !isNowDlnaActive {
            let activeMode = dsp.configuredMode.isEmpty ? dsp.mode : dsp.configuredMode
            let activeDsdRate = dsp.dsdRate
            if activeMode == "sdm_dop" && activeDsdRate >= 512 {
                dsp.mode = "passthrough"
                dsp.configuredMode = "passthrough"
                dsp.activePresetId = "builtin_passthrough"
                dsp.configuredPresetId = "builtin_passthrough"
                dsp.isRunning = false
                dsp.outputSampleRate = 0
                dsp.dopCarrierRate = 0
                playerStatus.dspMode = "passthrough"
                playerStatus.dspConfiguredMode = "passthrough"
                playerStatus.dspBadge = nil
                playerStatus.dspOutputSampleRate = nil
            }
        }
        dspSettings = dsp
    }

    private struct CompactRTATelemetry: Sendable {
        var momentaryLufs: Double?
        var shortTermLufs: Double?
        var integratedLufs: Double?
        var truePeakDbtp: Double?
        var ispClipCount: Int?
        var phaseCorrelation: Double?
        var stereoWidthPercent: Double?
        var channelBalanceDb: Double?
        var ttDrScore: Int?
    }

    nonisolated private static func quantizeRTABands(_ raw: [Double]) -> [Double] {
        raw.map { (($0 * 1000.0).rounded()) / 1000.0 }
    }

    nonisolated private static func roundStep(_ value: Double?, step: Double) -> Double? {
        guard let value, value.isFinite else { return nil }
        return (value / step).rounded() * step
    }

    nonisolated private static func quantizeSpectral(_ info: SpectralAnalysisInfo) -> SpectralAnalysisInfo {
        var q = info
        q.analyzedFramesCount = 0
        q.rtaBands = quantizeRTABands(info.rtaBands)
        q.cutoffFrequencyHz = (info.cutoffFrequencyHz / 10.0).rounded() * 10.0
        q.ultrasonicEnergyDb = (info.ultrasonicEnergyDb * 10.0).rounded() / 10.0
        q.highBandEnergyDb = (info.highBandEnergyDb * 10.0).rounded() / 10.0
        q.dynamicRangeCrestDb = (info.dynamicRangeCrestDb * 10.0).rounded() / 10.0
        q.momentaryLufs = roundStep(info.momentaryLufs, step: 0.1)
        q.shortTermLufs = roundStep(info.shortTermLufs, step: 0.1)
        q.integratedLufs = roundStep(info.integratedLufs, step: 0.1)
        q.loudnessRangeLu = roundStep(info.loudnessRangeLu, step: 0.1)
        q.truePeakDbtp = roundStep(info.truePeakDbtp, step: 0.1)
        q.phaseCorrelation = ((info.phaseCorrelation * 100.0).rounded()) / 100.0
        q.stereoWidthPercent = info.stereoWidthPercent.rounded()
        q.channelBalanceDb = ((info.channelBalanceDb * 10.0).rounded()) / 10.0
        return q
    }

    nonisolated private static func hasStaticSpectralChange(_ lhs: SpectralAnalysisInfo?, _ rhs: SpectralAnalysisInfo?) -> Bool {
        guard let lhs, let rhs else { return (lhs == nil) != (rhs == nil) }
        return lhs.isEnabled != rhs.isEnabled
            || lhs.verdict != rhs.verdict
            || lhs.verdictTitle != rhs.verdictTitle
            || lhs.verdictDescription != rhs.verdictDescription
            || lhs.isAuthentic != rhs.isAuthentic
            || lhs.sampleRate != rhs.sampleRate
            || lhs.effectiveBitDepth != rhs.effectiveBitDepth
            || lhs.isZeroPadded != rhs.isZeroPadded
            || lhs.ttDrScore != rhs.ttDrScore
            || abs(lhs.cutoffFrequencyHz - rhs.cutoffFrequencyHz) >= 20.0
            || abs(lhs.ultrasonicEnergyDb - rhs.ultrasonicEnergyDb) >= 0.2
    }

    private func applySpectralAnalysisUpdate(_ incoming: SpectralAnalysisInfo) {
        let quantized = Self.quantizeSpectral(incoming)
        if liveSpectralAnalysis != quantized {
            liveSpectralAnalysis = quantized
        }
        if Self.hasStaticSpectralChange(playerStatus.spectralAnalysis, quantized) {
            playerStatus.spectralAnalysis = quantized
        }
    }

    nonisolated private static func parseRTAPacketOffMain(from data: Data) -> (bands: [Double]?, telemetry: CompactRTATelemetry?) {
        if let direct = try? JSONDecoder().decode([Double].self, from: data) {
            return (quantizeRTABands(direct), nil)
        }
        guard let obj = (try? JSONSerialization.jsonObject(with: data, options: [])) as? [String: Any] else {
            return (nil, nil)
        }
        var parsedBands: [Double]?
        for key in ["rta_bands", "bands", "levels", "magnitudes", "rta"] {
            if let numbers = obj[key] as? [NSNumber] {
                parsedBands = quantizeRTABands(numbers.map(\.doubleValue))
                break
            }
        }
        let tel = CompactRTATelemetry(
            momentaryLufs: (obj["momentary_lufs"] as? NSNumber)?.doubleValue,
            shortTermLufs: (obj["short_term_lufs"] as? NSNumber)?.doubleValue,
            integratedLufs: (obj["integrated_lufs"] as? NSNumber)?.doubleValue,
            truePeakDbtp: (obj["true_peak_dbtp"] as? NSNumber)?.doubleValue,
            ispClipCount: (obj["isp_clip_count"] as? NSNumber)?.intValue,
            phaseCorrelation: (obj["phase_correlation"] as? NSNumber)?.doubleValue,
            stereoWidthPercent: (obj["stereo_width_percent"] as? NSNumber)?.doubleValue,
            channelBalanceDb: (obj["channel_balance_db"] as? NSNumber)?.doubleValue,
            ttDrScore: (obj["tt_dr_score"] as? NSNumber)?.intValue
        )
        return (parsedBands, tel)
    }

    private func applyCompactRTATelemetry(_ tel: CompactRTATelemetry?) {
        guard let tel, var spec = liveSpectralAnalysis ?? playerStatus.spectralAnalysis else {
            return
        }
        if let v = tel.momentaryLufs { spec.momentaryLufs = v }
        if let v = tel.shortTermLufs { spec.shortTermLufs = v }
        if let v = tel.integratedLufs { spec.integratedLufs = v }
        if let v = tel.truePeakDbtp { spec.truePeakDbtp = v }
        if let v = tel.ispClipCount { spec.ispClipCount = v }
        if let v = tel.phaseCorrelation { spec.phaseCorrelation = v }
        if let v = tel.stereoWidthPercent { spec.stereoWidthPercent = v }
        if let v = tel.channelBalanceDb { spec.channelBalanceDb = v }
        if let v = tel.ttDrScore { spec.ttDrScore = v }
        applySpectralAnalysisUpdate(spec)
    }

    private func startHydrationTask() {
        hydrationTask?.cancel()
        let hostId = activeHostProfile?.id
        let hasInMemoryCatalog = !playlists.isEmpty || !albums.isEmpty || !songs.isEmpty
        let isSameHostWithCatalog = (hostId != nil && hostId == lastFullHydrationHostId && hasInMemoryCatalog)
        let isCatalogFresh: Bool = {
            guard isSameHostWithCatalog, let lastAt = lastFullHydrationAt else {
                return false
            }
            return Date().timeIntervalSince(lastAt) < 3600
        }()

        hydrationTask = Task { [weak self] in
            await self?.hydrateCatalogAndTelemetry(
                forceFullCatalog: !isCatalogFresh,
                lightweightReconnect: isCatalogFresh
            )
        }
    }

    public func hydrateCatalogAndTelemetry(
        forceFullCatalog: Bool = true,
        lightweightReconnect: Bool = false
    ) async {
        guard let transport = activeTransport else { return }
        let expectedHostId = activeHostProfile?.id

        // Fast-path for sleep/wake & Wi-Fi reconnects on an already-hydrated host:
        // `AMRMac` `register_device` already pushes `player_state_changed`, `dsp_settings`,
        // `ai_curator_settings`, `tv_library_config`, and `queue`, so only refresh volatile state!
        if lightweightReconnect && !forceFullCatalog {
            let needsPostUpdateInfo = isServerRestartingForUpdate
            async let statusEnv = try? transport.request(action: "get_status")
            async let wledEnv = try? transport.request(action: "get_wled_settings")
            async let devicesEnv = try? transport.request(action: "get_audio_devices")
            async let swUpdateEnv = try? transport.request(action: "get_software_update_status")
            async let infoEnv: AMRRPCEnvelope? = needsPostUpdateInfo
                ? (try? await transport.request(action: "get_info"))
                : nil

            let resolvedStatus = await statusEnv
            let resolvedWled = await wledEnv
            let resolvedDevices = await devicesEnv
            let resolvedInfo = await infoEnv
            let resolvedSw = await swUpdateEnv
            guard !Task.isCancelled, self.activeTransport === transport, self.activeHostProfile?.id == expectedHostId else { return }

            if let s = try? resolvedStatus?.decode(PlayerStatus.self) {
                applyPlayerStatus(s, trackChanged: false)
            }
            hasReceivedInitialPlayerStatus = true
            if pendingForegroundLandingCheck {
                pendingForegroundLandingCheck = false
                foregroundLandingCheckToken &+= 1
            }
            if let wl = try? resolvedWled?.decode(WLEDSettings.self), self.wledSettings != wl {
                self.wledSettings = wl
            }
            if let dev = try? resolvedDevices?.decode(AudioDevicesResponse.self) {
                self.applyFullAudioDevicesSnapshot(dev)
            }
            if let inf = try? resolvedInfo?.decode(ServerInfoResponse.self) {
                applyHydratedServerInfo(inf)
            }
            if let sw = try? resolvedSw?.decode(ServerSoftwareUpdateStatus.self) {
                applySoftwareUpdateStatus(sw, isManualCheck: false, isLivePush: false)
            }
            return
        }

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
        async let swUpdateEnv = try? transport.request(action: "get_software_update_status")
        async let dlnaEnv = try? transport.request(action: "get_dlna_discovery_status")
        async let dmrEnv = try? transport.request(action: "get_local_dmr_status")

        let resolvedStatus = await statusEnv
        let resolvedQueue = await queueEnv
        let resolvedDsp = await dspEnv
        let resolvedDevices = await devicesEnv
        let resolvedRoom = await roomEnv
        let resolvedDrc = await drcEnv
        let resolvedMastering = await masteringEnv
        let resolvedWled = await wledEnv
        let resolvedAi = await aiEnv
        let resolvedAccount = await accountEnv
        let resolvedUserToken = await userTokenEnv
        let resolvedSync = await syncEnv
        let resolvedTvConfig = await tvConfigEnv
        let resolvedInfo = await infoEnv
        let resolvedSwUpdate = await swUpdateEnv
        let resolvedDlna = await dlnaEnv
        let resolvedDmr = await dmrEnv
        guard !Task.isCancelled, self.activeTransport === transport, self.activeHostProfile?.id == expectedHostId else { return }

        if let s = try? resolvedStatus?.decode(PlayerStatus.self) {
            applyPlayerStatus(s, trackChanged: false)
        }
        hasReceivedInitialPlayerStatus = true
        if pendingForegroundLandingCheck {
            pendingForegroundLandingCheck = false
            foregroundLandingCheckToken &+= 1
        }
        if let q = try? resolvedQueue?.decode(PlaybackQueueInfo.self) {
            self.queue = q
        }
        if let dsp = try? resolvedDsp?.decode(DSPSettingsState.self) {
            self.dspSettings = dsp
        }
        if let dev = try? resolvedDevices?.decode(AudioDevicesResponse.self) {
            self.applyFullAudioDevicesSnapshot(dev)
        }
        if let rm = try? resolvedRoom?.decode(RoomAcousticState.self) {
            self.roomAcousticState = rm
        }
        if let drc = try? resolvedDrc?.decode(LateNightDRCState.self) {
            self.lateNightDRC = drc
        }
        if let mas = try? resolvedMastering?.decode(MasteringRestorationState.self) {
            self.masteringRestoration = mas
        }
        if let wl = try? resolvedWled?.decode(WLEDSettings.self) {
            self.wledSettings = wl
        }
        if let ai = try? resolvedAi?.decode(AICuratorSettings.self) {
            self.aiCuratorSettings = ai
        }
        if let acc = try? resolvedAccount?.decode(AccountHealthStatus.self) {
            self.accountStatus = acc
        }
        if let ut = try? resolvedUserToken?.decode(UserTokenStatus.self) {
            self.userTokenStatus = ut
        }
        if let sy = try? resolvedSync?.decode(CloudSyncStatus.self) {
            self.cloudSyncStatus = sy
        }
        if let tv = try? resolvedTvConfig?.decode(TVLibraryConfiguration.self) {
            self.tvLibraryConfig = tv
        }
        if let inf = try? resolvedInfo?.decode(ServerInfoResponse.self) {
            applyHydratedServerInfo(inf)
        }
        if let sw = try? resolvedSwUpdate?.decode(ServerSoftwareUpdateStatus.self) {
            applySoftwareUpdateStatus(sw, isManualCheck: false, isLivePush: false)
        }
        hasCompletedInitialSoftwareUpdateHydration = true
        if let dlna = try? resolvedDlna?.decode(DLNADiscoveryStatus.self) {
            self.dlnaDiscoveryStatus = dlna
        }
        if let dmr = try? resolvedDmr?.decode(LocalDMRStatus.self) {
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

        let decodedPlaylists = try? await playlistsEnv?.decodeOffMainThread(PlaylistsResponse.self)
        let decodedArtists = try? await artistsEnv?.decodeOffMainThread(ArtistsResponse.self)
        let decodedAlbums = try? await albumsEnv?.decodeOffMainThread(AlbumsResponse.self)
        let decodedSongs = try? await songsEnv?.decodeOffMainThread(SongsResponse.self)
        let decodedRecent = try? await recentEnv?.decodeOffMainThread(LibraryRecentResponse.self)
        let decodedStations = try? await stationsEnv?.decodeOffMainThread(StationsResponse.self)
        let decodedExplore = try? await exploreEnv?.decodeOffMainThread(ExploreFeedResponse.self)
        guard !Task.isCancelled, self.activeTransport === transport, self.activeHostProfile?.id == expectedHostId else { return }

        var anyCatalogSectionDecoded = false
        if let pl = decodedPlaylists {
            self.playlists = pl.playlists
            anyCatalogSectionDecoded = true
        }
        if let ar = decodedArtists {
            self.artists = ar.artists
            anyCatalogSectionDecoded = true
        }
        if let al = decodedAlbums {
            self.albums = al.albums
            anyCatalogSectionDecoded = true
        }
        if let sg = decodedSongs {
            self.songs = mergeOptimisticAddedTracks(into: sg.songs, pruneMatched: true)
            anyCatalogSectionDecoded = true
        }
        if let rc = decodedRecent {
            self.recentTracks = mergeOptimisticAddedTracks(into: rc.songs, pruneMatched: false)
            self.recentAlbums = rc.albums
            anyCatalogSectionDecoded = true
        }
        if let st = decodedStations {
            self.stations = st.stations
            anyCatalogSectionDecoded = true
        }
        if let ex = decodedExplore {
            self.exploreFeed = ex
            anyCatalogSectionDecoded = true
        }

        if anyCatalogSectionDecoded {
            if let hostId = activeHostProfile?.id {
                lastFullHydrationHostId = hostId
                lastFullHydrationAt = Date()
            }
            await persistLibrarySnapshotIfConnected()
        }
    }

    public func refreshPlaylists(force: Bool = false) async {
        guard let transport = activeTransport else { return }
        let params: [String: AnyCodable] = force ? ["refresh": .bool(true)] : [:]
        if let env = try? await transport.request(action: "get_playlists", params: params),
           let pl = try? await env.decodeOffMainThread(PlaylistsResponse.self) {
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

        if let ar = try? await artistsEnv?.decodeOffMainThread(ArtistsResponse.self) { self.artists = ar.artists }
        if let al = try? await albumsEnv?.decodeOffMainThread(AlbumsResponse.self) { self.albums = al.albums }
        if let sg = try? await songsEnv?.decodeOffMainThread(SongsResponse.self) {
            self.songs = mergeOptimisticAddedTracks(into: sg.songs, pruneMatched: true)
        }
        if let rc = try? await recentEnv?.decodeOffMainThread(LibraryRecentResponse.self) {
            self.recentTracks = mergeOptimisticAddedTracks(into: rc.songs, pruneMatched: false)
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
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerPreFadeVolume = nil
        sleepTimerMode = .off
        sleepTimerRemainingSec = nil
        queue = PlaybackQueueInfo()
        playlists = []
        playlistTracksByKey.removeAll()
        optimisticAddedTracks.removeAll()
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
        signalPathTopology = SignalPathTopologyConfig()
        signalPathTopologyLoaded = false
        stopAfterCurrent = false
        pendingStopAfterUntil = nil
        pendingAmpPowerUntil = nil
        hasReceivedAmpStatusFromServer = false
        ampManualReconnectTask?.cancel()
        ampManualReconnectTask = nil
        ampOfflineGraceTask?.cancel()
        ampOfflineGraceTask = nil
        isAmpOfflineBannerVisible = false
        isAmpManualReconnectPending = false
        isQueueDragActive = false
        deferredQueueDuringDrag = nil
        wledSettings = nil
        aiCuratorSettings = nil
        accountStatus = nil
        userTokenStatus = nil
        cloudSyncStatus = nil
        serverInfo = nil
        softwareUpdateStatus = nil
        endServerUpdateRestartGraceWindow()
        lastNotifiedServerUpdateVersion = nil
        hasCompletedInitialSoftwareUpdateHydration = false
        shareAccessQR = nil
        catalogCharts = []
        isDuckingActive = false
        tvLibraryConfig = TVLibraryConfiguration()
        dlnaDiscoveryStatus = DLNADiscoveryStatus()
        localDMRStatus = LocalDMRStatus()
        rtaLevels = Array(repeating: 0.05, count: 32)
        liveSpectralAnalysis = nil
        lastFullHydrationHostId = nil
        lastFullHydrationAt = nil
        hasReceivedInitialPlayerStatus = false
        hasUserInitiatedPlaybackInCurrentSession = false
        clearOptimisticPlaybackLaunch()
        pendingForegroundLandingCheck = false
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
        if isDemoMode {
            await sendTransportMediaFastPath(endpoint: "play_pause")
            return
        }
        if playerStatus.track != nil {
            let shouldPause = playerStatus.isPlaying
            if shouldPause {
                pendingPauseUntil = ContinuousClock.now + .milliseconds(1800)
                clearOptimisticPlaybackLaunch()
                playerStatus.isBuffering = false
                playerStatus.isStagingBuffer = false
                playerStatus.loadingStage = nil
            } else {
                pendingPauseUntil = nil
            }
            let livePos = scrubberClock.position()
            playerStatus.position = livePos
            playerStatus.playerState = shouldPause ? "paused" : "playing"
            scrubberClock.synchronize(
                position: livePos,
                duration: playerStatus.duration,
                isPlaying: playerStatus.isPlaying
            )
            scheduleTrackBoundaryWatchdogIfNeeded()
            notifySystemMediaChanged()
            await sendTransportMediaFastPath(endpoint: shouldPause ? "pause" : "play")
            return
        }
        await sendTransportMediaFastPath(endpoint: "play_pause")
    }

    public func play() async {
        pendingPauseUntil = nil
        if !isDemoMode, playerStatus.track != nil {
            let livePos = scrubberClock.position()
            playerStatus.position = livePos
            playerStatus.playerState = "playing"
            scrubberClock.synchronize(
                position: livePos,
                duration: playerStatus.duration,
                isPlaying: true
            )
            scheduleTrackBoundaryWatchdogIfNeeded()
            notifySystemMediaChanged()
        }
        await sendTransportMediaFastPath(endpoint: "play")
    }

    public func pause() async {
        pendingPauseUntil = ContinuousClock.now + .milliseconds(1800)
        clearOptimisticPlaybackLaunch()
        trackBoundaryWatchdogTask?.cancel()
        trackBoundaryWatchdogTask = nil
        transientStopRecoveryTask?.cancel()
        transientStopRecoveryTask = nil
        if !isDemoMode, playerStatus.track != nil {
            playerStatus.isBuffering = false
            playerStatus.isStagingBuffer = false
            playerStatus.loadingStage = nil
            let livePos = scrubberClock.position()
            playerStatus.position = livePos
            playerStatus.playerState = "paused"
            scrubberClock.synchronize(
                position: livePos,
                duration: playerStatus.duration,
                isPlaying: false
            )
            notifySystemMediaChanged()
        }
        await sendTransportMediaFastPath(endpoint: "pause")
    }

    public func nextTrack() async {
        await sendTransportMediaFastPath(endpoint: "next")
    }

    public func previousTrack() async {
        await sendTransportMediaFastPath(endpoint: "previous")
    }

    public func beginScrub() {
        scrubberClock.beginScrubbing()
    }

    public func updateScrub(to seconds: Double) {
        scrubberClock.updateScrubbing(to: seconds)
    }

    public func cancelScrub() {
        scrubberClock.cancelScrubbing()
    }

    public func commitScrub(to seconds: Double) async {
        scrubberClock.commitScrubbing(at: seconds)
        playerStatus.position = seconds
        scheduleTrackBoundaryWatchdogIfNeeded()
        notifySystemMediaChanged()
        await sendBestEffort(action: "seek", params: ["position": .double(seconds)])
    }

    public var isExternalAmpVolumeInteractive: Bool {
        guard playerStatus.isExternalAmpActive else { return playerStatus.isVolumeControlAvailable }
        return hasReceivedAmpStatusFromServer && playerStatus.isExternalAmpVolumeInteractive
    }

    /// True when the currently selected output device uses the `SDM-Link v1` Direct ALSA DMA transport (`UDP-ISO` / `TCP`).
    public var isActiveOutputSDMLink: Bool {
        if dspSettings?.isSdmLink == true {
            return true
        }
        guard let dev = audioDevices?.currentDevice, dev.isDLNA else { return false }
        return dev.isSDMLink
    }

    /// True when the active output endpoint supports 64-bit network DSP streaming
    /// (`SDM-Link v1` or `UPnP / DLNA` Native DSD / HQ NOS).
    public var isNetworkDSPCapableOutput: Bool {
        if dspSettings?.isNetworkDspCapableTransport == true || playerStatus.isUpnpNativeDsd == true || isActiveOutputSDMLink {
            return true
        }
        guard let dev = audioDevices?.currentDevice, dev.isDLNA else { return false }
        return dev.isNetworkDSPCapable
    }

    /// True only when the active network output streams true 1-bit Native DSD (`DSD_U32_BE`/`DSD_U32_LE` or `.dff`/`.dsf`),
    /// distinguishing Native DSD from `SDM-Link` DoP (`dop_s32_le`) and PCM (`s32_le`).
    public var isTrueNativeDSDOutput: Bool {
        let rawWire = [
            dspSettings?.sdmLinkWireFormat,
            playerStatus.upnpDsdContainer,
            dspSettings?.upnpDsdContainer,
            audioDevices?.currentDevice?.preferredDSDContainer
        ]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .first { !$0.isEmpty }?
        .lowercased() ?? ""

        if rawWire == "dop_s32_le" || rawWire == "s32_le" || rawWire == "s24_3le" || rawWire == "s16_le" {
            return false
        }
        if let dsp = dspSettings {
            return dsp.isTrueNativeDsdTransport || (playerStatus.isUpnpNativeDsd == true)
        }
        if let dev = audioDevices?.currentDevice, dev.isDLNA {
            return dev.isTrueNativeDSD || (playerStatus.isUpnpNativeDsd == true)
        }
        return playerStatus.isUpnpNativeDsd == true
    }

    public var needsHiResBridgeDriver: Bool {
        if let dsp = dspSettings {
            return dsp.needsHiResBridgeDriver && !isNetworkDSPCapableOutput
        }
        let configured = (playerStatus.dspConfiguredMode ?? playerStatus.dspMode ?? "passthrough").lowercased()
        let wantsLocalDsp = configured == "sdm_dop" || configured == "hq_nos_pcm"
        return wantsLocalDsp && !isNetworkDSPCapableOutput && (playerStatus.hiresBridgeInstalled == false)
    }

    private func updateAmpOfflineBannerState(for status: PlayerStatus) {
        guard status.isExternalAmpActive, hasReceivedAmpStatusFromServer else {
            ampOfflineGraceTask?.cancel()
            ampOfflineGraceTask = nil
            isAmpOfflineBannerVisible = false
            return
        }
        if status.ampConnected == true {
            ampOfflineGraceTask?.cancel()
            ampOfflineGraceTask = nil
            isAmpOfflineBannerVisible = false
            isAmpManualReconnectPending = false
            ampManualReconnectTask?.cancel()
            ampManualReconnectTask = nil
            return
        }
        let hasImmediateFailure = (status.ampReconnectAttempt ?? 0) >= 1
            || !(status.ampLastError?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        if hasImmediateFailure {
            ampOfflineGraceTask?.cancel()
            ampOfflineGraceTask = nil
            isAmpOfflineBannerVisible = true
        } else if !isAmpOfflineBannerVisible && ampOfflineGraceTask == nil {
            ampOfflineGraceTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(1300))
                guard !Task.isCancelled, let self else { return }
                self.ampOfflineGraceTask = nil
                if self.playerStatus.isExternalAmpActive && self.playerStatus.ampConnected != true {
                    self.isAmpOfflineBannerVisible = true
                }
            }
        }
    }

    public func setQueueDragActive(_ active: Bool) {
        guard isQueueDragActive != active else { return }
        isQueueDragActive = active
        if !active, let deferred = deferredQueueDuringDrag {
            deferredQueueDuringDrag = nil
            applyQueueSnapshot(deferred)
        }
    }

    private func applyQueueSnapshot(_ incoming: PlaybackQueueInfo) {
        if isQueueDragActive {
            deferredQueueDuringDrag = incoming
            return
        }
        let now = ContinuousClock.now
        let hasInFlight = pendingQueueMutations > 0
            && lastQueueMutationSentAt.map { (now - $0) < .milliseconds(2500) } ?? false
        if incoming.revision > 0 && queue.revision > 0 {
            if hasInFlight && incoming.revision <= queue.revision {
                return
            }
            if !hasInFlight && incoming.revision < queue.revision {
                return
            }
        }
        queue = incoming
        if let pendingStopUntil = pendingStopAfterUntil, now < pendingStopUntil {
            queue.stopAfterCurrent = stopAfterCurrent
        } else {
            stopAfterCurrent = incoming.stopAfterCurrent
            playerStatus.stopAfterCurrent = incoming.stopAfterCurrent
        }
    }

    public func refreshQueueSnapshot() async {
        guard let transport = activeTransport else { return }
        if let env = try? await transport.request(action: "get_queue"),
           let fresh = try? env.decode(PlaybackQueueInfo.self) {
            queue = fresh
            if pendingStopAfterUntil.map({ ContinuousClock.now >= $0 }) ?? true {
                stopAfterCurrent = fresh.stopAfterCurrent
                playerStatus.stopAfterCurrent = fresh.stopAfterCurrent
            }
        }
    }

    public func setVolume(_ value: Double) async {
        guard isExternalAmpVolumeInteractive else { return }
        volumeThrottleTask?.cancel()
        volumeThrottleTask = nil
        pendingThrottledVolume = nil
        let clampedInt = max(0, min(playerStatus.effectiveMaxVolume, Int(value.rounded())))
        if clampedInt > 0 {
            preSoftMuteVolume = clampedInt
        }
        if playerStatus.isExternalAmpActive {
            playerStatus.ampVolume = clampedInt
            playerStatus.ampMuted = false
        } else {
            playerStatus.volume = clampedInt
        }
        lastVolumeSendAt = ContinuousClock.now
        await sendTransportMediaFastPath(
            endpoint: "set_volume",
            params: ["volume": .int(clampedInt)]
        )
    }

    /// Live-throttled (`60 ms`) volume sender invoked while dragging sliders, matching PWA behavior.
    public func setVolumeLive(_ value: Double) {
        guard isExternalAmpVolumeInteractive else { return }
        let clampedInt = max(0, min(playerStatus.effectiveMaxVolume, Int(value.rounded())))
        if clampedInt > 0 {
            preSoftMuteVolume = clampedInt
        }
        if playerStatus.isExternalAmpActive {
            playerStatus.ampVolume = clampedInt
            playerStatus.ampMuted = false
        } else {
            playerStatus.volume = clampedInt
        }
        pendingThrottledVolume = clampedInt

        let now = ContinuousClock.now
        if let lastAt = lastVolumeSendAt, (now - lastAt) < .milliseconds(60) {
            guard volumeThrottleTask == nil else { return }
            volumeThrottleTask = Task { [weak self] in
                defer { self?.volumeThrottleTask = nil }
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled, let self, let target = self.pendingThrottledVolume else { return }
                self.pendingThrottledVolume = nil
                self.lastVolumeSendAt = ContinuousClock.now
                await self.sendTransportMediaFastPath(
                    endpoint: "set_volume",
                    params: ["volume": .int(target)]
                )
            }
            return
        }

        volumeThrottleTask?.cancel()
        volumeThrottleTask = nil
        pendingThrottledVolume = nil
        lastVolumeSendAt = now
        Task { [weak self] in
            await self?.sendTransportMediaFastPath(
                endpoint: "set_volume",
                params: ["volume": .int(clampedInt)]
            )
        }
    }

    public func stepVolume(by delta: Int) async {
        guard isExternalAmpVolumeInteractive else { return }
        let clampedDelta = max(-10, min(10, delta))
        guard clampedDelta != 0 else { return }
        let next = max(0, min(playerStatus.effectiveMaxVolume, playerStatus.effectiveVolume + clampedDelta))
        if next > 0 {
            preSoftMuteVolume = next
        }
        if playerStatus.isExternalAmpActive {
            playerStatus.ampVolume = next
            if clampedDelta > 0 { playerStatus.ampMuted = false }
        } else {
            playerStatus.volume = next
        }
        lastVolumeSendAt = ContinuousClock.now
        guard let transport = activeTransport else { return }
        do {
            let env = try await transport.request(
                action: "step_volume",
                params: ["delta": .int(clampedDelta)],
                timeout: .seconds(5)
            )
            struct StepVolumeAck: Decodable {
                let volume: Int?
                let ampVolume: Int?
                let ampMuted: Bool?
                enum CodingKeys: String, CodingKey {
                    case volume
                    case ampVolume = "amp_volume"
                    case ampMuted = "amp_muted"
                }
            }
            if let ack = try? env.decode(StepVolumeAck.self) {
                if let ampVol = ack.ampVolume, playerStatus.isExternalAmpActive {
                    playerStatus.ampVolume = ampVol
                } else if let vol = ack.volume {
                    if playerStatus.isExternalAmpActive {
                        playerStatus.ampVolume = vol
                    } else {
                        playerStatus.volume = vol
                    }
                }
                if let muted = ack.ampMuted {
                    playerStatus.ampMuted = muted
                }
            }
        } catch {
            // Backward compatibility with AMRMac servers prior to `step_volume`
            await setVolume(Double(next))
        }
    }

    public func toggleAmpPower(on explicitOn: Bool? = nil) async {
        guard playerStatus.isExternalAmpActive else { return }
        guard deviceAuth?.allowLibraryModification ?? true else {
            bannerError = AMRLocalization.string(
                "amp.power_denied",
                en: "Amplifier power control is disabled for this device in Mac settings.",
                ru: "Управление питанием усилителя отключено для этого устройства в настройках Mac."
            )
            return
        }
        let targetOn = explicitOn ?? (playerStatus.ampPoweredOn == false)
        let cleanBrand = playerStatus.ampBrandName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        playerStatus.ampPoweredOn = targetOn
        pendingAmpPowerUntil = ContinuousClock.now + .milliseconds(2500)
        if cleanBrand.isEmpty {
            toastMessage = targetOn
                ? AMRLocalization.string("amp.power_on_generic", en: "⚡ Powering on amplifier…", ru: "⚡ Включение усилителя…")
                : AMRLocalization.string("amp.power_off_generic", en: "⏻ Amplifier switched to Standby", ru: "⏻ Усилитель переведён в режим ожидания")
        } else {
            toastMessage = targetOn
                ? AMRLocalization.format("amp.power_on_toast", en: "⚡ Powering on %@…", ru: "⚡ Включение усилителя %@…", cleanBrand)
                : AMRLocalization.format("amp.power_off_toast", en: "⏻ %@ switched to Standby", ru: "⏻ Усилитель %@ переведён в режим ожидания", cleanBrand)
        }

        guard let transport = activeTransport else { return }
        do {
            let env = try await transport.request(
                action: "set_amp_power",
                params: ["on": .bool(targetOn)],
                timeout: .seconds(8)
            )
            struct AmpPowerAck: Decodable {
                let ampPoweredOn: Bool?
                let poweredOn: Bool?
                let ampVolume: Int?
                let ampMuted: Bool?
                enum CodingKeys: String, CodingKey {
                    case ampPoweredOn = "amp_powered_on"
                    case poweredOn = "powered_on"
                    case ampVolume = "amp_volume"
                    case ampMuted = "amp_muted"
                }
            }
            if let ack = try? env.decode(AmpPowerAck.self) {
                pendingAmpPowerUntil = nil
                if let resolvedPower = ack.ampPoweredOn ?? ack.poweredOn {
                    playerStatus.ampPoweredOn = resolvedPower
                    if !resolvedPower {
                        playerStatus.ampWarmingUp = false
                        playerStatus.ampWarmupRemainingSec = 0
                    }
                }
                if let vol = ack.ampVolume { playerStatus.ampVolume = vol }
                if let muted = ack.ampMuted { playerStatus.ampMuted = muted }
            }
        } catch {
            pendingAmpPowerUntil = nil
            bannerError = error.localizedDescription
        }
    }

    public func reconnectAmp() async {
        guard playerStatus.isExternalAmpActive else { return }
        isAmpManualReconnectPending = true
        ampManualReconnectTask?.cancel()
        ampManualReconnectTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1800))
            guard !Task.isCancelled, let self else { return }
            self.isAmpManualReconnectPending = false
        }
        await sendBestEffort(action: "reconnect_amp")
    }

    public func toggleStopAfterCurrent(_ explicitEnabled: Bool? = nil) async {
        let nextEnabled = explicitEnabled ?? !stopAfterCurrent
        stopAfterCurrent = nextEnabled
        playerStatus.stopAfterCurrent = nextEnabled
        queue.stopAfterCurrent = nextEnabled
        pendingStopAfterUntil = ContinuousClock.now + .milliseconds(1800)
        toastMessage = nextEnabled
            ? AMRLocalization.string("queue.stop_after_armed", en: "⏸ Will stop after current track", ru: "⏸ Остановится по окончании трека")
            : AMRLocalization.string("queue.stop_after_cancelled", en: "▶ Stop after current track cancelled", ru: "▶ Остановка после трека отменена")

        queueMutationSeq += 1
        let mutId = queueMutationSeq
        guard let transport = activeTransport else { return }
        do {
            let env = try await transport.request(
                action: "set_stop_after_current",
                params: [
                    "enabled": .bool(nextEnabled),
                    "client_mutation_id": .int(mutId)
                ],
                timeout: .seconds(6)
            )
            struct StopAfterAck: Decodable {
                let stopAfterCurrent: Bool?
                let queueRevision: UInt64?
                enum CodingKeys: String, CodingKey {
                    case stopAfterCurrent = "stop_after_current"
                    case queueRevision = "queue_revision"
                }
            }
            if let ack = try? env.decode(StopAfterAck.self) {
                if let resolved = ack.stopAfterCurrent {
                    stopAfterCurrent = resolved
                    playerStatus.stopAfterCurrent = resolved
                    queue.stopAfterCurrent = resolved
                }
                if let rev = ack.queueRevision, rev > queue.revision {
                    queue.revision = rev
                }
            }
        } catch {
            pendingStopAfterUntil = nil
            stopAfterCurrent = !nextEnabled
            playerStatus.stopAfterCurrent = stopAfterCurrent
            queue.stopAfterCurrent = stopAfterCurrent
            bannerError = error.localizedDescription
        }
    }

    public func setStereoMasterEnforcement(_ enabled: Bool) async {
        guard deviceAuth?.allowDACSelection ?? isDemoMode else {
            bannerError = AMRLocalization.string(
                "dac.permission_denied",
                en: "DAC and audio signal path configuration is disabled for this device in Mac settings.",
                ru: "Настройка ЦАП и аудиотракта отключена для этого устройства в настройках Mac."
            )
            return
        }
        playerStatus.isStereoMasterEnforced = enabled
        guard let transport = activeTransport else { return }
        do {
            let env = try await transport.request(
                action: "set_stereo_master_enforcement",
                params: ["enabled": .bool(enabled)],
                timeout: .seconds(6)
            )
            struct StereoAck: Decodable {
                let stereoMasterEnforced: Bool?
                enum CodingKeys: String, CodingKey {
                    case stereoMasterEnforced = "stereo_master_enforced"
                }
            }
            if let ack = try? env.decode(StereoAck.self), let applied = ack.stereoMasterEnforced {
                playerStatus.isStereoMasterEnforced = applied
            }
        } catch {
            bannerError = error.localizedDescription
        }
    }

    public func loadSignalPathTopology(force: Bool = false) async {
        guard force || !signalPathTopologyLoaded else { return }
        guard let transport = activeTransport else { return }
        if let env = try? await transport.request(action: "get_signal_path_topology", params: [:], timeout: .seconds(5)),
           let decoded = try? env.decode(SignalPathTopologyConfig.self) {
            signalPathTopology = decoded
            signalPathTopologyLoaded = true
        }
    }

    @discardableResult
    public func saveSignalPathTopology(_ config: SignalPathTopologyConfig) async -> Bool {
        guard deviceAuth?.allowDACSelection ?? isDemoMode else {
            bannerError = AMRLocalization.string(
                "dac.permission_denied",
                en: "DAC and audio signal path configuration is disabled for this device in Mac settings.",
                ru: "Настройка ЦАП и аудиотракта отключена для этого устройства в настройках Mac."
            )
            return false
        }
        guard let transport = activeTransport else { return false }
        let previousTopology = signalPathTopology
        let previousLoaded = signalPathTopologyLoaded
        signalPathTopology = config
        signalPathTopologyLoaded = true
        do {
            let env = try await transport.request(
                action: "set_signal_path_topology",
                params: config.toParamsDictionary(),
                timeout: .seconds(8)
            )
            if let updated = try? env.decode(SignalPathTopologyConfig.self) {
                signalPathTopology = updated
            }
            return true
        } catch {
            // Roll back optimistic mutation when AMRMac 3.1.0+ enforces Mac-only per-device topology editing
            signalPathTopology = previousTopology
            signalPathTopologyLoaded = previousLoaded
            bannerError = error.localizedDescription
            return false
        }
    }

    public func resetSignalPathTopology() async {
        _ = await saveSignalPathTopology(SignalPathTopologyConfig())
    }

    public func toggleMute() async {
        guard isExternalAmpVolumeInteractive else { return }
        if playerStatus.isExternalAmpActive {
            guard deviceAuth?.allowLibraryModification ?? true else {
                bannerError = AMRLocalization.string(
                    "amp.mute_denied",
                    en: "Amplifier mute control is disabled for this device in Mac settings.",
                    ru: "Управление усилителем отключено для этого устройства в настройках Mac."
                )
                return
            }
            let nextMuted = !(playerStatus.ampMuted ?? false)
            playerStatus.ampMuted = nextMuted
            lastVolumeSendAt = ContinuousClock.now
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

    public func toggleFavorite(awaitAck: Bool = false) async {
        let nextFav = !(playerStatus.track?.favorited ?? false)
        let targetId = playerStatus.track?.id ?? ""
        let targetName = playerStatus.track?.name ?? ""
        let targetArtist = playerStatus.track?.artist ?? ""
        if var cur = playerStatus.track {
            cur.favorited = nextFav
            playerStatus.track = cur
            notifySystemMediaChanged()
        }
        let matchesTarget: (TrackInfo) -> Bool = { item in
            (!targetId.isEmpty && item.id == targetId)
                || (!targetName.isEmpty
                    && item.name.caseInsensitiveCompare(targetName) == .orderedSame
                    && item.artist.caseInsensitiveCompare(targetArtist) == .orderedSame)
        }
        for idx in songs.indices where matchesTarget(songs[idx]) {
            songs[idx].favorited = nextFav
        }
        for idx in recentTracks.indices where matchesTarget(recentTracks[idx]) {
            recentTracks[idx].favorited = nextFav
        }
        for idx in queue.tracks.indices where matchesTarget(queue.tracks[idx]) {
            queue.tracks[idx].favorited = nextFav
        }
        for idx in queue.upcomingTracks.indices where matchesTarget(queue.upcomingTracks[idx]) {
            queue.upcomingTracks[idx].favorited = nextFav
        }
        toastMessage = nextFav
            ? AMRLocalization.string("player.fav_added", en: "★ Added to Favorites", ru: "★ Добавлено в избранное")
            : AMRLocalization.string("player.fav_removed", en: "☆ Removed from Favorites", ru: "☆ Удалено из избранного")
        if awaitAck, let transport = activeTransport {
            _ = try? await transport.request(action: "favorite", params: ["favorited": .bool(nextFav)], timeout: .seconds(4))
        } else {
            await sendBestEffort(action: "favorite", params: ["favorited": .bool(nextFav)])
        }
    }

    public func isCurrentTrack(_ track: TrackInfo) -> Bool {
        guard let current = playerStatus.track else { return false }
        return current.matchesTrack(track)
    }

    public func upcomingQueueIndex(for track: TrackInfo) -> Int? {
        queue.upcomingTracks.firstIndex { $0.matchesTrack(track) }
    }

    private func sendOptimisticQueueMutation(
        action: String,
        params: [String: AnyCodable],
        optimisticUpdate: () -> Void
    ) async {
        queueMutationSeq += 1
        let mutId = queueMutationSeq
        pendingQueueMutations += 1
        lastQueueMutationSentAt = ContinuousClock.now
        optimisticUpdate()

        var payload = params
        payload["client_mutation_id"] = .int(mutId)

        guard let transport = activeTransport else {
            pendingQueueMutations = max(0, pendingQueueMutations - 1)
            return
        }
        do {
            let env = try await transport.request(action: action, params: payload, timeout: .seconds(8))
            struct QueueMutationAck: Decodable {
                let queueRevision: UInt64?
                let revision: UInt64?
                enum CodingKeys: String, CodingKey {
                    case queueRevision = "queue_revision"
                    case revision
                }
            }
            if let ack = try? env.decode(QueueMutationAck.self) {
                let rev = ack.queueRevision ?? ack.revision ?? 0
                if rev > queue.revision {
                    queue.revision = rev
                }
            }
            pendingQueueMutations = max(0, pendingQueueMutations - 1)
        } catch {
            pendingQueueMutations = max(0, pendingQueueMutations - 1)
            bannerError = error.localizedDescription
            await refreshQueueSnapshot()
        }
    }

    public func playNextInQueue(_ track: TrackInfo) async {
        if let existingIndex = upcomingQueueIndex(for: track) {
            if existingIndex > 0 {
                await moveQueueTrack(from: existingIndex, to: 0)
            }
            toastMessage = AMRLocalization.format("queue.playing_next_toast", en: "Playing next: “%@”", ru: "Сыграет следующим: «%@»", track.name)
            return
        }
        toastMessage = AMRLocalization.format("queue.playing_next_toast", en: "Playing next: “%@”", ru: "Сыграет следующим: «%@»", track.name)
        await sendOptimisticQueueMutation(
            action: "queue_play_next",
            params: ["track": Self.trackPayload(track)]
        ) {
            queue.upcomingTracks.insert(track, at: 0)
            queue.totalTracks += 1
        }
    }

    public func addTrackToQueue(_ track: TrackInfo) async {
        toastMessage = AMRLocalization.format("queue.added_toast", en: "Added “%@” to Queue", ru: "«%@» добавлено в очередь", track.name)
        await sendOptimisticQueueMutation(
            action: "queue_add",
            params: ["track": Self.trackPayload(track)]
        ) {
            queue.upcomingTracks.append(track)
            queue.totalTracks += 1
        }
    }

    public func playTracksNext(_ tracks: [TrackInfo], title: String? = nil) async {
        guard !tracks.isEmpty else { return }
        let countStr = AMRLocalization.tracksCount(tracks.count)
        if let cleanTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines), !cleanTitle.isEmpty {
            toastMessage = AMRLocalization.format(
                "queue.playing_next_batch",
                en: "Playing next: %@ (%@)",
                ru: "Включено далее: %@ (%@)",
                cleanTitle,
                countStr
            )
        } else {
            toastMessage = AMRLocalization.format(
                "queue.playing_next_count_only",
                en: "Playing next: %@",
                ru: "Включено далее: %@",
                countStr
            )
        }
        await sendOptimisticQueueMutation(
            action: "queue_play_next",
            params: ["tracks": .array(tracks.map(Self.trackPayload))]
        ) {
            queue.upcomingTracks.insert(contentsOf: tracks, at: 0)
            queue.totalTracks += tracks.count
        }
    }

    public func addTracksToQueue(_ tracks: [TrackInfo], title: String? = nil) async {
        guard !tracks.isEmpty else { return }
        let countStr = AMRLocalization.tracksCount(tracks.count)
        if let cleanTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines), !cleanTitle.isEmpty {
            toastMessage = AMRLocalization.format(
                "queue.added_batch",
                en: "Added to Queue: %@ (%@)",
                ru: "Добавлено в очередь: %@ (%@)",
                cleanTitle,
                countStr
            )
        } else {
            toastMessage = AMRLocalization.format(
                "queue.added_count_only",
                en: "Added to Queue: %@",
                ru: "Добавлено в очередь: %@",
                countStr
            )
        }
        await sendOptimisticQueueMutation(
            action: "queue_add",
            params: ["tracks": .array(tracks.map(Self.trackPayload))]
        ) {
            queue.upcomingTracks.append(contentsOf: tracks)
            queue.totalTracks += tracks.count
        }
    }

    public func enqueueAlbumNext(_ album: AlbumInfo) async {
        let resolvedTracks = await resolveTracksForAlbumEnqueue(album)
        guard !resolvedTracks.isEmpty else { return }
        await playTracksNext(resolvedTracks, title: album.name)
    }

    public func enqueueAlbumLast(_ album: AlbumInfo) async {
        let resolvedTracks = await resolveTracksForAlbumEnqueue(album)
        guard !resolvedTracks.isEmpty else { return }
        await addTracksToQueue(resolvedTracks, title: album.name)
    }

    private func resolveTracksForAlbumEnqueue(_ album: AlbumInfo) async -> [TrackInfo] {
        let rawTracks: [TrackInfo]
        if let existing = album.tracks, !existing.isEmpty {
            rawTracks = existing
        } else if let fetched = try? await fetchAlbumDetail(for: album), let loaded = fetched.tracks, !loaded.isEmpty {
            rawTracks = loaded
        } else {
            return []
        }
        return rawTracks.map { t in
            var copy = t
            if copy.artist.isEmpty { copy.artist = album.artist }
            if copy.album.isEmpty { copy.album = album.name }
            if copy.artworkUrl.isEmpty { copy.artworkUrl = album.artwork }
            return copy
        }
    }

    /// Synchronously mutates `queue.upcomingTracks` AND claims an in-flight mutation revision slot on the exact drop frame
    /// so `setQueueDragActive(false)` never clobbers the user's drop with a stale `deferredQueueDuringDrag` snapshot.
    public func commitQueueMoveOptimistically(from sourceIndex: Int, to destinationIndex: Int) {
        guard queue.upcomingTracks.indices.contains(sourceIndex),
              queue.upcomingTracks.indices.contains(destinationIndex),
              sourceIndex != destinationIndex else { return }
        let moved = queue.upcomingTracks.remove(at: sourceIndex)
        queue.upcomingTracks.insert(moved, at: destinationIndex)

        queueMutationSeq += 1
        let mutId = queueMutationSeq
        pendingQueueMutations += 1
        lastQueueMutationSentAt = ContinuousClock.now
        deferredQueueDuringDrag = nil

        Task { [weak self] in
            guard let self else { return }
            guard let transport = self.activeTransport else {
                self.pendingQueueMutations = max(0, self.pendingQueueMutations - 1)
                return
            }
            let payload: [String: AnyCodable] = [
                "from": .int(sourceIndex),
                "to": .int(destinationIndex),
                "client_mutation_id": .int(mutId)
            ]
            do {
                let env = try await transport.request(action: "queue_move", params: payload, timeout: .seconds(8))
                struct QueueMutationAck: Decodable {
                    let queueRevision: UInt64?
                    let revision: UInt64?
                    enum CodingKeys: String, CodingKey {
                        case queueRevision = "queue_revision"
                        case revision
                    }
                }
                if let ack = try? env.decode(QueueMutationAck.self) {
                    let rev = ack.queueRevision ?? ack.revision ?? 0
                    if rev > self.queue.revision {
                        self.queue.revision = rev
                    }
                }
                self.pendingQueueMutations = max(0, self.pendingQueueMutations - 1)
            } catch {
                self.pendingQueueMutations = max(0, self.pendingQueueMutations - 1)
                self.bannerError = error.localizedDescription
                await self.refreshQueueSnapshot()
            }
        }
    }

    public func moveQueueTrack(from sourceIndex: Int, to destinationIndex: Int) async {
        guard queue.upcomingTracks.indices.contains(sourceIndex),
              queue.upcomingTracks.indices.contains(destinationIndex),
              sourceIndex != destinationIndex else { return }
        await sendOptimisticQueueMutation(
            action: "queue_move",
            params: [
                "from": .int(sourceIndex),
                "to": .int(destinationIndex)
            ]
        ) {
            let moved = queue.upcomingTracks.remove(at: sourceIndex)
            queue.upcomingTracks.insert(moved, at: destinationIndex)
        }
    }

    public func playQueueIndex(_ index: Int) async {
        let candidate: TrackInfo? = {
            if queue.upcomingTracks.indices.contains(index) { return queue.upcomingTracks[index] }
            if queue.tracks.indices.contains(index) { return queue.tracks[index] }
            return nil
        }()
        if let candidate {
            beginOptimisticPlaybackPending(
                id: candidate.id,
                title: candidate.name,
                subtitle: candidate.artist,
                album: candidate.album,
                artworkUrl: candidate.artworkUrl,
                duration: candidate.duration,
                isRadio: false
            )
        }
        await sendBestEffort(action: "queue_play_index", params: ["index": .int(index)])
    }

    public func playHistoryIndex(_ index: Int) async {
        if queue.historyTracks.indices.contains(index) {
            let candidate = queue.historyTracks[index]
            beginOptimisticPlaybackPending(
                id: candidate.id,
                title: candidate.name,
                subtitle: candidate.artist,
                album: candidate.album,
                artworkUrl: candidate.artworkUrl,
                duration: candidate.duration,
                isRadio: false
            )
        }
        await sendBestEffort(action: "play_history_index", params: ["index": .int(index)])
    }

    public func removeQueueIndex(_ index: Int) async {
        guard queue.upcomingTracks.indices.contains(index) else { return }
        await sendOptimisticQueueMutation(
            action: "queue_remove",
            params: ["index": .int(index)]
        ) {
            queue.upcomingTracks.remove(at: index)
            queue.totalTracks = max(0, queue.totalTracks - 1)
        }
    }

    public func clearQueue() async {
        toastMessage = AMRLocalization.string("queue.cleared", en: "Upcoming queue cleared", ru: "Очередь очищена")
        await sendOptimisticQueueMutation(action: "queue_clear", params: [:]) {
            let removed = queue.upcomingTracks.count
            queue.upcomingTracks.removeAll()
            queue.totalTracks = max(0, queue.totalTracks - removed)
        }
    }

    public func saveQueueToPlaylist(name: String, tracks: [TrackInfo]) async {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let transport = activeTransport else { return }
        var params: [String: AnyCodable] = ["name": .string(trimmed)]
        if !tracks.isEmpty {
            params["tracks"] = .array(tracks.map(Self.trackPayload))
            params["track_count"] = .int(tracks.count)
        }
        do {
            let env = try await transport.request(action: "save_queue_to_playlist", params: params, timeout: .seconds(15))
            if let ack = try? env.decode(LibraryMutationAck.self) {
                if ack.isError {
                    toastMessage = ack.message ?? AMRLocalization.string(
                        "library.add_failed",
                        en: "Failed to add to library",
                        ru: "Не удалось добавить в медиатеку"
                    )
                    return
                }
                let resolvedName = (ack.playlist?.isEmpty == false ? ack.playlist : nil)
                    ?? (ack.name?.isEmpty == false ? ack.name : nil)
                    ?? trimmed
                toastMessage = AMRLocalization.format("library.added_playlist", en: "Added playlist “%@”", ru: "Плейлист «%@» добавлен", resolvedName)
            }
            await refreshPlaylists(force: true)
        } catch {
            toastMessage = error.localizedDescription
        }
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
        let initialTrack: TrackInfo? = {
            guard let tracks, !tracks.isEmpty else { return nil }
            if let trackId, let found = tracks.first(where: { $0.id == trackId }) { return found }
            if let trackIndex, trackIndex > 0, tracks.indices.contains(trackIndex - 1) { return tracks[trackIndex - 1] }
            return shuffle ? nil : tracks.first
        }()
        beginOptimisticPlaybackPending(
            id: initialTrack?.id ?? playlist.id ?? playlist.name,
            title: initialTrack?.name ?? playlist.name,
            subtitle: initialTrack?.artist ?? playlist.curatorName ?? "",
            album: initialTrack?.album ?? playlist.name,
            artworkUrl: initialTrack?.artworkUrl ?? playlist.artworkUrl ?? "",
            duration: initialTrack?.duration ?? 0,
            isRadio: false
        )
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
        let initialTrack: TrackInfo? = {
            guard let resolvedTracks, !resolvedTracks.isEmpty else { return nil }
            if let trackIndex, trackIndex > 0, resolvedTracks.indices.contains(trackIndex - 1) {
                return resolvedTracks[trackIndex - 1]
            }
            return shuffle ? nil : resolvedTracks.first
        }()
        beginOptimisticPlaybackPending(
            id: initialTrack?.id ?? album.id,
            title: initialTrack?.name ?? album.name,
            subtitle: initialTrack?.artist ?? album.artist,
            album: album.name,
            artworkUrl: (initialTrack?.artworkUrl.isEmpty == false ? initialTrack?.artworkUrl : nil) ?? album.artwork,
            duration: initialTrack?.duration ?? 0,
            isRadio: false
        )
        await sendBestEffort(action: "play_album", params: params)
    }

    public func playStation(_ station: StationInfo) async {
        beginOptimisticPlaybackPending(
            id: station.id,
            title: station.name,
            subtitle: AMRLocalization.string("player.starting_station", en: "Starting station…", ru: "Запуск станции…"),
            artworkUrl: station.artwork,
            duration: 0,
            isRadio: true
        )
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
        } else if lowerId.hasPrefix("ra.") {
            params["url"] = .string("music://music.apple.com/station/\(station.id)")
        }
        await sendBestEffort(action: "play_station", params: params)
    }

    public func playHeroCard(_ card: ExploreHeroCard) async {
        let cardTitle = card.name.isEmpty ? card.title : card.name
        let isStation = card.type.lowercased().contains("station")
        beginOptimisticPlaybackPending(
            id: card.id,
            title: cardTitle,
            subtitle: isStation
                ? AMRLocalization.string("player.starting_station", en: "Starting station…", ru: "Запуск станции…")
                : card.subtitle,
            artworkUrl: card.artwork,
            duration: 0,
            isRadio: isStation
        )
        var params: [String: AnyCodable] = [
            "index": .int(card.index),
            "name": .string(cardTitle),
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
            beginOptimisticPlaybackPending(
                id: item.id,
                title: item.name,
                subtitle: AMRLocalization.string("player.starting_station", en: "Starting station…", ru: "Запуск станции…"),
                artworkUrl: item.artworkUrl ?? "",
                duration: 0,
                isRadio: true
            )
            var params: [String: AnyCodable] = ["id": .string(item.id), "name": .string(item.name)]
            if let url = item.url, !url.isEmpty {
                params["url"] = .string(url)
            } else if item.id.lowercased().hasPrefix("ra.") {
                params["url"] = .string("music://music.apple.com/station/\(item.id)")
            }
            await sendBestEffort(action: "play_station", params: params)
        } else if lowType.contains("playlist") {
            let pl = PlaylistInfo(name: item.name, artworkUrl: item.artworkUrl, id: item.id, url: item.url, curatorName: item.subtitle, isLocal: false)
            await playPlaylist(pl)
        } else if lowType.contains("album") {
            let alb = AlbumInfo(id: item.id, name: item.name, artist: item.subtitle ?? "", artwork: item.artworkUrl ?? "", url: item.url)
            await playAlbum(alb)
        } else {
            beginOptimisticPlaybackPending(
                id: item.id,
                title: item.name,
                subtitle: item.subtitle ?? "",
                artworkUrl: item.artworkUrl ?? "",
                duration: 0,
                isRadio: false
            )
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
        beginOptimisticPlaybackPending(
            id: track.id,
            title: track.name,
            subtitle: track.artist,
            album: track.album,
            artworkUrl: track.artworkUrl,
            duration: track.duration,
            isRadio: false
        )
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
        let wasDlna = (playerStatus.isDlnaActive == true)
            || (audioDevices?.currentDevice?.isDLNA == true)
            || (dspSettings?.isDlnaActive == true)
        let targetIsDlna = device.isDLNA
        if var existing = audioDevices {
            existing.currentDevice = device
            existing.devices = existing.devices.map { item in
                var copy = item
                copy.isDefault = (item.uid == device.uid)
                return copy
            }
            audioDevices = existing
        }
        playerStatus.isDlnaActive = targetIsDlna
        if wasDlna != targetIsDlna || targetIsDlna {
            syncDSPStateForNetworkTransition(wasDlnaActive: wasDlna, isNowDlnaActive: targetIsDlna, targetDevice: device)
        }
        await sendBestEffort(action: "set_audio_device", params: ["uid": .string(device.uid), "id": .int(device.id)])
    }

    public func canSelectDSPPreset(_ preset: DSPPresetSummary) -> Bool {
        let canUserDSP = deviceAuth?.allowDSPPresetSelection ?? isDemoMode
        guard canUserDSP else { return false }
        let isNetDspCapable = isNetworkDSPCapableOutput
        let isTrueNativeDsd = isTrueNativeDSDOutput
        if !isNetDspCapable && ((dspSettings?.isBlockedNetworkDevice ?? false) || (playerStatus.isDlnaActive == true)) {
            return false
        }
        if preset.mode == "passthrough" || preset.id == "builtin_passthrough" {
            return true
        }
        guard let dsp = dspSettings else { return true }
        guard dsp.usbDacAvailable || isNetDspCapable else { return false }
        if preset.mode == "sdm_dop" {
            let maxRate = dsp.effectiveMaxDSDRate
            let supportsDsd = dsp.supportsDsdDop || isTrueNativeDsd || (audioDevices?.currentDevice?.supportsDSDDoP == true)
            if preset.dsdRate > 256 {
                return supportsDsd && maxRate >= preset.dsdRate
            }
            return supportsDsd && (maxRate == 0 || preset.dsdRate <= maxRate)
        }
        if preset.mode == "hq_nos_pcm" {
            return dsp.supportsNosPcm || isTrueNativeDsd || (audioDevices?.currentDevice?.supportsNOS == true)
        }
        return true
    }

    public func selectDSPPreset(_ preset: DSPPresetSummary) async {
        guard canSelectDSPPreset(preset) else { return }
        if var currentDSP = dspSettings {
            currentDSP.configuredMode = preset.mode
            currentDSP.configuredPresetId = preset.id
            dspSettings = currentDSP
        }
        await sendBestEffort(
            action: "select_dsp_preset",
            params: [
                "preset_id": .string(preset.id),
                "id": .string(preset.id),
                "name": .string(preset.name)
            ]
        )
        let isNonPassthrough = (preset.mode == "sdm_dop" || preset.mode == "hq_nos_pcm")
        let bridgeInstalled = dspSettings?.hiresBridgeInstalled ?? playerStatus.hiresBridgeInstalled ?? true
        if isNonPassthrough && !isNetworkDSPCapableOutput && !bridgeInstalled {
            toastMessage = AMRLocalization.string(
                "dsp.hires_bridge_toast",
                en: "Install the AMR Hi-Res driver on Mac (Settings → Hybrid DSP) to enable DSD & HQ NOS.",
                ru: "Установите драйвер AMR Hi-Res на Mac (Настройки → Hybrid DSP) для работы DSD и HQ NOS."
            )
        }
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
               JSONSerialization.isValidJSONObject(inner),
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
        ip: String? = nil,
        mode: String? = nil,
        ledCount: Int? = nil,
        brightness: Int? = nil,
        defaultTVMode: Bool? = nil,
        idleAutoOffSeconds: Int? = nil
    ) async {
        guard let transport = activeTransport else { return }
        guard isDemoMode || (deviceAuth?.allowLibraryModification ?? true) else { return }
        var params: [String: AnyCodable] = [:]
        if let enabled { params["enabled"] = .bool(enabled) }
        if let ip { params["ip"] = .string(ip) }
        if let mode { params["mode"] = .string(WLEDMode.normalize(mode)) }
        if let ledCount { params["led_count"] = .int(min(max(ledCount, 1), 480)) }
        if let brightness {
            let normalized = min(1.0, max(0.05, Double(brightness) / 255.0))
            params["brightness"] = .double(normalized)
        }
        if let defaultTVMode { params["default_tv_mode"] = .bool(defaultTVMode) }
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

    /// Unified Artist Detail fetcher supporting both `"catalog"` (Apple Music discography + top songs)
    /// and `"library"` views via AMRMac `get_artist_detail`, with graceful fallback to legacy `get_library_artist_detail`.
    public func fetchArtistDetail(
        id: String? = nil,
        artist: String,
        source: String = "catalog"
    ) async throws -> ArtistDetailResponse {
        guard let transport = activeTransport else { throw AMRTransportError.notConnected }
        let normalizedSource = source.lowercased() == "library" ? "library" : "catalog"
        var params: [String: AnyCodable] = [
            "artist": .string(artist),
            "source": .string(normalizedSource)
        ]
        if let id = id?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty {
            params["id"] = .string(id)
        }
        if let country = exploreFeed?.country, !country.isEmpty {
            params["country"] = .string(country)
        }
        do {
            let env = try await transport.request(action: "get_artist_detail", params: params)
            return try env.decode(ArtistDetailResponse.self)
        } catch {
            if normalizedSource == "library" {
                let env = try await transport.request(
                    action: "get_library_artist_detail",
                    params: ["artist": .string(artist)]
                )
                return try env.decode(ArtistDetailResponse.self)
            }
            throw error
        }
    }

    public func fetchLibraryArtistDetail(artist: String) async throws -> ArtistLibraryDetailResponse {
        try await fetchArtistDetail(artist: artist, source: "library")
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
        let stationTitle = AMRLocalization.format("radio.station_name", en: "Radio “%@”", ru: "Радио «%@»", track.name)
        beginOptimisticPlaybackPending(
            id: "radio:\(track.id)",
            title: stationTitle,
            subtitle: AMRLocalization.string("player.starting_station", en: "Starting station…", ru: "Запуск станции…"),
            artworkUrl: track.artworkUrl,
            duration: 0,
            isRadio: true
        )
        await sendBestEffort(
            action: "play_station",
            params: [
                "type": .string("track"),
                "title": .string(track.name),
                "artist": .string(track.artist),
                "name": .string(stationTitle)
            ]
        )
    }

    public func createRadioFromArtist(_ artist: String, id: String? = nil) async {
        let stationTitle = AMRLocalization.format("radio.station_name", en: "Radio “%@”", ru: "Радио «%@»", artist)
        beginOptimisticPlaybackPending(
            id: "radio:\(artist)",
            title: stationTitle,
            subtitle: AMRLocalization.string("player.starting_station", en: "Starting station…", ru: "Запуск станции…"),
            duration: 0,
            isRadio: true
        )
        // Use AMRMac's canonical `"Станция «…»"` wire marker so `PlaybackRouter+Stations` never misclassifies
        // an unresolved English `"Radio “…”"` label as a local Music.app playlist name.
        var params: [String: AnyCodable] = [
            "type": .string("artist"),
            "artist": .string(artist),
            "query": .string(artist),
            "name": .string("Станция «\(artist)»")
        ]
        if let id = id?.trimmingCharacters(in: .whitespacesAndNewlines), !id.isEmpty {
            params["id"] = .string(id)
        }
        await sendBestEffort(action: "play_station", params: params)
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
        let result = try env.decode(AICurateResult.self)
        if result.status == "error" || result.status == "disabled" {
            let errMsg = result.message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !errMsg.isEmpty {
                bannerError = errMsg
                throw AMRTransportError.serverError(action: "ai_curate_from_track", message: errMsg)
            }
        }
        if autoPlay && !result.songs.isEmpty {
            if !isDemoMode {
                let qName = result.title.isEmpty ? "AI: \(track.name)" : result.title
                await playSearchResults(
                    tracks: result.songs,
                    startIndex: 0,
                    queueName: qName,
                    curatorPrompt: result.prompt.isEmpty ? track.name : result.prompt
                )
            }
        }
        return result
    }

    private struct LibraryMutationAck: Decodable {
        let status: String?
        let message: String?
        let deletedCount: Int?
        let name: String?
        let playlist: String?

        enum CodingKeys: String, CodingKey {
            case status, message, name, playlist
            case deletedCount = "deleted_count"
        }

        var isError: Bool {
            status?.lowercased() == "error"
        }
    }

    private func pruneExpiredOptimisticAddedTracks(now: Date = Date()) {
        optimisticAddedTracks.removeAll { now.timeIntervalSince($0.addedAt) > Self.optimisticAddedTrackTTL }
    }

    private func recordOptimisticAddedTrack(_ rawTrack: TrackInfo) {
        let trimmedName = rawTrack.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedId = rawTrack.id.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty || !trimmedId.isEmpty else { return }

        var normalized = rawTrack
        normalized.isLocal = true
        normalized.inLibrary = true

        let now = Date()
        pruneExpiredOptimisticAddedTracks(now: now)
        optimisticAddedTracks.removeAll { $0.track.matchesTrack(normalized) }
        optimisticAddedTracks.insert(OptimisticAddedTrackEntry(track: normalized, addedAt: now), at: 0)
        if optimisticAddedTracks.count > Self.maxOptimisticAddedTracks {
            optimisticAddedTracks = Array(optimisticAddedTracks.prefix(Self.maxOptimisticAddedTracks))
        }

        if !songs.contains(where: { $0.matchesTrack(normalized) }) {
            songs.insert(normalized, at: 0)
        }
        if !recentTracks.contains(where: { $0.matchesTrack(normalized) }) {
            recentTracks.insert(normalized, at: 0)
        }
        if var current = playerStatus.track, current.matchesTrack(normalized) {
            current.inLibrary = true
            current.isLocal = true
            playerStatus.track = current
        }
        for key in playlistTracksByKey.keys {
            guard var list = playlistTracksByKey[key] else { continue }
            var changed = false
            for idx in list.indices where list[idx].matchesTrack(normalized) {
                list[idx].inLibrary = true
                list[idx].isLocal = true
                changed = true
            }
            if changed {
                playlistTracksByKey[key] = list
            }
        }
    }

    private func removeOptimisticAddedTrack(_ target: TrackInfo, pruneCollections: Bool) {
        optimisticAddedTracks.removeAll { $0.track.matchesTrack(target) }
        if pruneCollections {
            songs.removeAll { $0.matchesTrack(target) }
            recentTracks.removeAll { $0.matchesTrack(target) }
        }
        if var current = playerStatus.track, current.matchesTrack(target) {
            current.inLibrary = false
            current.isLocal = false
            playerStatus.track = current
        }
        for key in playlistTracksByKey.keys {
            guard var list = playlistTracksByKey[key] else { continue }
            var changed = false
            for idx in list.indices where list[idx].matchesTrack(target) {
                list[idx].inLibrary = false
                list[idx].isLocal = false
                changed = true
            }
            if changed {
                playlistTracksByKey[key] = list
            }
        }
    }

    private func mergeOptimisticAddedTracks(into serverTracks: [TrackInfo], pruneMatched: Bool) -> [TrackInfo] {
        pruneExpiredOptimisticAddedTracks()
        guard !optimisticAddedTracks.isEmpty else { return serverTracks }
        if pruneMatched {
            optimisticAddedTracks.removeAll { entry in
                serverTracks.contains(where: { $0.matchesTrack(entry.track) })
            }
        }
        let missing = optimisticAddedTracks
            .map(\.track)
            .filter { opt in !serverTracks.contains(where: { $0.matchesTrack(opt) }) }
        guard !missing.isEmpty else { return serverTracks }
        return missing + serverTracks
    }

    private func pruneTracksMatchingAlbum(name: String, artist: String) {
        let targetName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let targetArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !targetName.isEmpty else { return }
        let matchesTrackAlbum: (TrackInfo) -> Bool = { track in
            guard track.album.caseInsensitiveCompare(targetName) == .orderedSame else { return false }
            if targetArtist.isEmpty || track.artist.isEmpty { return true }
            return track.artist.caseInsensitiveCompare(targetArtist) == .orderedSame
                || track.artist.localizedCaseInsensitiveContains(targetArtist)
                || targetArtist.localizedCaseInsensitiveContains(track.artist)
        }
        optimisticAddedTracks.removeAll { matchesTrackAlbum($0.track) }
        songs.removeAll(where: matchesTrackAlbum)
        recentTracks.removeAll(where: matchesTrackAlbum)
        if var current = playerStatus.track, matchesTrackAlbum(current) {
            current.inLibrary = false
            current.isLocal = false
            playerStatus.track = current
        }
        for key in playlistTracksByKey.keys {
            guard var list = playlistTracksByKey[key] else { continue }
            var changed = false
            for idx in list.indices where matchesTrackAlbum(list[idx]) {
                list[idx].inLibrary = false
                list[idx].isLocal = false
                changed = true
            }
            if changed {
                playlistTracksByKey[key] = list
            }
        }
    }

    private func pruneItemsMatchingArtist(_ rawArtist: String) {
        let trimmed = rawArtist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let matchesArtistName: (String) -> Bool = { candidate in
            candidate.caseInsensitiveCompare(trimmed) == .orderedSame
        }
        artists.removeAll { matchesArtistName($0.name) }
        albums.removeAll { matchesArtistName($0.artist) }
        recentAlbums.removeAll { matchesArtistName($0.artist) }
        optimisticAddedTracks.removeAll { matchesArtistName($0.track.artist) }
        songs.removeAll { matchesArtistName($0.artist) }
        recentTracks.removeAll { matchesArtistName($0.artist) }
        if var current = playerStatus.track, matchesArtistName(current.artist) {
            current.inLibrary = false
            current.isLocal = false
            playerStatus.track = current
        }
        for key in playlistTracksByKey.keys {
            guard var list = playlistTracksByKey[key] else { continue }
            var changed = false
            for idx in list.indices where matchesArtistName(list[idx].artist) {
                list[idx].inLibrary = false
                list[idx].isLocal = false
                changed = true
            }
            if changed {
                playlistTracksByKey[key] = list
            }
        }
    }

    private func applyLibraryChangeBroadcast(_ change: LibraryChangeEvent) {
        guard change.status?.lowercased() != "error" else { return }
        switch change.type.lowercased() {
        case "track":
            let stub = TrackInfo(
                id: change.id ?? "",
                name: change.name ?? "",
                artist: change.artist ?? "",
                album: change.album ?? "",
                catalogId: change.catalogId ?? change.id
            )
            if !stub.name.isEmpty || !stub.id.isEmpty {
                removeOptimisticAddedTrack(stub, pruneCollections: true)
            }
        case "album":
            let albumName = change.name ?? change.album ?? ""
            let albumArtist = change.artist ?? ""
            let albumId = change.id ?? ""
            let matchesAlbum: (AlbumInfo) -> Bool = { item in
                (!albumId.isEmpty && item.id == albumId)
                    || (!albumName.isEmpty
                        && item.name.caseInsensitiveCompare(albumName) == .orderedSame
                        && (albumArtist.isEmpty || item.artist.caseInsensitiveCompare(albumArtist) == .orderedSame))
            }
            albums.removeAll(where: matchesAlbum)
            recentAlbums.removeAll(where: matchesAlbum)
            pruneTracksMatchingAlbum(name: albumName, artist: albumArtist)
        case "artist":
            let artistName = change.artist ?? change.name ?? ""
            pruneItemsMatchingArtist(artistName)
        case "playlist":
            let targetIds = Set([change.id, change.catalogId].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
            let targetNames = [change.name, change.localName].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            playlists.removeAll { pl in
                if let pid = pl.id, targetIds.contains(pid) { return true }
                if let cid = pl.catalogId, targetIds.contains(cid) { return true }
                return targetNames.contains { pl.name.caseInsensitiveCompare($0) == .orderedSame }
            }
        default:
            break
        }
    }

    public func addToLibrary(_ track: TrackInfo) async {
        var params: [String: AnyCodable] = [
            "id": .string(track.catalogId ?? track.id),
            "name": .string(track.name),
            "artist": .string(track.artist),
            "album": .string(track.album)
        ]
        if let numId = track.numericId, numId > 0 {
            params["track_id"] = .int(numId)
        }
        if let url = track.url, !url.isEmpty {
            params["url"] = .string(url)
        }

        let wasAlreadyInSongs = songs.contains { $0.matchesTrack(track) }
        recordOptimisticAddedTrack(track)

        guard let transport = activeTransport else { return }
        do {
            let env = try await transport.request(action: "add_to_library", params: params, timeout: .seconds(12))
            if let ack = try? env.decode(LibraryMutationAck.self), ack.isError {
                removeOptimisticAddedTrack(track, pruneCollections: !wasAlreadyInSongs)
                toastMessage = ack.message ?? AMRLocalization.string(
                    "library.add_failed",
                    en: "Failed to add to library",
                    ru: "Не удалось добавить в медиатеку"
                )
                return
            }
            toastMessage = AMRLocalization.format("library.added_track", en: "Added “%@” to Library", ru: "«%@» добавлено в медиатеку", track.name)
            await refreshLibrarySections(force: true)
        } catch {
            removeOptimisticAddedTrack(track, pruneCollections: !wasAlreadyInSongs)
            toastMessage = AMRLocalization.string(
                "library.add_failed",
                en: "Failed to add to library",
                ru: "Не удалось добавить в медиатеку"
            )
        }
    }

    public func removeFromLibrary(_ track: TrackInfo) async {
        guard let transport = activeTransport else { return }
        var params: [String: AnyCodable] = [
            "type": .string("track"),
            "id": .string(track.catalogId ?? track.id),
            "name": .string(track.name),
            "artist": .string(track.artist),
            "album": .string(track.album)
        ]
        if let numId = track.numericId, numId > 0 {
            params["track_id"] = .int(numId)
        }
        do {
            let env = try await transport.request(action: "remove_from_library", params: params, timeout: .seconds(12))
            if let ack = try? env.decode(LibraryMutationAck.self), ack.isError || ack.deletedCount == 0 {
                toastMessage = ack.message ?? AMRLocalization.string(
                    "library.remove_failed",
                    en: "Could not remove from Library",
                    ru: "Не удалось удалить из медиатеки"
                )
                return
            }
            removeOptimisticAddedTrack(track, pruneCollections: true)
            toastMessage = AMRLocalization.format("library.removed_track", en: "Removed “%@” from Library", ru: "«%@» удалено из медиатеки", track.name)
            await refreshLibrarySections(force: true)
        } catch {
            toastMessage = error.localizedDescription
        }
    }

    public func addAlbumToLibrary(_ album: AlbumInfo, tracks: [TrackInfo]? = nil) async {
        guard let transport = activeTransport else { return }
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
        do {
            let env = try await transport.request(action: "add_playlist_to_library", params: params, timeout: .seconds(15))
            if let ack = try? env.decode(LibraryMutationAck.self), ack.isError {
                toastMessage = ack.message ?? AMRLocalization.string(
                    "library.add_failed",
                    en: "Failed to add to library",
                    ru: "Не удалось добавить в медиатеку"
                )
                return
            }
            toastMessage = AMRLocalization.format("library.added_album", en: "Added album “%@” to Library", ru: "Альбом «%@» добавлен в медиатеку", album.name)
            await refreshLibrarySections(force: true)
        } catch {
            toastMessage = error.localizedDescription
        }
    }

    public func removeAlbumFromLibrary(_ album: AlbumInfo) async {
        guard let transport = activeTransport else { return }
        do {
            let env = try await transport.request(
                action: "remove_from_library",
                params: [
                    "type": .string("album"),
                    "id": .string(album.id),
                    "album_id": .string(album.id),
                    "name": .string(album.name),
                    "artist": .string(album.artist)
                ],
                timeout: .seconds(15)
            )
            if let ack = try? env.decode(LibraryMutationAck.self), ack.isError || ack.deletedCount == 0 {
                toastMessage = ack.message ?? AMRLocalization.string(
                    "library.remove_failed",
                    en: "Could not remove from Library",
                    ru: "Не удалось удалить из медиатеки"
                )
                return
            }
            let matchesAlbum: (AlbumInfo) -> Bool = { item in
                (!album.id.isEmpty && item.id == album.id)
                    || (item.name.caseInsensitiveCompare(album.name) == .orderedSame
                        && item.artist.caseInsensitiveCompare(album.artist) == .orderedSame)
            }
            albums.removeAll(where: matchesAlbum)
            recentAlbums.removeAll(where: matchesAlbum)
            pruneTracksMatchingAlbum(name: album.name, artist: album.artist)
            toastMessage = AMRLocalization.format("library.removed_album", en: "Removed album “%@”", ru: "Альбом «%@» удалён из медиатеки", album.name)
            await refreshLibrarySections(force: true)
        } catch {
            toastMessage = error.localizedDescription
        }
    }

    public func addCatalogPlaylistToLibrary(_ playlist: PlaylistInfo, tracks: [TrackInfo]? = nil) async {
        guard let transport = activeTransport else { return }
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
            params["track_count"] = .int(tracks.count)
        } else if playlist.trackCount > 0 {
            params["track_count"] = .int(playlist.trackCount)
        }
        do {
            let env = try await transport.request(action: "add_playlist_to_library", params: params, timeout: .seconds(15))
            if let ack = try? env.decode(LibraryMutationAck.self), ack.isError {
                toastMessage = ack.message ?? AMRLocalization.string(
                    "library.add_failed",
                    en: "Failed to add to library",
                    ru: "Не удалось добавить в медиатеку"
                )
                return
            }
            toastMessage = AMRLocalization.format("library.added_playlist", en: "Added playlist “%@”", ru: "Плейлист «%@» добавлен", playlist.name)
            await refreshPlaylists(force: true)
        } catch {
            toastMessage = error.localizedDescription
        }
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
        guard let transport = activeTransport else { return }
        var params: [String: AnyCodable] = [
            "type": .string("playlist"),
            "name": .string(playlist.name)
        ]
        if let resolvedId = (playlist.catalogId?.isEmpty == false ? playlist.catalogId : nil) ?? playlist.id, !resolvedId.isEmpty {
            params["id"] = .string(resolvedId)
            params["playlist_id"] = .string(resolvedId)
        }
        if let cid = playlist.catalogId, !cid.isEmpty {
            params["catalog_id"] = .string(cid)
        }
        do {
            let env = try await transport.request(action: "remove_from_library", params: params, timeout: .seconds(15))
            if let ack = try? env.decode(LibraryMutationAck.self), ack.isError {
                toastMessage = ack.message ?? AMRLocalization.string(
                    "library.remove_failed",
                    en: "Could not remove from Library",
                    ru: "Не удалось удалить из медиатеки"
                )
                return
            }
            playlists.removeAll { $0.stableId == playlist.stableId || $0.name.caseInsensitiveCompare(playlist.name) == .orderedSame }
            toastMessage = AMRLocalization.format("library.removed_playlist", en: "Removed playlist “%@”", ru: "Плейлист «%@» удалён", playlist.name)
            await refreshPlaylists(force: true)
        } catch {
            toastMessage = error.localizedDescription
        }
    }

    public func removeArtistFromLibrary(artist: String, id: String? = nil) async {
        let trimmed = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let transport = activeTransport else { return }
        var params: [String: AnyCodable] = [
            "type": .string("artist"),
            "artist": .string(trimmed),
            "name": .string(trimmed)
        ]
        if let id, !id.isEmpty {
            params["id"] = .string(id)
        }
        do {
            let env = try await transport.request(action: "remove_from_library", params: params, timeout: .seconds(15))
            if let ack = try? env.decode(LibraryMutationAck.self), ack.isError || ack.deletedCount == 0 {
                toastMessage = ack.message ?? AMRLocalization.string(
                    "library.remove_failed",
                    en: "Could not remove from Library",
                    ru: "Не удалось удалить из медиатеки"
                )
                return
            }
            pruneItemsMatchingArtist(trimmed)
            toastMessage = AMRLocalization.format("library.removed_artist", en: "Removed artist “%@” from Library", ru: "Артист «%@» удалён из медиатеки", trimmed)
            await refreshLibrarySections(force: true)
        } catch {
            toastMessage = error.localizedDescription
        }
    }

    public func isTrackInLibrary(_ track: TrackInfo) -> Bool {
        if track.isLikelyInLibrary { return true }
        let now = Date()
        if optimisticAddedTracks.contains(where: { now.timeIntervalSince($0.addedAt) <= Self.optimisticAddedTrackTTL && $0.track.matchesTrack(track) }) {
            return true
        }
        if songs.contains(where: { $0.matchesTrack(track) }) {
            return true
        }
        return recentTracks.contains(where: { $0.matchesTrack(track) })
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
        let targetId = playlist.id?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return playlists.contains {
            $0.name.caseInsensitiveCompare(playlist.name) == .orderedSame
                || (!targetId.isEmpty && $0.id == targetId)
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
        let result = try env.decode(AICurateResult.self)
        if result.status == "error" || result.status == "disabled" {
            let errMsg = result.message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !errMsg.isEmpty {
                bannerError = errMsg
                throw AMRTransportError.serverError(action: "ai_curate", message: errMsg)
            }
        }
        if autoPlay && !result.songs.isEmpty {
            if !isDemoMode {
                let qName = result.title.isEmpty ? prompt : result.title
                await playSearchResults(
                    tracks: result.songs,
                    startIndex: 0,
                    queueName: qName,
                    curatorPrompt: prompt
                )
            }
        }
        return result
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
        let result = try env.decode(SonicBridgeResult.self)
        if result.status == "error" || result.status == "disabled" {
            let errMsg = result.message?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !errMsg.isEmpty {
                bannerError = errMsg
                throw AMRTransportError.serverError(action: "build_sonic_bridge", message: errMsg)
            }
        }
        if autoPlay && !result.songs.isEmpty {
            if !isDemoMode {
                let qName = result.title.isEmpty ? "\(from) → \(to)" : result.title
                await playSearchResults(
                    tracks: result.songs,
                    startIndex: 0,
                    queueName: qName
                )
            }
        }
        return result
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
        let previewIdx = (effectiveStart >= 0 && tracks.indices.contains(effectiveStart)) ? effectiveStart : 0
        let first = tracks[previewIdx]
        beginOptimisticPlaybackPending(
            id: first.id,
            title: first.name,
            subtitle: first.artist,
            album: first.album,
            artworkUrl: first.artworkUrl,
            duration: first.duration,
            isRadio: false
        )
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
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !tracks.isEmpty, let transport = activeTransport else { return }
        var params: [String: AnyCodable] = [
            "name": .string(trimmed),
            "tracks": .array(tracks.map(Self.trackPayload)),
            "track_count": .int(tracks.count)
        ]
        if let firstArt = tracks.first(where: { !$0.resolvedArtworkPath.isEmpty })?.resolvedArtworkPath {
            params["artwork"] = .string(firstArt)
        }
        do {
            let env = try await transport.request(action: "add_playlist_to_library", params: params, timeout: .seconds(15))
            if let ack = try? env.decode(LibraryMutationAck.self), ack.isError {
                toastMessage = ack.message ?? AMRLocalization.string(
                    "library.add_failed",
                    en: "Failed to add to library",
                    ru: "Не удалось добавить в медиатеку"
                )
                return
            }
            toastMessage = AMRLocalization.format("library.added_playlist", en: "Added playlist “%@”", ru: "Плейлист «%@» добавлен", trimmed)
            await refreshPlaylists(force: true)
        } catch {
            toastMessage = error.localizedDescription
        }
    }

    // MARK: - Sleep Timer Engine (Countdown, End-of-Track, End-of-Album, 30s Fade-Out & Amp Auto-Standby)

    public func startSleepTimer(minutes: Int) {
        let clampedMinutes = max(1, min(240, minutes))
        sleepTimerTask?.cancel()
        sleepTimerPreFadeVolume = nil
        let endDate = Date().addingTimeInterval(TimeInterval(clampedMinutes * 60))
        sleepTimerMode = .countdown(endDate: endDate, originalMinutes: clampedMinutes)
        sleepTimerRemainingSec = clampedMinutes * 60
        toastMessage = AMRLocalization.format("sleep.started_min", en: "Sleep timer set for %d min", ru: "Таймер сна: %d мин", clampedMinutes)
        sleepTimerTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                guard case .countdown(let targetEnd, _) = self.sleepTimerMode else { return }
                let remaining = Int(ceil(targetEnd.timeIntervalSinceNow))
                if remaining <= 0 {
                    self.sleepTimerRemainingSec = 0
                    await self.finishSleepTimerPlayback()
                    return
                }
                self.sleepTimerRemainingSec = remaining
                if self.sleepTimerFadeOutEnabled && remaining <= 30 && self.playerStatus.isPlaying && self.playerStatus.isVolumeControlAvailable {
                    if self.sleepTimerPreFadeVolume == nil {
                        self.sleepTimerPreFadeVolume = self.playerStatus.effectiveVolume
                    }
                    if let baseVol = self.sleepTimerPreFadeVolume, baseVol > 0 {
                        let fraction = Double(remaining) / 30.0
                        let targetVol = max(0, Int((Double(baseVol) * fraction).rounded()))
                        if targetVol != self.playerStatus.effectiveVolume {
                            await self.setVolume(Double(targetVol))
                        }
                    }
                }
            }
        }
    }

    public func startSleepTimerEndOfTrack() async {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerPreFadeVolume = nil
        sleepTimerRemainingSec = nil
        sleepTimerMode = .endOfTrack
        if !stopAfterCurrent {
            await toggleStopAfterCurrent(true)
        }
        toastMessage = AMRLocalization.string("sleep.started_track", en: "Sleep timer: End of Track", ru: "Таймер сна: после текущего трека")
    }

    public func startSleepTimerEndOfAlbum() {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        sleepTimerPreFadeVolume = nil
        sleepTimerRemainingSec = nil
        let albumSig = Self.sleepAlbumSignature(for: playerStatus.track)
        sleepTimerMode = .endOfAlbum(albumSignature: albumSig)
        toastMessage = AMRLocalization.string("sleep.started_album", en: "Sleep timer: End of Album", ru: "Таймер сна: после текущего альбома")
    }

    public func cancelSleepTimer() {
        let wasEndOfTrack = (sleepTimerMode == .endOfTrack)
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        if let restoreVol = sleepTimerPreFadeVolume {
            sleepTimerPreFadeVolume = nil
            Task { await setVolume(Double(restoreVol)) }
        }
        sleepTimerMode = .off
        sleepTimerRemainingSec = nil
        if wasEndOfTrack && stopAfterCurrent {
            Task { await toggleStopAfterCurrent(false) }
        }
    }

    private static func sleepAlbumSignature(for track: TrackInfo?) -> String {
        let album = (track?.album ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let artist = (track?.artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return "\(album)|\(artist)"
    }

    private func evaluateSleepTimerOnStatusUpdate(previousStatus: PlayerStatus, currentStatus: PlayerStatus, didTrackChange: Bool) {
        switch sleepTimerMode {
        case .off, .countdown:
            return
        case .endOfTrack:
            if previousStatus.isPlaying && !currentStatus.isPlaying && currentStatus.playerState.lowercased() == "stopped" {
                Task { @MainActor [weak self] in
                    await self?.finishSleepTimerPlayback(alreadyStopped: true)
                }
            }
        case .endOfAlbum(let targetAlbumSig):
            let currentSig = Self.sleepAlbumSignature(for: currentStatus.track)
            if didTrackChange && !targetAlbumSig.isEmpty && !currentSig.isEmpty && currentSig != targetAlbumSig && currentStatus.isPlaying {
                Task { @MainActor [weak self] in
                    await self?.finishSleepTimerPlayback(alreadyStopped: false)
                }
            } else if previousStatus.isPlaying && !currentStatus.isPlaying && currentStatus.playerState.lowercased() == "stopped" {
                Task { @MainActor [weak self] in
                    await self?.finishSleepTimerPlayback(alreadyStopped: true)
                }
            }
        }
    }

    private func finishSleepTimerPlayback(alreadyStopped: Bool = false) async {
        sleepTimerTask?.cancel()
        sleepTimerTask = nil
        let restoreVol = sleepTimerPreFadeVolume
        sleepTimerPreFadeVolume = nil
        let shouldStandbyAmp = sleepTimerAmpStandbyEnabled
        sleepTimerMode = .off
        sleepTimerRemainingSec = nil

        if !alreadyStopped && playerStatus.isPlaying {
            await pause()
        }
        if let restoreVol, playerStatus.isVolumeControlAvailable {
            try? await Task.sleep(for: .milliseconds(350))
            await setVolume(Double(restoreVol))
        }
        if shouldStandbyAmp && playerStatus.isExternalAmpActive && playerStatus.ampConnected == true && playerStatus.ampPoweredOn != false {
            try? await Task.sleep(for: .milliseconds(250))
            await toggleAmpPower(on: false)
        }
        toastMessage = AMRLocalization.string("sleep.finished", en: "Sleep timer finished", ru: "Таймер сна завершён")
    }

    /// Toggles pinned state of an AI Curator prompt on the Mac server.
    public func togglePinAIPrompt(_ item: AIPromptItem) async {
        guard let transport = activeTransport else { return }
        guard isDemoMode || (deviceAuth?.allowLibraryModification ?? true) else { return }
        let params: [String: AnyCodable] = [
            "prompt": .string(item.prompt),
            "label": .string(item.label),
            "label_ru": .string(item.labelRU ?? item.label),
            "prompt_ru": .string(item.promptRU ?? item.prompt),
            "label_en": .string(item.labelEN ?? item.label),
            "prompt_en": .string(item.promptEN ?? item.prompt)
        ]
        do {
            let env = try await transport.request(action: "toggle_ai_pin_prompt", params: params)
            if let updated = try? env.decode(AICuratorSettings.self),
               (!updated.suggestions.isEmpty || !updated.pinned.isEmpty) {
                self.aiCuratorSettings = updated
                return
            }
        } catch {
            bannerError = error.localizedDescription
            return
        }
        // Fallback when server returned minimal `{status: "ok"}` ack without full settings body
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
        guard isSceneForeground else {
            motionCheckTask = nil
            currentMotionArtworkURL = nil
            currentMotionArtworkHeaders = [:]
            lastMotionCheckKey = ""
            return
        }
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
        guard isSceneForeground else {
            currentMotionArtworkURL = nil
            currentMotionArtworkHeaders = [:]
            lastMotionCheckKey = ""
            return
        }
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
              !isAICuratorEnabled,
              (deviceAuth?.allowLibraryModification ?? true),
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
        await sendBestEffort(action: "queue_add", params: ["tracks": .array(payload)])
        toastMessage = AMRLocalization.plural(
            tracks.count,
            enOne: "Added %d track to end of queue",
            enOther: "Added %d tracks to end of queue",
            ruOne: "В конец очереди добавлен %d трек",
            ruFew: "В конец очереди добавлено %d трека",
            ruMany: "В конец очереди добавлено %d треков"
        )
        if let qEnv = try? await activeTransport?.request(action: "get_queue"),
           let q = try? qEnv.decode(PlaybackQueueInfo.self) {
            self.queue = q
        }
    }

    public func deselectDLNARenderer() async {
        guard let transport = activeTransport else { return }
        syncDSPStateForNetworkTransition(wasDlnaActive: true, isNowDlnaActive: false)
        do {
            _ = try await transport.request(action: "deselect_dlna_renderer")
            if let devEnv = try? await transport.request(action: "get_audio_devices"),
               let devices = try? devEnv.decode(AudioDevicesResponse.self) {
                applyFullAudioDevicesSnapshot(devices)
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
        guard isDemoMode || (deviceAuth?.allowLibraryModification ?? true) else { return }
        let previousConfig = tvLibraryConfig
        tvLibraryConfig = config
        let albumDicts: [AnyCodable] = config.selectedAlbums.map { item in
            var dict: [String: AnyCodable] = [
                "key": .string(item.key),
                "name": .string(item.name),
                "artist": .string(item.artist)
            ]
            if !item.id.isEmpty {
                dict["id"] = .string(item.id)
            }
            return .dictionary(dict)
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
            tvLibraryConfig = previousConfig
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

    // MARK: - Remote Server Software Update (GitHub Releases Headless OTA)

    private func applyHydratedServerInfo(_ info: ServerInfoResponse) {
        self.serverInfo = info
        if !isDemoMode, var host = activeHostProfile, host.serverVersion != info.version, !info.version.isEmpty {
            host.serverVersion = info.version
            self.activeHostProfile = host
            Task { [weak self] in
                guard let self else { return }
                let updated = await self.hostProfileStore.upsert(host)
                self.savedProfiles = await self.hostProfileStore.loadProfiles()
                try? await self.identityStore.saveHostProfilesBackup(self.savedProfiles, lastActiveHostId: updated.id)
            }
        }
        if softwareUpdateStatus == nil && info.updateAvailable {
            let latest = (info.latestVersion?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                ? info.latestVersion!
                : info.version
            self.softwareUpdateStatus = ServerSoftwareUpdateStatus(
                currentVersion: info.version,
                latestVersion: latest,
                phase: .updateAvailable,
                updateAvailable: true
            )
        }
        if isServerRestartingForUpdate && !info.updateAvailable {
            let prev = preRestartServerVersion
            endServerUpdateRestartGraceWindow()
            if prev == nil || info.version != prev {
                toastMessage = AMRLocalization.format(
                    "sw_update.toast.completed",
                    en: "AMR Server updated to v%@",
                    ru: "Сервер AMR обновлён до v%@",
                    info.version
                )
            }
        }
    }

    private func beginServerUpdateRestartGraceWindow(
        fromVersion: String,
        duration: Duration = .seconds(45)
    ) {
        if preRestartServerVersion == nil {
            preRestartServerVersion = fromVersion
        }
        isServerRestartingForUpdate = true
        serverUpdateRestartGraceTask?.cancel()
        serverUpdateRestartGraceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled, let self else { return }
            self.endServerUpdateRestartGraceWindow()
        }
    }

    private func endServerUpdateRestartGraceWindow() {
        serverUpdateRestartGraceTask?.cancel()
        serverUpdateRestartGraceTask = nil
        isServerRestartingForUpdate = false
        preRestartServerVersion = nil
    }

    private func applySoftwareUpdateStatus(
        _ incoming: ServerSoftwareUpdateStatus,
        isManualCheck: Bool,
        isLivePush: Bool
    ) {
        let prevAvailable = hasAvailableServerUpdate

        if incoming.phase == .installing || incoming.phase == .restarting {
            beginServerUpdateRestartGraceWindow(fromVersion: incoming.currentVersion)
        } else if isServerRestartingForUpdate && !incoming.phase.isInstallingOrRestarting {
            let prevVer = preRestartServerVersion
            endServerUpdateRestartGraceWindow()
            if incoming.phase != .error && (!incoming.updateAvailable || (prevVer != nil && incoming.currentVersion != prevVer)) {
                toastMessage = AMRLocalization.format(
                    "sw_update.toast.completed",
                    en: "AMR Server updated to v%@",
                    ru: "Сервер AMR обновлён до v%@",
                    incoming.currentVersion
                )
            }
        }

        self.softwareUpdateStatus = incoming
        if var info = self.serverInfo {
            info.version = incoming.currentVersion
            info.updateAvailable = incoming.updateAvailable
            info.latestVersion = incoming.latestVersion
            self.serverInfo = info
        }
        if !isDemoMode, var host = activeHostProfile, host.serverVersion != incoming.currentVersion, !incoming.currentVersion.isEmpty {
            host.serverVersion = incoming.currentVersion
            self.activeHostProfile = host
        }

        if isManualCheck {
            if incoming.phase == .upToDate && !incoming.updateAvailable {
                toastMessage = AMRLocalization.string(
                    "sw_update.toast.up_to_date",
                    en: "AMR is up to date",
                    ru: "Установлена актуальная версия AMR"
                )
            } else if incoming.updateAvailable {
                lastNotifiedServerUpdateVersion = incoming.latestVersion
                toastMessage = AMRLocalization.format(
                    "sw_update.toast.available",
                    en: "New version available: AMR v%@",
                    ru: "Доступна новая версия: AMR v%@",
                    incoming.latestVersion
                )
            } else if incoming.phase == .error, let err = incoming.localizedErrorMessage, !err.isEmpty {
                toastMessage = err
            }
        } else if isLivePush
            && hasCompletedInitialSoftwareUpdateHydration
            && !prevAvailable
            && incoming.updateAvailable
            && lastNotifiedServerUpdateVersion != incoming.latestVersion {
            lastNotifiedServerUpdateVersion = incoming.latestVersion
            toastMessage = AMRLocalization.format(
                "sw_update.toast.available",
                en: "New version available: AMR v%@",
                ru: "Доступна новая версия: AMR v%@",
                incoming.latestVersion
            )
        } else if !isLivePush && incoming.updateAvailable {
            lastNotifiedServerUpdateVersion = incoming.latestVersion
        }
    }

    public func refreshSoftwareUpdateStatus() async {
        guard let transport = activeTransport else { return }
        if let env = try? await transport.request(action: "get_software_update_status", params: [:], timeout: .seconds(5)),
           let decoded = try? env.decode(ServerSoftwareUpdateStatus.self) {
            applySoftwareUpdateStatus(decoded, isManualCheck: false, isLivePush: false)
        }
    }

    public func checkForServerUpdates() async {
        guard let transport = activeTransport else { return }
        let curVer = effectiveServerVersion
        var optimistic = softwareUpdateStatus ?? ServerSoftwareUpdateStatus(currentVersion: curVer, latestVersion: curVer)
        optimistic.phase = .checking
        optimistic.isBusy = true
        optimistic.error = nil
        softwareUpdateStatus = optimistic

        do {
            let env = try await transport.request(action: "check_for_updates", params: [:], timeout: .seconds(20))
            let decoded = try env.decode(ServerSoftwareUpdateStatus.self)
            applySoftwareUpdateStatus(decoded, isManualCheck: true, isLivePush: false)
        } catch {
            var failed = softwareUpdateStatus ?? optimistic
            failed.isBusy = false
            if failed.updateAvailable {
                failed.phase = .updateAvailable
            } else {
                failed.phase = .error
                failed.error = error.localizedDescription
            }
            softwareUpdateStatus = failed
            toastMessage = error.localizedDescription
        }
    }

    public func installServerUpdate() async {
        guard !isDemoMode, let transport = activeTransport else { return }
        guard (deviceAuth?.allowLibraryModification ?? true) && (deviceAuth?.allowDACSelection ?? true) else {
            toastMessage = AMRLocalization.string(
                "sw_update.reason.readonly_device",
                en: "Remote update is disabled for this device (requires library & DAC permissions)",
                ru: "Удалённое обновление недоступно для этого устройства (нужны права библиотеки и ЦАП)"
            )
            return
        }

        let curVer = effectiveServerVersion
        let latestVer = softwareUpdateStatus?.latestVersion ?? curVer
        toastMessage = AMRLocalization.string(
            "sw_update.toast.starting",
            en: "Starting AMR server update…",
            ru: "Запуск обновления сервера AMR…"
        )

        var optimistic = softwareUpdateStatus ?? ServerSoftwareUpdateStatus(
            currentVersion: curVer,
            latestVersion: latestVer,
            phase: .downloading,
            updateAvailable: true
        )
        optimistic.phase = .downloading
        optimistic.isBusy = true
        optimistic.progress = max(optimistic.progress, 0.01)
        optimistic.error = nil
        softwareUpdateStatus = optimistic
        beginServerUpdateRestartGraceWindow(fromVersion: curVer, duration: .seconds(185))

        do {
            let env = try await transport.request(
                action: "install_software_update",
                params: [:],
                timeout: .seconds(180)
            )
            let decoded = try env.decode(ServerSoftwareUpdateStatus.self)
            applySoftwareUpdateStatus(decoded, isManualCheck: false, isLivePush: false)
        } catch let AMRTransportError.serverError(_, message) {
            endServerUpdateRestartGraceWindow()
            var failed = softwareUpdateStatus ?? optimistic
            failed.isBusy = false
            failed.phase = .error
            failed.error = message
            failed.progress = 0.0
            softwareUpdateStatus = failed
            toastMessage = ServerSoftwareUpdateStatus(error: message).localizedErrorMessage ?? message
        } catch {
            // When the Mac server completes verification and swaps `.app`, the server process terminates
            // mid-RPC (`transportClosed` / socket reset). Treat transport closure during active update
            // as the expected server restart transition rather than an error!
            if isServerRestartingForUpdate {
                var restarting = softwareUpdateStatus ?? optimistic
                restarting.phase = .restarting
                restarting.progress = 1.0
                restarting.isBusy = true
                restarting.error = nil
                softwareUpdateStatus = restarting
                beginReconnectGraceWindow(duration: .seconds(45))
            } else {
                var failed = softwareUpdateStatus ?? optimistic
                failed.isBusy = false
                failed.phase = .error
                failed.error = error.localizedDescription
                softwareUpdateStatus = failed
                toastMessage = error.localizedDescription
            }
        }
    }

    public func playMyPersonalStation(awaitAck: Bool = false) async {
        let card = ExploreHeroCard(
            index: 0,
            title: AMRLocalization.string("plaque.personal_title", en: "My Station", ru: "Моя станция"),
            subtitle: "Apple Music",
            tag: "RADIO STATION",
            id: "station_personal",
            type: "station",
            artwork: "/assets/stations/personal.png"
        )
        if awaitAck, let transport = activeTransport {
            let cardTitle = card.name.isEmpty ? card.title : card.name
            let params: [String: AnyCodable] = [
                "index": .int(card.index),
                "name": .string(cardTitle),
                "artist": .string(card.subtitle),
                "id": .string(card.id),
                "type": .string(card.type)
            ]
            _ = try? await transport.request(action: "play_hero_card", params: params, timeout: .seconds(6))
        } else {
            await playHeroCard(card)
        }
    }

    public func toggleLateNightDRCQuick(awaitAck: Bool = false) async {
        // On cold background widget wake, `lateNightDRC` may not be hydrated yet — fetch current state first so we can toggle OFF as well as ON!
        if lateNightDRC == nil, let transport = activeTransport,
           let env = try? await transport.request(action: "get_late_night_drc_settings", params: [:], timeout: .seconds(3)),
           let drc = try? env.decode(LateNightDRCState.self) {
            self.lateNightDRC = drc
        }
        let isCurrentlyOn = (lateNightDRC?.enabled == true) || (playerStatus.lateNightDrcEnabled == true)
        let nextMode = isCurrentlyOn ? "off" : "gentle"
        if awaitAck, let transport = activeTransport {
            if let env = try? await transport.request(action: "set_late_night_drc", params: ["mode": .string(nextMode)], timeout: .seconds(4)),
               let updated = try? env.decode(LateNightDRCState.self) {
                self.lateNightDRC = updated
            }
        } else {
            await setLateNightDRCMode(nextMode)
        }
    }

    private func sendTransportMediaFastPath(
        endpoint: String,
        params: [String: AnyCodable] = [:],
        wsAction: String? = nil
    ) async {
        let resolvedWSAction = wsAction ?? endpoint
        if isDemoMode {
            await sendBestEffort(action: resolvedWSAction, params: params)
            return
        }

        // When an external TCP amplifier is in Standby or actively warming up, prefer WebSocket for Play/Pause
        // so `AMRMac` `TransportActions` runs `ensurePoweredOnBeforePlayback()` and `cancelPendingWarmupWait()`.
        let requiresAmpLifecycleWS = playerStatus.isExternalAmpActive
            && (playerStatus.ampPoweredOn == false || playerStatus.isAmpWarmingUp)
            && (endpoint == "play" || endpoint == "pause" || endpoint == "play_pause")

        if let transport = activeTransport {
            let ready = await transport.isImmediatelyReadyForCommands
            if ready || requiresAmpLifecycleWS {
                do {
                    try await transport.send(action: resolvedWSAction, params: params)
                    return
                } catch {
                    // Fall through to instant HTTP `/api/media` fast-path + socket heal
                }
            }
        }

        await loadPersistedHostAndIdentityIfNeeded()
        wakeTransportNonBlocking()

        if let host = activeHostProfile {
            let secret = try? await identityStore.resolveDeviceSecret(for: host)
            let devId = deviceId
            if (try? await AMRHTTPClient.shared.postMediaCommand(
                profile: host,
                endpoint: endpoint,
                params: params,
                deviceId: devId,
                deviceSecret: secret
            )) != nil {
                if endpoint != "set_volume" {
                    let isSkip = (endpoint == "next" || endpoint == "previous")
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .milliseconds(isSkip ? 260 : 240))
                        guard let self, !self.isDemoMode,
                              let currentHost = self.activeHostProfile,
                              currentHost.id == host.id else { return }
                        if let fresh = try? await AMRHTTPClient.shared.fetchPlayerStatus(
                            profile: currentHost,
                            deviceId: devId,
                            deviceSecret: secret
                        ) {
                            guard !self.isDemoMode, self.activeHostProfile?.id == host.id else { return }
                            self.applyPlayerStatus(fresh, trackChanged: isSkip)
                        }
                    }
                }
                return
            }
        }

        await sendBestEffort(action: resolvedWSAction, params: params)
    }

    private func sendBestEffort(action: String, params: [String: AnyCodable] = [:]) async {
        guard let transport = activeTransport else { return }
        do {
            try await transport.send(action: action, params: params)
        } catch {
            if canDisplayConnectedShell, deviceAuth?.removed != true {
                wakeTransportNonBlocking()
            } else {
                bannerError = error.localizedDescription
            }
        }
    }
}
