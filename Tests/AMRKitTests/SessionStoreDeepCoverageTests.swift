import CoreGraphics
import Foundation
import Network
import Testing
@testable import AMRKit

// MARK: - Flexible Scriptable Transport for AMRSessionStore Deep Testing

private actor ScriptableSessionTransport: AMRTransportProtocol {
    nonisolated let isDemo: Bool = false
    nonisolated let events: AsyncStream<AMRIncomingEvent>
    private let continuation: AsyncStream<AMRIncomingEvent>.Continuation

    private var profile: HostProfile?
    private var readyFlag: Bool = true
    private var shouldFailSend: Bool = false
    private(set) var recordedActions: [String] = []
    private var customResponses: [String: Data] = [:]
    private var failActions: Set<String> = []
    private var transportClosedActions: Set<String> = []

    init(ready: Bool = true) {
        self.readyFlag = ready
        var cont: AsyncStream<AMRIncomingEvent>.Continuation!
        self.events = AsyncStream<AMRIncomingEvent> { c in cont = c }
        self.continuation = cont
    }

    var activeProfile: HostProfile? { profile }
    var isImmediatelyReadyForCommands: Bool { readyFlag }

    func setReady(_ ready: Bool) { readyFlag = ready }
    func setFailSend(_ fail: Bool) { shouldFailSend = fail }
    func setResponse(_ json: String, for action: String) {
        customResponses[action] = Data(json.utf8)
    }
    func clearCustomResponses() { customResponses.removeAll() }
    func setFailAction(_ action: String) { failActions.insert(action) }
    func clearFailAction(_ action: String) { failActions.remove(action) }
    func clearAllFailActions() {
        failActions.removeAll()
        transportClosedActions.removeAll()
        shouldFailSend = false
    }
    func setTransportClosedAction(_ action: String) { transportClosedActions.insert(action) }

    func emit(_ event: AMRIncomingEvent) {
        continuation.yield(event)
    }

    func connect(to profile: HostProfile, registration: AMRClientRegistrationInfo) async {
        self.profile = profile
        let auth = ClientDeviceAuth(
            deviceId: registration.deviceId,
            shortId: "SCR001",
            deviceName: registration.deviceName,
            deviceType: registration.deviceType,
            authorized: true,
            lockScreenControls: registration.lockScreenControls,
            allowDACSelection: true,
            allowDSPPresetSelection: true,
            allowRoomMeasurement: true,
            allowLateNightMode: true,
            allowLibraryModification: true,
            deviceSecret: registration.deviceSecret ?? "scripted-secret"
        )
        continuation.yield(.deviceAuthUpdated(auth))
        continuation.yield(.connectionStateChanged(.connected(profile)))
    }

    func disconnect() async {
        profile = nil
        continuation.yield(.connectionStateChanged(.disconnected))
    }

    func reconnectNow() async {
        if let profile {
            continuation.yield(.connectionStateChanged(.connected(profile)))
        }
    }

    func ensureHealthyConnectionOnWake() async {
        recordedActions.append("wake_probe")
    }

    func updateRegistration(_ registration: AMRClientRegistrationInfo) async {
        recordedActions.append("update_registration")
    }

    func send(action: String, params: [String: AnyCodable]) async throws {
        recordedActions.append(action)
        if shouldFailSend || failActions.contains(action) {
            throw AMRTransportError.transportClosed("simulated send error")
        }
    }

    func request(action: String, params: [String: AnyCodable], timeout: Duration) async throws -> AMRRPCEnvelope {
        recordedActions.append(action)
        if transportClosedActions.contains(action) {
            throw AMRTransportError.transportClosed("server restarting")
        }
        if failActions.contains(action) {
            throw AMRTransportError.serverError(action: action, message: "simulated rpc error")
        }
        if let data = customResponses[action] {
            return AMRRPCEnvelope(action: action, status: "ok", dataJSON: data)
        }
        switch action {
        case "get_server_info":
            return AMRRPCEnvelope(
                action: action,
                status: "ok",
                dataJSON: Data(#"{"version":"3.1.0","latest_version":"3.2.0","update_available":true,"ai_curator_enabled":true,"is_apple_silicon":true,"platform":"macOS"}"#.utf8)
            )
        case "get_developer_token":
            return AMRRPCEnvelope(action: action, status: "ok", dataJSON: Data(#"{"token":"dev-tok-123"}"#.utf8))
        case "prepare_apple_auth_redirect":
            return AMRRPCEnvelope(action: action, status: "ok", dataJSON: Data(#"{"invite_token":"inv-apple-123"}"#.utf8))
        case "get_spectral_rta":
            return AMRRPCEnvelope(
                action: action,
                status: "ok",
                dataJSON: Data(#"{"rta_bands":[0.1,0.2,0.3,0.4,0.5,0.6,0.7,0.8],"momentary_lufs":-12.4,"short_term_lufs":-13.1,"integrated_lufs":-14.0,"true_peak_dbtp":-0.8,"isp_clip_count":0,"phase_correlation":0.92,"stereo_width_percent":85.0,"channel_balance_db":0.1,"tt_dr_score":12}"#.utf8)
            )
        case "get_status", "status":
            return AMRRPCEnvelope(
                action: action,
                status: "ok",
                dataJSON: Data(#"{"player_state":"playing","position":42,"duration":240,"volume":35,"shuffle":false,"repeat":"off","playlist":"Jazz","is_radio":false,"audio_quality":"Hi-Res Lossless (ALAC 24-bit/192kHz)","is_music_app_running":true,"is_ducked":false,"lock_volume_100":true}"#.utf8)
            )
        case "check_for_updates", "get_software_update_status":
            return AMRRPCEnvelope(
                action: action,
                status: "ok",
                dataJSON: Data(#"{"current_version":"3.1.0","latest_version":"3.1.0","phase":"up_to_date","update_available":false}"#.utf8)
            )
        default:
            return AMRRPCEnvelope(action: action, status: "ok", dataJSON: Data("{}".utf8))
        }
    }

    func fetchHTTPData(pathAndQuery: String) async throws -> Data {
        recordedActions.append("http_get:\(pathAndQuery)")
        return Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A])
    }

    func postHTTPData(
        pathAndQuery: String,
        contentType: String,
        additionalHeaders: [String: String],
        body: Data
    ) async throws -> Data {
        recordedActions.append("http_post:\(pathAndQuery)")
        return Data(#"{"enabled":true,"active_profile_id":"p1","profiles":[{"id":"p1","name":"Uploaded","eq_bands":[]}]}"#.utf8)
    }

    func resolveAuthenticatedEndpoint(pathOrURL: String) async -> (url: URL, headers: [String: String])? {
        guard let profile, let base = profile.httpBaseURL else { return nil }
        let path = pathOrURL.hasPrefix("/") ? pathOrURL : "/\(pathOrURL)"
        guard let url = URL(string: base.absoluteString + path) else { return nil }
        return (url, ["X-AMR-Device-ID": "scr-1"])
    }
}

// MARK: - Minimal Loopback HTTP Fast-Path Server for Background Intents

private final class FastPathLoopbackServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "amr.test.fastpath.http")
    private let listener: NWListener
    private let lock = NSLock()
    private var endpointsHit: [String] = []

    init() throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: .any)
        self.listener = try NWListener(using: params)
    }

    func hits() -> [String] { lock.withLock { endpointsHit } }

    func start() async throws -> Int {
        final class ResumeOnce: @unchecked Sendable {
            private let lock = NSLock()
            private var done = false
            func take() -> Bool {
                lock.withLock {
                    if done { return false }
                    done = true
                    return true
                }
            }
        }
        return try await withCheckedThrowingContinuation { cont in
            let once = ResumeOnce()
            listener.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    guard once.take() else { return }
                    cont.resume(returning: Int(self?.listener.port?.rawValue ?? 0))
                case .failed(let err):
                    guard once.take() else { return }
                    cont.resume(throwing: err)
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] conn in
                self?.handle(conn)
            }
            listener.start(queue: queue)
        }
    }

    func stop() { listener.cancel() }

    private func handle(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 32_768) { [weak self] data, _, _, _ in
            guard let self else { conn.cancel(); return }
            let raw = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let firstLine = raw.components(separatedBy: "\r\n").first ?? ""
            let path = firstLine.components(separatedBy: " ").dropFirst().first ?? "/"
            self.lock.withLock { self.endpointsHit.append(path) }

            let body: Data
            if path.hasPrefix("/api/status") {
                body = Data(#"{"player_state":"playing","position":15,"duration":210,"volume":32,"shuffle":false,"repeat":"off","playlist":"FastPath","is_radio":false,"audio_quality":"Lossless","is_music_app_running":true,"is_ducked":false,"lock_volume_100":true,"track":{"id":"fp-1","name":"Fast Track","artist":"Fast Artist","album":"Fast Album","duration":210,"has_artwork":false,"artwork_url":"","favorited":true}}"#.utf8)
            } else {
                body = Data(#"{"status":"ok"}"#.utf8)
            }
            let head = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            var resp = Data(head.utf8)
            resp.append(body)
            conn.send(content: resp, completion: .contentProcessed { _ in conn.cancel() })
        }
    }
}

// MARK: - AMRSessionStore Deep Coverage Suite

@Suite("AMRSessionStore Deep Coverage")
struct SessionStoreDeepCoverageTests {

    @MainActor
    private func makeStore(transportFactory: AMRSessionStore.TransportFactory? = nil) -> AMRSessionStore {
        let tempCache = FileManager.default.temporaryDirectory
            .appendingPathComponent("AMRDeepStore-\(UUID().uuidString)", isDirectory: true)
        return AMRSessionStore(
            deviceName: "Studio iPhone",
            deviceType: .mobile,
            identityStore: .inMemory(),
            hostProfileStore: .inMemory(),
            libraryCacheStore: LibraryCacheStore(baseDirectoryURL: tempCache),
            transportFactory: transportFactory ?? { _ in DemoAMRTransport() }
        )
    }

    @Test("AMRSessionStore exercises full playback, queue, library, AI, DSP, Room EQ, WLED & settings command surface in Demo Mode")
    @MainActor
    func sessionStoreDemoFullCommandSurface() async throws {
        let store = makeStore()
        await store.startDemoMode()
        try await Task.sleep(for: .milliseconds(150))

        // Playback & scrubbing
        store.requestNowPlayingPresentation()
        #expect(store.playerPresentationRequestToken == 1)
        await store.pause()
        await store.play()
        await store.togglePlayPause()
        await store.nextTrack()
        await store.previousTrack()
        store.beginScrub()
        store.updateScrub(to: 45)
        await store.commitScrub(to: 45)
        store.beginScrub()
        store.cancelScrub()

        // Volume, Live Volume Throttle, Step Volume, Mute, Amp Power, Reconnect, Shuffle, Repeat, Favorite
        await store.setVolume(30)
        store.setVolumeLive(34)
        store.setVolumeLive(38)
        try await Task.sleep(for: .milliseconds(100))
        await store.stepVolume(by: 2)
        await store.stepVolume(by: -1)
        await store.toggleMute()
        await store.toggleAmpPower(on: false)
        await store.toggleAmpPower(on: true)
        await store.reconnectAmp()
        await store.toggleShuffle()
        await store.cycleRepeat()
        await store.cycleRepeat()
        await store.toggleFavorite(awaitAck: true)

        // Queue operations
        let extraTrack = TrackInfo(id: "extra-1", name: "Extra Song", artist: "Extra Artist", album: "Extra Album", duration: 195)
        let extraTrack2 = TrackInfo(id: "extra-2", name: "Extra Song 2", artist: "Extra Artist", album: "Extra Album", duration: 205)
        await store.playNextInQueue(extraTrack)
        await store.addTrackToQueue(extraTrack2)
        await store.addTracksToQueue([extraTrack, extraTrack2], title: "Batch")
        await store.appendTracksToQueue([extraTrack])
        _ = store.isCurrentTrack(extraTrack)
        _ = store.upcomingQueueIndex(for: extraTrack)
        await store.playQueueIndex(0)
        await store.playHistoryIndex(0)
        await store.removeQueueIndex(0)
        await store.saveQueueToPlaylist(name: "Saved Queue Mix", tracks: [extraTrack])
        await store.refreshQueueSnapshot()
        await store.clearQueue()

        // Playback sources: playlist, album, station, hero, recommendations (all 4 types), track, search results, track window, personal station
        if let firstPl = store.playlists.first {
            let plTracks = try await store.fetchPlaylistTracks(firstPl)
            #expect(store.cachedPlaylistTracks(for: firstPl) != nil)
            await store.playPlaylist(firstPl, tracks: plTracks, trackIndex: 1, shuffle: false)
            #expect(store.isPlaylistInLibrary(firstPl) == true)
        }
        if let firstAlb = store.albums.first {
            await store.playAlbum(firstAlb, tracks: [extraTrack], trackIndex: 1, shuffle: false, source: "library")
            #expect(store.isAlbumInLibrary(firstAlb) == true)
        }
        if let firstSt = store.stations.first {
            await store.playStation(firstSt)
        }
        let heroCard = ExploreHeroCard(index: 0, title: "Hero Album", name: "Blue Note Tokyo Sessions", subtitle: "Kenji Sato Trio", id: "demo-album-1", type: "album")
        await store.playHeroCard(heroCard)
        let heroStation = ExploreHeroCard(index: 1, title: "My Station", subtitle: "Radio", id: "st-personal", type: "station")
        await store.playHeroCard(heroStation)
        let heroPlaylist = ExploreHeroCard(index: 2, title: "Ref Mix", name: "Audiophile Reference 24/192", subtitle: "AMR", id: "pl-1", type: "playlist")
        await store.playHeroCard(heroPlaylist)

        for rec in [
            RecommendationResource(id: "r1", type: "playlists", name: "Audiophile Reference 24/192", subtitle: "AMR"),
            RecommendationResource(id: "r2", type: "albums", name: "Blue Note Tokyo Sessions", subtitle: "Kenji Sato Trio"),
            RecommendationResource(id: "r3", type: "stations", name: "Jazz Radio"),
            RecommendationResource(id: "r4", type: "songs", name: "Midnight in Kyoto", subtitle: "Kenji Sato Trio")
        ] {
            await store.playRecommendation(rec)
        }

        await store.playTrack(extraTrack)
        await store.playSearchResults(tracks: [extraTrack, extraTrack2], startIndex: 0, shuffle: false, queueName: "Search Q", query: "extra", curatorPrompt: "jazz")
        await store.playTrackWindow(tracks: [extraTrack, extraTrack2], at: 1, shuffle: false, queueName: "Lib Window")
        await store.playMyPersonalStation(awaitAck: true)

        // Library CRUD, Radio & Metadata
        await store.addToLibrary(extraTrack)
        _ = store.isTrackInLibrary(extraTrack)
        await store.removeFromLibrary(extraTrack)
        let newAlb = AlbumInfo(id: "new-alb", name: "Test Album", artist: "Test Artist")
        await store.addAlbumToLibrary(newAlb, tracks: [extraTrack])
        await store.removeAlbumFromLibrary(newAlb)
        let newPl = PlaylistInfo(name: "Test Cat Playlist", trackCount: 1, id: "cat-pl-1")
        await store.addCatalogPlaylistToLibrary(newPl, tracks: [extraTrack])
        await store.removePlaylistFromLibrary(newPl)
        await store.removeArtistFromLibrary(artist: "Test Artist", id: "ar-1")
        await store.savePlaylistToLibrary(name: "Custom Mix", tracks: [extraTrack])
        await store.createRadioFromTrack(extraTrack)
        await store.createRadioFromArtist("Kenji Sato Trio", id: "ar-kenji")
        _ = try? await store.fetchAlbumDetail(forTrack: extraTrack, source: "catalog")
        _ = try? await store.fetchLibraryArtistDetail(artist: "Kenji Sato Trio")
        await store.refreshExploreFeed()
        await store.fetchCatalogCharts()

        // AI Curator & Sonic Bridge
        let aiRes = try await store.curateAI(prompt: "Warm acoustic jazz", autoPlay: true, requestId: 101)
        #expect(!aiRes.songs.isEmpty)
        let bridgeRes = try await store.buildSonicBridge(from: "Miles Davis", to: "Daft Punk", steps: 8, autoPlay: true, requestId: 102)
        #expect(!bridgeRes.title.isEmpty)
        let pinItem = AIPromptItem(label: "Evening Jazz", prompt: "Evening Jazz", isPinned: false)
        await store.togglePinAIPrompt(pinItem)
        await store.togglePinAIPrompt(AIPromptItem(label: "Evening Jazz", prompt: "Evening Jazz", isPinned: true))
        await store.refreshAIPrompts()

        // Audio Devices, DSP, Room EQ, Mastering, DRC, WLED, DLNA/DMR, Ducking, TV Config, Cloud Sync, QR, Booklet, Device Settings, Software Update
        if let sdmDev = store.audioDevices?.devices.first(where: \.isSDMLink) {
            await store.selectAudioDevice(sdmDev)
            try await Task.sleep(for: .milliseconds(50))
            #expect(store.isActiveOutputSDMLink == true)
        }
        await store.deselectDLNARenderer()
        if let firstPreset = store.dspSettings?.presets.first {
            await store.selectDSPPreset(firstPreset)
        }
        await store.toggleRoomCorrection(true)
        await store.selectRoomProfile(id: "demo-room-1")
        await store.startRoomTestSignal(duration: 5.0)
        await store.stopRoomTestSignal()
        let submitted = await store.submitRoomMeasurement(name: "Desk", bandsDB: Array(repeating: 0.0, count: 31), memsCompensation: true)
        #expect(submitted == true)
        let uploaded = await store.uploadRoomMeasurementAudioFile(data: Data([1, 2, 3, 4]), filename: "sweep.wav", profileName: "Sweep")
        #expect(uploaded == true)
        await store.renameRoomProfile(id: "demo-room-1", newName: "Studio Desk")
        await store.deleteRoomProfile(id: "demo-room-1")

        await store.toggleLateNightDRC(true)
        await store.toggleLateNightDRCQuick(awaitAck: true)
        await store.setMasteringDeclipMode("auto")
        await store.setMasteringDeesserMode("gentle")
        await store.setLockVolume100(true)
        await store.setDACMutingGuard(true)
        await store.setDLNADiscovery(true)
        await store.setLocalDMR(false)
        await store.updateWLEDSettings(enabled: true, ip: "192.168.1.94", mode: "prism", ledCount: 120, brightness: 200, defaultTVMode: true, idleAutoOffSeconds: 300)
        await store.setVoiceDucking(true, reductionPercent: 80)
        await store.toggleVoiceDucking()
        await store.updateTVLibraryConfiguration(TVLibraryConfiguration(showMyStation: true, albumsMode: "recent"))
        await store.triggerCloudSyncNow()
        let qr = try await store.requestShareAccessQR()
        #expect(!qr.shareURL.isEmpty)
        let booklet = await store.cachedOrFetchBooklet(albumId: "demo-album-1", album: "Blue Note Tokyo Sessions", artist: "Kenji Sato Trio")
        #expect(booklet?.hasBooklet == true)
        _ = await store.cachedOrFetchBooklet(albumId: "demo-album-1", album: "Blue Note Tokyo Sessions", artist: "Kenji Sato Trio")
        await store.updateDeviceName("Renamed iPhone")
        await store.updateLockScreenControls(false)
        await store.updateLockScreenControls(true)
        await store.updateHardwareVolumeControls(true)
        await store.resetSignalPathTopology()
        await store.refreshSoftwareUpdateStatus()
        await store.checkForServerUpdates()

        await store.exitDemoMode()
    }

    @Test("AMRSessionStore handles all incoming events, connection/auth states, RTA polling, amp offline banner, and Cloud Catalog auth")
    @MainActor
    func sessionStoreLiveEventsAndAuthLifecycle() async throws {
        final class TransportHolder: @unchecked Sendable {
            private let lock = NSLock()
            private var value: ScriptableSessionTransport?
            func set(_ t: ScriptableSessionTransport) { lock.withLock { value = t } }
            func get() -> ScriptableSessionTransport { lock.withLock { value! } }
        }
        let holder = TransportHolder()
        let store = makeStore(transportFactory: { _ in
            let next = ScriptableSessionTransport(ready: true)
            holder.set(next)
            return next
        })

        // connectManual & connect(invite:) & forgetHost
        await store.connectManual(address: "192.168.1.88", port: 8080, name: "Manual Mac")
        try await Task.sleep(for: .milliseconds(100))
        #expect(store.savedProfiles.count == 1)

        let invite = try QRInviteParser.parse("http://192.168.1.89:8080/?invite=tok123")
        await store.connect(invite: invite)
        try await Task.sleep(for: .milliseconds(100))
        #expect(store.savedProfiles.count == 2)
        let transport = holder.get()

        // Emit EVERY event type through `handleIncomingEvent`
        let host = try #require(store.activeHostProfile)
        var status = PlayerStatus(
            playerState: "playing",
            position: 10,
            duration: 180,
            volume: 30,
            isVolumeLockedTo100: true,
            track: TrackInfo(id: "ev-1", name: "Event Song", artist: "Event Artist", album: "Event Album", duration: 180, artworkUrl: "/api/artwork?id=ev1"),
            ampVolumeControlEnabled: true,
            ampBrandName: "Rotel",
            ampVolume: 30,
            ampMaxVolume: 80,
            ampConnected: false,
            ampReconnecting: true,
            ampReconnectAttempt: 1,
            ampLastError: "Connection refused"
        )
        await transport.emit(.statusUpdated(status))
        await transport.emit(.trackChanged(status))
        await transport.emit(.queueUpdated(PlaybackQueueInfo(playlist: "Jazz", currentIndex: 0, totalTracks: 1, revision: 5, upcomingTracks: [], tracks: [status.track!], historyTracks: [])))
        await transport.emit(.libraryUpdated)
        await transport.emit(.playlistsUpdated)
        await transport.emit(.playlistsLoaded([PlaylistInfo(name: "P1", trackCount: 2, id: "p1")]))
        await transport.emit(.playlistTracksLoaded(PlaylistTracksResponse(playlist: "P1", id: "p1", tracks: [status.track!])))
        await transport.emit(.albumsLoaded([AlbumInfo(id: "a1", name: "A1", artist: "Art")]))
        await transport.emit(.dspSettingsUpdated(DSPSettingsState(mode: "passthrough")))
        await transport.emit(.dspPresetChanged(DSPSettingsState(mode: "sdm_dop", dsdRate: 256)))
        await transport.emit(.roomAcousticUpdated(RoomAcousticState(enabled: true, activeProfileId: "r1")))
        await transport.emit(.lateNightDRCUpdated(LateNightDRCState(mode: "gentle", enabled: true)))
        await transport.emit(.masteringRestorationUpdated(MasteringRestorationState(enabled: true, declipMode: "auto", declipEnabled: true)))
        await transport.emit(.wledUpdated(WLEDSettings(enabled: true, mode: "vu_center")))
        await transport.emit(.audioDevicesUpdated(AudioDevicesResponse(devices: [])))
        await transport.emit(.signalPathTopologyUpdated(SignalPathTopologyConfig(deviceUid: "u1", deviceName: "DAC", ampRole: .preamp)))
        await transport.emit(.aiCuratorUpdated(AICuratorSettings(enabled: true)))
        await transport.emit(.artworkPaletteUpdated(ArtworkPalette(ambientRGB: [[220, 40, 60], [40, 120, 220], [50, 200, 110], [180, 90, 40]])))
        await transport.emit(.spectralRTA(Array(repeating: 0.5, count: 32)))
        await transport.emit(.spectralAnalysis(SpectralAnalysisInfo(isEnabled: true, verdict: "authentic", ttDrScore: 13)))
        await transport.emit(.cloudSyncUpdated(CloudSyncStatus(enabled: true, status: "synced")))
        await transport.emit(.accountStatusUpdated(AccountHealthStatus(status: "synchronized", macAppleId: "a@b.com", isSubscriptionActive: true, isTokenValid: true, isAccountsMatched: true)))
        await transport.emit(.userTokenStatusUpdated(UserTokenStatus(hasUserToken: true, storefront: "us")))
        await transport.emit(.tvLibraryConfigUpdated(TVLibraryConfiguration()))
        await transport.emit(.shareAccessQRUpdated(ShareAccessQRPayload(shareURL: "http://192.168.1.89:8080/?invite=z", baseURL: "http://192.168.1.89:8080", inviteToken: "z", lanIP: "192.168.1.89", port: 8080)))
        await transport.emit(.searchResults(SearchResponse(songs: [], albums: [], artists: [], playlists: [], requestId: 1)))
        await transport.emit(.aiCurateResult(AICurateResult(prompt: "p", title: "t")))
        await transport.emit(.sonicBridgeResult(SonicBridgeResult(fromQuery: "A", toQuery: "B", title: "B")))
        await transport.emit(.serverToast(title: "AMR", message: "Hello toast"))
        await transport.emit(.stopAfterCurrentUpdated(true))
        await transport.emit(.ampVolumeUpdated(volume: 36, muted: false))
        await transport.emit(.ampPowerUpdated(poweredOn: false))
        await transport.emit(.normalizationPolicyUpdated(soundCheckEnabled: true, lowVolSmartNormEnabled: false))
        await transport.emit(.operationCancelled(action: "play"))
        await transport.emit(.serverError(action: "play", message: "Transient warning"))
        await transport.emit(.unknown(event: "future", rawJSON: Data("{}".utf8)))

        // Partial `audio_devices_changed` preserves existing DLNA/SDM-Link device & DSD512->passthrough reset on leaving DLNA
        let sdmDev = AudioOutputDevice(id: 9, uid: "dlna:nanopi", name: "NanoPi", type: "dlna", isSDMLink: true, isNetwork: true)
        let localDev = AudioOutputDevice(id: 1, uid: "coreaudio:mac", name: "Mac DAC", isDefault: true)
        await transport.emit(.dspSettingsUpdated(DSPSettingsState(
            activePresetId: "builtin_dsd512_upnp_naa",
            configuredPresetId: "builtin_dsd512_upnp_naa",
            mode: "sdm_dop",
            configuredMode: "sdm_dop",
            dsdRate: 512,
            isRunning: true,
            isDlnaActive: true,
            isUpnpNativeDsd: true,
            isSdmLink: true
        )))
        await transport.emit(.audioDevicesUpdated(AudioDevicesResponse(devices: [localDev, sdmDev], currentDevice: sdmDev)))
        try await Task.sleep(for: .milliseconds(40))
        // Partial CoreAudio-only broadcast (`currentDevice == nil`) must NOT wipe `sdmDev`
        await transport.emit(.audioDevicesUpdated(AudioDevicesResponse(devices: [localDev], currentDevice: nil)))
        try await Task.sleep(for: .milliseconds(40))
        // Switching back to local DAC resets DSD512 -> passthrough
        await store.selectAudioDevice(localDev)
        #expect(store.dspSettings?.mode == "passthrough")
        #expect(store.dspSettings?.activePresetId == "builtin_passthrough")

        // Transient mid-switch `stopped + track: nil` within < 2.5s after track switch is suppressed
        let freshPlaying = PlayerStatus(
            playerState: "playing",
            position: 0.4,
            duration: 200,
            volume: 30,
            track: TrackInfo(id: "grid-1", name: "Grid Switch Track", artist: "Artist", album: "Album", duration: 200)
        )
        await transport.emit(.trackChanged(freshPlaying))
        await transport.emit(.statusUpdated(PlayerStatus(playerState: "stopped", position: 0, duration: 0, volume: 30, track: nil)))
        try await Task.sleep(for: .milliseconds(40))
        #expect(store.playerStatus.isPlaying == true)
        #expect(store.playerStatus.track?.name == "Grid Switch Track")

        // Software update phase transitions via live push
        for phase in [
            ServerSoftwareUpdateStatus(currentVersion: "3.1.0", latestVersion: "3.2.0", phase: .checking, updateAvailable: false, isBusy: true),
            ServerSoftwareUpdateStatus(currentVersion: "3.1.0", latestVersion: "3.2.0", phase: .downloading, updateAvailable: true, isBusy: true, progress: 0.5),
            ServerSoftwareUpdateStatus(currentVersion: "3.1.0", latestVersion: "3.2.0", phase: .verifying, updateAvailable: true, isBusy: true, progress: 1.0),
            ServerSoftwareUpdateStatus(currentVersion: "3.1.0", latestVersion: "3.2.0", phase: .error, updateAvailable: true, isBusy: false, error: "Download failed"),
            ServerSoftwareUpdateStatus(currentVersion: "3.1.0", latestVersion: "3.1.0", phase: .upToDate, updateAvailable: false, isBusy: false)
        ] {
            await transport.emit(.softwareUpdateStatusUpdated(phase))
        }

        // Amp reconnect clears offline banner
        status.ampConnected = true
        await transport.emit(.statusUpdated(status))
        try await Task.sleep(for: .milliseconds(100))
        #expect(store.isAmpOfflineBannerVisible == false)

        // RTA consumer polling start + stop + raw artwork + local Vision palette extraction
        let rtaId = UUID()
        store.setRTAConsumerActive(id: rtaId, active: true)
        try await Task.sleep(for: .milliseconds(160))
        store.setRTAConsumerActive(id: rtaId, active: false)

        _ = await store.resolveRawArtworkData(for: "/api/artwork?id=ev1")
        let cs = CGColorSpaceCreateDeviceRGB()
        var px = [UInt8](repeating: 180, count: 16 * 16 * 4)
        let cg = CGContext(data: &px, width: 16, height: 16, bitsPerComponent: 8, bytesPerRow: 16 * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!.makeImage()!
        await store.extractLocalVisionPaletteIfNeeded(from: cg, artworkPath: "/api/artwork?id=local-cg")

        // Cloud Catalog auth RPCs
        let devToken = try await store.fetchAppleMusicDeveloperToken()
        #expect(devToken == "dev-tok-123")
        let authURL = try await store.prepareCloudCatalogAuthRedirectURL()
        #expect(authURL.absoluteString.contains("invite=inv-apple-123"))
        try await store.submitCloudCatalogUserToken("user-tok-xyz")
        try await store.signOutCloudCatalog()
        await store.refreshCloudCatalogAuth(force: true)

        // Scene phase transitions & connection state branches
        store.setSceneForeground(false)
        store.setSceneForeground(true)
        await store.handleScenePhaseActive()
        await store.reconnectNow()

        await transport.emit(.connectionStateChanged(.connecting(host)))
        await transport.emit(.connectionStateChanged(.authenticating(host)))
        await transport.emit(.connectionStateChanged(.awaitingApproval(host, auth: ClientDeviceAuth(deviceId: "d", shortId: "S", deviceName: "N", deviceType: .mobile, authorized: false))))
        await transport.emit(.connectionStateChanged(.failed(host, message: "Offline")))
        try await Task.sleep(for: .milliseconds(60))

        // Forget host & disconnect cleanly
        if let toForget = store.savedProfiles.first {
            await store.forgetHost(toForget)
        }
        await store.disconnectAndReturnToWelcome()
        #expect(store.shouldShowWelcome == true)
    }

    @Test("AMRSessionStore non-demo HTTP /api/media fast-path executes all 7 background intents and transport controls")
    @MainActor
    func sessionStoreBackgroundFastPathLoopback() async throws {
        let httpServer = try FastPathLoopbackServer()
        let port = try await httpServer.start()
        defer { httpServer.stop() }

        // Transport reports `isImmediatelyReadyForCommands == false` so every command takes the real HTTP /api/media fast-path!
        let transport = ScriptableSessionTransport(ready: false)
        let store = makeStore(transportFactory: { _ in transport })
        let host = HostProfile(id: "fp-host", displayName: "FastPath Mac", host: "127.0.0.1", port: port, serverVersion: "3.1.0")
        await store.connect(to: host, inviteToken: nil)
        try await Task.sleep(for: .milliseconds(100))

        await store.ensureReadyForBackgroundIntent()

        for cmd: AMRPlaybackIntentCommand in [
            .playPause,
            .nextTrack,
            .previousTrack,
            .toggleFavorite,
            .playPersonalStation,
            .toggleLateNightDRC,
            .toggleVoiceDucking
        ] {
            await store.executeBackgroundIntentCommand(cmd)
        }

        // Also test non-demo transport controls via fast-path
        await store.play()
        await store.pause()
        await store.togglePlayPause()
        await store.setVolume(44)
        await store.stepVolume(by: 1)
        await store.toggleMute()
        try await Task.sleep(for: .milliseconds(350))

        let hits = httpServer.hits()
        #expect(hits.contains("/api/media"))
        #expect(hits.contains("/api/status"))
    }

    @Test("AMRSessionStore covers scene-wake fallbacks, persisted backup restore, OTA install/restart lifecycle, watchdog/transient-stop recovery, and error rollbacks")
    @MainActor
    func sessionStoreEdgeCasesRecoveryAndErrors() async throws {
        // 1. Persisted identity & Keychain backup restoration via `loadPersistedHostAndIdentityIfNeeded`
        let sharedIdentity = KeychainIdentityStore.inMemory()
        try await sharedIdentity.setCustomDeviceName("Restored iPhone")
        let backedUpProfile = HostProfile(id: "bk-1", displayName: "Backup Mac", host: "192.168.1.77", port: 8080, serverVersion: "3.1.0")
        try await sharedIdentity.saveHostProfilesBackup([backedUpProfile], lastActiveHostId: backedUpProfile.id)
        try await sharedIdentity.setDeviceSecret("bk-secret", for: backedUpProfile)

        let restoredStore = AMRSessionStore(
            deviceName: "Initial",
            deviceType: .mobile,
            identityStore: sharedIdentity,
            hostProfileStore: .inMemory(),
            libraryCacheStore: LibraryCacheStore(baseDirectoryURL: FileManager.default.temporaryDirectory.appendingPathComponent("AMRRestore-\(UUID().uuidString)", isDirectory: true))
        )
        // Invoking background intent triggers `loadPersistedHostAndIdentityIfNeeded()`
        await restoredStore.executeBackgroundIntentCommand(.playPause)
        #expect(restoredStore.savedProfiles.count == 1)
        #expect(restoredStore.activeHostProfile?.id == "bk-1")
        #expect(restoredStore.deviceName == "Restored iPhone")

        // 2. Demo mode background intents + handleScenePhaseActive in demo mode
        await restoredStore.startDemoMode()
        await restoredStore.handleScenePhaseActive()
        for cmd: AMRPlaybackIntentCommand in [
            .playPause, .nextTrack, .previousTrack, .toggleFavorite,
            .playPersonalStation, .toggleLateNightDRC, .toggleVoiceDucking
        ] {
            await restoredStore.executeBackgroundIntentCommand(cmd)
        }
        await restoredStore.exitDemoMode()

        // 3. Real loopback HTTP + ScriptableSessionTransport for scene-wake, OTA update, watchdog, transient-stop, RTA & error rollbacks
        let httpServer = try FastPathLoopbackServer()
        let port = try await httpServer.start()
        defer { httpServer.stop() }

        let transport = ScriptableSessionTransport(ready: true)
        let store = makeStore(transportFactory: { _ in transport })
        let host = HostProfile(id: "edge-host", displayName: "Edge Mac", host: "127.0.0.1", port: port, serverVersion: "3.0.9")
        await store.connect(to: host, inviteToken: nil)
        try await Task.sleep(for: .milliseconds(100))

        // handleScenePhaseActive: (a) ready WS ok, (b) ready WS error -> HTTP fallback, (c) awaitingApproval ok & error
        await store.handleScenePhaseActive()
        await transport.setFailAction("get_status")
        await store.handleScenePhaseActive()
        await transport.clearFailAction("get_status")

        let pendingAuth = ClientDeviceAuth(deviceId: "d1", shortId: "S1", deviceName: "iPhone", deviceType: .mobile, authorized: false)
        await transport.emit(.connectionStateChanged(.awaitingApproval(host, auth: pendingAuth)))
        try await Task.sleep(for: .milliseconds(40))
        await store.handleScenePhaseActive()
        await transport.setFailAction("get_device_status")
        await store.handleScenePhaseActive()
        await transport.clearFailAction("get_device_status")

        // Back to connected + authorized
        await transport.emit(.connectionStateChanged(.connected(host)))
        try await Task.sleep(for: .milliseconds(40))

        // Compact RTA telemetry + raw array RTA packet via RTA consumer polling
        let rtaId = UUID()
        store.setRTAConsumerActive(id: rtaId, active: true)
        try await Task.sleep(for: .milliseconds(160))
        await transport.setResponse("[0.2, 0.4, 0.6, 0.8, 0.5, 0.3, 0.2, 0.1]", for: "get_spectral_rta")
        try await Task.sleep(for: .milliseconds(160))
        store.setRTAConsumerActive(id: rtaId, active: false)

        // OTA Software Update: manual checks (.upToDate, .updateAvailable, .error, RPC failure)
        await transport.setResponse(#"{"current_version":"3.1.0","latest_version":"3.1.0","phase":"up_to_date","update_available":false}"#, for: "check_for_updates")
        await store.checkForServerUpdates()
        await transport.setResponse(#"{"current_version":"3.1.0","latest_version":"3.2.0","phase":"update_available","update_available":true}"#, for: "check_for_updates")
        await store.checkForServerUpdates()
        await transport.setResponse(#"{"current_version":"3.1.0","latest_version":"3.1.0","phase":"error","update_available":false,"error":"Rate limit exceeded"}"#, for: "check_for_updates")
        await store.checkForServerUpdates()
        await transport.setFailAction("check_for_updates")
        await store.checkForServerUpdates()
        await transport.clearFailAction("check_for_updates")

        // OTA installServerUpdate:
        // (a) read-only device blocked
        let roAuth = ClientDeviceAuth(deviceId: "d1", shortId: "S1", deviceName: "iPhone", deviceType: .mobile, authorized: true, allowLibraryModification: false)
        await transport.emit(.deviceAuthUpdated(roAuth))
        try await Task.sleep(for: .milliseconds(40))
        await store.installServerUpdate()

        // Restore write + DAC admin permissions
        let rwAuth = ClientDeviceAuth(deviceId: "d1", shortId: "S1", deviceName: "iPhone", deviceType: .mobile, authorized: true, allowDACSelection: true, allowLibraryModification: true)
        await transport.emit(.deviceAuthUpdated(rwAuth))
        try await Task.sleep(for: .milliseconds(40))

        // (b) serverError failure
        await transport.setFailAction("install_software_update")
        await store.installServerUpdate()
        await transport.clearFailAction("install_software_update")

        // (c) transportClosed mid-RPC -> expected .restarting transition, then completed via live push
        await transport.setTransportClosedAction("install_software_update")
        await store.installServerUpdate()
        #expect(store.softwareUpdateStatus?.phase == .restarting)
        await transport.emit(.softwareUpdateStatusUpdated(
            ServerSoftwareUpdateStatus(currentVersion: "3.2.0", latestVersion: "3.2.0", phase: .upToDate, updateAvailable: false, isBusy: false)
        ))
        try await Task.sleep(for: .milliseconds(50))

        // (d) success returning .installing -> simulate disconnect during restart -> reconnect & applyHydratedServerInfo finishes restart grace window
        await transport.clearAllFailActions()
        await transport.setResponse(#"{"current_version":"3.2.0","latest_version":"3.3.0","phase":"installing","update_available":true,"is_busy":true}"#, for: "install_software_update")
        await store.installServerUpdate()
        await transport.emit(.connectionStateChanged(.reconnecting(host, attempt: 1, nextRetryAt: Date().addingTimeInterval(2))))
        try await Task.sleep(for: .milliseconds(40))
        await transport.setResponse(#"{"version":"3.3.0","latest_version":"3.3.0","update_available":false}"#, for: "get_server_info")
        await transport.emit(.connectionStateChanged(.connected(host)))
        try await Task.sleep(for: .milliseconds(160))

        // Auto-sync lockScreenControls when server auth has lockScreenControls == false
        let lsOffAuth = ClientDeviceAuth(deviceId: "d1", shortId: "S1", deviceName: "iPhone", deviceType: .mobile, authorized: true, lockScreenControls: false, allowLibraryModification: true)
        await transport.emit(.deviceAuthUpdated(lsOffAuth))
        try await Task.sleep(for: .milliseconds(60))

        // Removed device auth branch + connection state transition while removed
        let removedAuth = ClientDeviceAuth(deviceId: "d1", shortId: "S1", deviceName: "iPhone", deviceType: .mobile, authorized: false, removed: true)
        await transport.emit(.deviceAuthUpdated(removedAuth))
        await transport.emit(.connectionStateChanged(.reconnecting(host, attempt: 1, nextRetryAt: Date().addingTimeInterval(2))))
        try await Task.sleep(for: .milliseconds(40))
        await transport.emit(.deviceAuthUpdated(rwAuth))
        await transport.emit(.connectionStateChanged(.connected(host)))
        try await Task.sleep(for: .milliseconds(40))

        // Optimistic playback launch (staging -> non-staging -> serverStartedNewStream)
        await store.playStation(StationInfo(id: "st-1", name: "Radio Groove", url: "https://music.apple.com/station/ra.1"))
        let oldTrack = TrackInfo(id: "old-1", name: "Old Track", artist: "A", album: "Al", duration: 200)
        await transport.emit(.statusUpdated(PlayerStatus(playerState: "playing", position: 10, duration: 200, volume: 42, track: oldTrack, isBuffering: true)))
        await transport.emit(.statusUpdated(PlayerStatus(playerState: "playing", position: 11, duration: 200, volume: 42, track: oldTrack, isBuffering: false)))
        await transport.emit(.statusUpdated(PlayerStatus(playerState: "playing", position: 1, duration: 240, volume: 42, track: TrackInfo(id: "st-1", name: "Radio Groove", artist: "DJ", album: "Live", duration: 240))))
        try await Task.sleep(for: .milliseconds(50))

        // Transient stop recovery polls & track boundary watchdog:
        // Emit short track near end (duration 2.0, position 1.85 -> firstWaitMs = 1250ms)
        let shortTrack = TrackInfo(id: "wd-1", name: "Watchdog Track", artist: "Artist", album: "Album", duration: 2.0)
        let playingNearEnd = PlayerStatus(
            playerState: "playing",
            position: 1.85,
            duration: 2.0,
            volume: 45,
            track: shortTrack,
            ampVolumeControlEnabled: true,
            ampBrandName: "Rotel",
            ampVolume: 45,
            ampMaxVolume: 80,
            ampConnected: false,
            ampReconnecting: false,
            ampLastError: "Amp power off"
        )
        await transport.emit(.statusUpdated(playingNearEnd))
        try await Task.sleep(for: .milliseconds(1400))

        // Trigger transient stop recovery (playing -> stopped with empty track -> fires poll at 550ms)
        await transport.setReady(false) // exercise HTTP fallback inside pollFreshServerPlayerStatus
        let transientStopped = PlayerStatus(playerState: "stopped", position: 0, duration: 0, volume: 45, track: nil)
        await transport.emit(.statusUpdated(transientStopped))
        try await Task.sleep(for: .milliseconds(650))
        await transport.setReady(true)

        // Error & rollback paths across store commands
        await transport.emit(.statusUpdated(playingNearEnd))
        await transport.emit(.queueUpdated(PlaybackQueueInfo(
            playlist: "ErrQueue",
            currentIndex: 0,
            totalTracks: 2,
            revision: 1,
            upcomingTracks: [TrackInfo(id: "q2", name: "Q2", artist: "A", album: "Al", duration: 100)],
            tracks: [shortTrack, TrackInfo(id: "q2", name: "Q2", artist: "A", album: "Al", duration: 100)],
            historyTracks: []
        )))
        try await Task.sleep(for: .milliseconds(50))

        // Server Vision palette + on-device Vision fallback palette + TV config selectedAlbums + dev token empty error
        await transport.setResponse(#"{"ambient_rgb":[[220,50,60],[40,120,210],[60,180,100],[180,110,40]]}"#, for: "get_artwork_palette")
        let serverPaletteTrack = TrackInfo(id: "123456", name: "Palette Track", artist: "Art", album: "Alb", duration: 200, artworkUrl: "/api/artwork?id=pal1")
        await transport.emit(.statusUpdated(PlayerStatus(playerState: "playing", position: 5, duration: 200, volume: 65, isVolumeLockedTo100: false, track: serverPaletteTrack)))
        try await Task.sleep(for: .milliseconds(120))

        // On-device fallback palette via inline PNG data URI (when server returns empty palette)
        await transport.setResponse("{}", for: "get_artwork_palette")
        let tinyPNG = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAQAAAAECAIAAAAmkwkpAAAADElEQVR4nGP4z8AAAAMBAQDJ/pLvAAAAAElFTkSuQmCC"
        let fallbackPaletteTrack = TrackInfo(id: "123457", name: "Fallback Palette", artist: "Art", album: "Alb", duration: 200, artworkUrl: tinyPNG)
        await transport.emit(.statusUpdated(PlayerStatus(playerState: "playing", position: 5, duration: 200, volume: 65, isVolumeLockedTo100: false, track: fallbackPaletteTrack)))
        try await Task.sleep(for: .milliseconds(120))

        // Non-amp (Mac system volume unlocked) volume & mute paths
        store.setVolumeLive(72)
        await store.stepVolume(by: -3)
        await store.toggleMute()
        await store.toggleMute()

        // TV library configuration with selected albums
        await store.updateTVLibraryConfiguration(TVLibraryConfiguration(
            showMyStation: true,
            playlistsMode: "selected",
            selectedPlaylistNames: ["Jazz"],
            albumsMode: "selected",
            selectedAlbums: [TVLibraryAlbumSelection(key: "alb-1", id: "101", name: "Kind of Blue", artist: "Miles Davis")]
        ))

        // Empty developer token triggers localized invalidResponse error
        await transport.setResponse(#"{"token":"   "}"#, for: "get_developer_token")
        do {
            _ = try await store.fetchAppleMusicDeveloperToken()
            Issue.record("Expected invalidResponse for blank developer token")
        } catch AMRTransportError.invalidResponse {}

        // Successful AI Curate / CurateFromTrack / Sonic Bridge (non-demo path) + server-returned error status
        await transport.setResponse(#"{"prompt":"Jazz","title":"Late Jazz","songs":[{"id":"ai1","name":"Blue","artist":"Miles","album":"KoB","duration":200}],"albums":[]}"#, for: "ai_curate")
        await transport.setResponse(#"{"prompt":"Seed","title":"Seed Mix","songs":[{"id":"ai2","name":"So What","artist":"Miles","album":"KoB","duration":210}],"albums":[]}"#, for: "ai_curate_from_track")
        await transport.setResponse(#"{"from_query":"Miles","to_query":"Daft","title":"Bridge","songs":[{"id":"ai3","name":"Voyager","artist":"Daft Punk","album":"Discovery","duration":220}],"albums":[]}"#, for: "build_sonic_bridge")
        _ = try? await store.curateAI(prompt: "Jazz", autoPlay: true, requestId: 501)
        _ = try? await store.curateAIFromTrack(serverPaletteTrack, autoPlay: true, requestId: 502)
        _ = try? await store.buildSonicBridge(from: "Miles", to: "Daft", steps: 6, autoPlay: true, requestId: 503)
        await transport.setResponse(#"{"status":"error","message":"AI service disabled","from_query":"A","to_query":"B","title":"","songs":[],"albums":[]}"#, for: "build_sonic_bridge")
        _ = try? await store.buildSonicBridge(from: "A", to: "B", steps: 4, autoPlay: false, requestId: 504)

        // Restore amp status before exercising error & rollback paths
        await transport.emit(.statusUpdated(playingNearEnd))
        try await Task.sleep(for: .milliseconds(50))

        await transport.setFailSend(true)
        for action in [
            "set_volume", "amp_step_volume", "amp_power", "toggle_mute",
            "set_signal_path_topology", "set_stereo_master_enforcement",
            "update_tv_library_config", "rename_device", "set_lock_screen_controls",
            "pin_ai_prompt", "unpin_ai_prompt", "ai_curate", "ai_curate_from_track",
            "ai_sonic_bridge", "get_artist_detail", "play_next", "add_to_queue",
            "move_queue_item", "amp_volume_step", "set_amp_power"
        ] {
            await transport.setFailAction(action)
        }

        store.setVolumeLive(60)
        await store.stepVolume(by: 2)
        await store.toggleMute()
        await store.toggleAmpPower(on: true)
        await store.setStereoMasterEnforcement(true)
        _ = await store.saveSignalPathTopology(SignalPathTopologyConfig(deviceUid: "u1", deviceName: "DAC", ampRole: .preamp))
        await store.updateTVLibraryConfiguration(TVLibraryConfiguration(showMyStation: false))
        await store.updateDeviceName("Bad Rename")
        await store.updateLockScreenControls(false)
        await store.togglePinAIPrompt(AIPromptItem(label: "FailPin", prompt: "FailPin", isPinned: false))
        _ = try? await store.curateAI(prompt: "Fail", autoPlay: false, requestId: 901)
        _ = try? await store.curateAIFromTrack(shortTrack, autoPlay: false, requestId: 902)
        _ = try? await store.buildSonicBridge(from: "A", to: "B", steps: 4, autoPlay: false, requestId: 903)
        _ = try? await store.fetchArtistDetail(id: "art-1", artist: "Miles Davis", source: "apple")
        await store.playTracksNext([shortTrack], title: "Next")
        await store.addTracksToQueue([shortTrack], title: "Later")
        store.commitQueueMoveOptimistically(from: 0, to: 1)
        await store.playStation(StationInfo(id: "st-fail", name: "Fail Station", url: "https://music.apple.com/station/ra.fail"))
        try await Task.sleep(for: .milliseconds(250))

        await store.disconnectAndReturnToWelcome()
    }
}
