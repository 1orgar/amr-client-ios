import AMRKit
import Foundation
import Testing

/// Mock transport recording outgoing RPC actions & params to verify exact `AMRMac` wire contracts.
private actor RecordingTransport: AMRTransportProtocol {
    nonisolated let isDemo: Bool = false
    nonisolated let events: AsyncStream<AMRIncomingEvent>
    private let continuation: AsyncStream<AMRIncomingEvent>.Continuation

    struct RecordedCall: Sendable {
        let action: String
        let params: [String: AnyCodable]
    }

    private(set) var calls: [RecordedCall] = []
    private var mockSoftwareUpdateCheckResponse: ServerSoftwareUpdateStatus?
    private var simulateTransportClosedOnInstall: Bool = false

    func configureSoftwareUpdateMock(
        checkResponse: ServerSoftwareUpdateStatus? = nil,
        closeOnInstall: Bool = false
    ) {
        self.mockSoftwareUpdateCheckResponse = checkResponse
        self.simulateTransportClosedOnInstall = closeOnInstall
    }

    init() {
        var cont: AsyncStream<AMRIncomingEvent>.Continuation!
        self.events = AsyncStream { cont = $0 }
        self.continuation = cont
    }

    var activeProfile: HostProfile? { nil }

    func connect(to profile: HostProfile, registration: AMRClientRegistrationInfo) async {
        let auth = ClientDeviceAuth(
            deviceId: registration.deviceId,
            shortId: "TEST01",
            deviceName: registration.deviceName,
            deviceType: registration.deviceType,
            authorized: true,
            lockScreenControls: true,
            allowDACSelection: true,
            allowDSPPresetSelection: true,
            allowRoomMeasurement: true,
            allowLateNightMode: true,
            allowLibraryModification: true
        )
        continuation.yield(.deviceAuthUpdated(auth))
        continuation.yield(.connectionStateChanged(.connected(profile)))
    }

    func disconnect() async {}
    func reconnectNow() async {}
    func updateRegistration(_ registration: AMRClientRegistrationInfo) async {}

    func emit(_ event: AMRIncomingEvent) {
        continuation.yield(event)
    }

    func clearCalls() {
        calls.removeAll()
    }

    func send(action: String, params: [String: AnyCodable]) async throws {
        calls.append(RecordedCall(action: action, params: params))
    }

    func request(action: String, params: [String: AnyCodable], timeout: Duration) async throws -> AMRRPCEnvelope {
        calls.append(RecordedCall(action: action, params: params))
        if action == "set_shuffle" {
            let en = params["enabled"]?.boolValue ?? false
            return try .encoding(["status": AnyCodable.string("ok"), "shuffle": AnyCodable.bool(en)], action: action)
        }
        if action == "set_repeat" {
            let mode = params["mode"]?.stringValue ?? "off"
            return try .encoding(["status": "ok", "repeat": mode], action: action)
        }
        if action == "get_playlists" {
            let resp = PlaylistsResponse(playlists: [PlaylistInfo(name: "Audiophile Test", id: "pl-test")])
            return try .encoding(resp, action: action)
        }
        if (action == "check_for_updates" || action == "get_software_update_status"),
           let sw = mockSoftwareUpdateCheckResponse {
            return try .encoding(sw, action: action)
        }
        if action == "install_software_update", simulateTransportClosedOnInstall {
            throw AMRTransportError.transportClosed("Server restarting for update")
        }
        return AMRRPCEnvelope(action: action, status: "ok", dataJSON: Data("{}".utf8))
    }

    func fetchHTTPData(pathAndQuery: String) async throws -> Data {
        Data()
    }
}

@MainActor
@Suite("PWA Parity, Protocol Contracts & Room vDSP Analyzer")
struct PWAParityAndDSPTests {
    @Test("Shuffle, Repeat, DSP Preset, Station URL, and Cloud Track send exact AMRMac parameters")
    func protocolWireContractsMatchAMRMac() async throws {
        let recorder = RecordingTransport()
        let tempCache = FileManager.default.temporaryDirectory
            .appendingPathComponent("AMRContractTests-\(UUID().uuidString)", isDirectory: true)
        let store = AMRSessionStore(
            deviceName: "Test iPhone",
            identityStore: .inMemory(),
            hostProfileStore: .inMemory(),
            libraryCacheStore: LibraryCacheStore(baseDirectoryURL: tempCache),
            transportFactory: { _ in recorder }
        )
        await store.connect(to: HostProfile(displayName: "Studio Mac", host: "192.168.1.10", port: 8080))
        try await Task.sleep(for: .milliseconds(40))

        // 1. Shuffle sends explicit `enabled: true`
        #expect(store.playerStatus.shuffle == false)
        await store.toggleShuffle()
        #expect(store.playerStatus.shuffle == true)
        let shuffleCall = try #require(await recorder.calls.last(where: { $0.action == "set_shuffle" }))
        #expect(shuffleCall.params["enabled"]?.boolValue == true)

        // 2. Repeat cycles off -> all -> one -> off and sends explicit `mode` + `req_seq`
        await store.cycleRepeat()
        #expect(store.playerStatus.repeatMode == "all")
        let repeatAllCall = try #require(await recorder.calls.last(where: { $0.action == "set_repeat" }))
        #expect(repeatAllCall.params["mode"]?.stringValue == "all")
        #expect(repeatAllCall.params["req_seq"]?.intValue != nil)

        await store.cycleRepeat()
        #expect(store.playerStatus.repeatMode == "one")

        // 3. DSP preset sends `preset_id` + `id` when device has DSP permission & capable DAC
        await recorder.emit(.deviceAuthUpdated(ClientDeviceAuth(
            deviceId: "rec-1",
            shortId: "REC001",
            deviceName: "Test iPhone",
            deviceType: .mobile,
            authorized: true,
            allowDSPPresetSelection: true
        )))
        await recorder.emit(.dspSettingsUpdated(DSPSettingsState(
            usbDacAvailable: true,
            supportsNosPcm: true,
            supportsDsdDop: true,
            maxDsdRate: 256
        )))
        try await Task.sleep(for: .milliseconds(30))
        let dsdPreset = DSPPresetSummary(id: "builtin_dsd256_sacd", name: "SACD Reference", subtitle: "", mode: "sdm_dop", dsdRate: 256)
        await store.selectDSPPreset(dsdPreset)
        let dspCall = try #require(await recorder.calls.last(where: { $0.action == "select_dsp_preset" }))
        #expect(dspCall.params["preset_id"]?.stringValue == "builtin_dsd256_sacd")
        #expect(dspCall.params["id"]?.stringValue == "builtin_dsd256_sacd")

        // 4. Station playback preserves stream `url` and establishes immediate optimistic Mini-Player feedback
        let station = StationInfo(id: "st-am1", name: "Apple Music 1", url: "https://music.apple.com/station/ra.978194965", isLive: true)
        await store.playStation(station)
        #expect(store.playerStatus.track?.name == "Apple Music 1")
        #expect(store.playerStatus.isRadio == true)
        #expect(store.playerStatus.isBuffering == true)
        #expect(store.playerPresentationRequestToken == 0)
        let stCall = try #require(await recorder.calls.last(where: { $0.action == "play_station" }))
        #expect(stCall.params["url"]?.stringValue == "https://music.apple.com/station/ra.978194965")

        // 5. Single track playback routes via `play_cloud` (not unsupported `play_song`)
        let track = TrackInfo(id: "1440857781", name: "Blue in Green", artist: "Miles Davis", catalogId: "1440857781")
        await store.playTrack(track)
        let trackCall = try #require(await recorder.calls.last(where: { $0.action == "play_cloud" }))
        #expect(trackCall.params["id"]?.stringValue == "1440857781")
        #expect(trackCall.params["name"]?.stringValue == "Blue in Green")

        // 6. Go-to-Album NEVER passes song `catalogId` as `album_id`, and extracts album ID from `/album/<slug>/<albumId>?i=<songId>`
        let songWithoutURL = TrackInfo(
            id: "1780123499",
            name: "Puppets Can't Control You",
            artist: "ONE OK ROCK",
            album: "DETOX",
            catalogId: "1780123499"
        )
        #expect(songWithoutURL.extractedCatalogAlbumId == nil)
        _ = try? await store.fetchAlbumDetail(forTrack: songWithoutURL)
        let albumCallNoURL = try #require(await recorder.calls.last(where: { $0.action == "get_album" }))
        #expect(albumCallNoURL.params["id"] == nil)
        #expect(albumCallNoURL.params["album_id"] == nil)
        #expect(albumCallNoURL.params["source"]?.stringValue == "catalog")
        #expect(albumCallNoURL.params["name"]?.stringValue == "DETOX")

        let songWithURL = TrackInfo(
            id: "1780123499",
            name: "Puppets Can't Control You",
            artist: "ONE OK ROCK",
            album: "DETOX",
            url: "https://music.apple.com/us/album/detox/1780123456?i=1780123499",
            catalogId: "1780123499"
        )
        #expect(songWithURL.extractedCatalogAlbumId == "1780123456")
        _ = try? await store.fetchAlbumDetail(forTrack: songWithURL)
        let albumCallWithURL = try #require(await recorder.calls.last(where: { $0.action == "get_album" }))
        #expect(albumCallWithURL.params["album_id"]?.stringValue == "1780123456")

        // 7. Partial-library album add omits local track subset so server adds full catalog album
        let partialAlbum = AlbumInfo(
            id: "l.abc123",
            name: "A Decade Of Greatest Hits (2015-2025)",
            artist: "ONE OK ROCK",
            releaseDate: "2024-10-25T12:00:00Z",
            tracks: [songWithoutURL],
            inLibrary: true,
            libraryTrackCount: 4,
            catalogTrackCount: 18,
            catalogAlbumId: "1775551111",
            isCompleteInLibrary: false,
            isLibraryView: true
        )
        #expect(partialAlbum.formattedReleaseYear == "2024")
        await store.addAlbumToLibrary(partialAlbum, tracks: partialAlbum.tracks)
        let addAlbumCall = try #require(await recorder.calls.last(where: { $0.action == "add_playlist_to_library" }))
        #expect(addAlbumCall.params["id"]?.stringValue == "1775551111")
        #expect(addAlbumCall.params["is_album"]?.boolValue == true)
        #expect(addAlbumCall.params["tracks"] == nil)

        // 8. Queue Play Next & Add to Queue send exact `queue_play_next` and `queue_add` actions
        await store.playNextInQueue(track)
        #expect(await recorder.calls.contains(where: { $0.action == "queue_play_next" }))
        await store.addTrackToQueue(track)
        #expect(await recorder.calls.contains(where: { $0.action == "queue_add" }))
    }

    @Test("RoomAcousticDSPAnalyzer computes 31 ISO 1/3-octave bands and detects 1 kHz sine peak")
    func roomDSPAnalyzerDetects1kHzTone() throws {
        let sr = 48_000.0
        let count = RoomAcousticDSPAnalyzer.fftSize
        let samples: [Float] = (0..<count).map { n in
            Float(sin(2.0 * Double.pi * 1000.0 * Double(n) / sr))
        }

        let powers = try #require(RoomAcousticDSPAnalyzer.computeISO31BandPinkWeightedPowers(samples: samples, sampleRate: sr))
        #expect(powers.count == 31)

        // Index 17 in iso31BandsHz is 1000 Hz
        let idx1k = try #require(RoomAcousticState.iso31BandsHz.firstIndex(of: 1000.0))
        let maxIdx = try #require(powers.enumerated().max(by: { $0.element < $1.element })?.offset)
        #expect(maxIdx == idx1k)

        let targetCurve = RoomAcousticDSPAnalyzer.defaultHarmanTargetCurveDB()
        #expect(targetCurve.count == 31)
        #expect(targetCurve[0] > 3.0) // Sub-bass Harman shelf
        #expect(targetCurve[17] == 0.0) // 1 kHz reference flat
    }

    @Test("Demo Mode supports Room Auto-PEQ CRUD, Guest Share QR, WLED, DLNA/DMR, and Library CRUD")
    func demoFullPWAParityFeatures() async throws {
        let tempCache = FileManager.default.temporaryDirectory
            .appendingPathComponent("AMRParityDemo-\(UUID().uuidString)", isDirectory: true)
        let store = AMRSessionStore(
            deviceName: "Test iPad",
            deviceType: .tablet,
            identityStore: .inMemory(),
            hostProfileStore: .inMemory(),
            libraryCacheStore: LibraryCacheStore(baseDirectoryURL: tempCache)
        )
        await store.bootstrapOnLaunch()
        await store.startDemoMode()

        // ExploreFeed has Hero Cards, Personal Mixes, Personal Recommendations, Genres
        let feed = try #require(store.exploreFeed)
        #expect(feed.heroCards.count >= 5)
        #expect(!feed.personalMixes.isEmpty)
        #expect(!feed.personalRecommendations.isEmpty)
        #expect(!feed.genres.isEmpty)

        // Share Guest Access QR
        let qr = try await store.requestShareAccessQR()
        #expect(qr.shareURL.contains("invite="))

        // WLED update
        await store.updateWLEDSettings(enabled: true, mode: "ambilight", idleAutoOffSeconds: 600)
        #expect(store.wledSettings?.enabled == true)
        #expect(store.wledSettings?.mode == "ambilight")
        #expect(store.wledSettings?.idleAutoOffSeconds == 600)

        // DLNA & Local DMR toggles
        await store.setDLNADiscovery(true)
        #expect(store.dlnaDiscoveryStatus.enabled == true)
        await store.setLocalDMR(false)
        #expect(store.localDMRStatus.enabled == false)

        // Room Auto-PEQ submit, rename, delete
        let flatBands = Array(repeating: 0.0, count: 31)
        let saved = await store.submitRoomMeasurement(name: "Studio Nearfield", bandsDB: flatBands, memsCompensation: false)
        #expect(saved == true)
        let createdId = try #require(store.roomAcousticState?.activeProfile?.id)
        #expect(store.roomAcousticState?.activeProfile?.name == "Studio Nearfield")

        await store.renameRoomProfile(id: createdId, newName: "Main Sweetspot")
        #expect(store.roomAcousticState?.activeProfile?.name == "Main Sweetspot")

        await store.deleteRoomProfile(id: createdId)
        #expect(store.roomAcousticState?.profiles.contains(where: { $0.id == createdId }) == false)

        // Protected system playlist cannot be deleted
        let sysPlaylist = PlaylistInfo(name: "Favorite Songs", trackCount: 10)
        #expect(sysPlaylist.isProtectedSystemPlaylist == true)
        await store.removePlaylistFromLibrary(sysPlaylist)
        #expect(store.bannerError != nil)
    }

    @Test("BookletInfo decodes extended studio credits, Original PDF flag, and Apple Digital Master badge")
    func bookletExtendedCreditsAndPDFDecoding() throws {
        let json = """
        {
          "album_id": "1440857781",
          "album": "Kind of Blue",
          "artist": "Miles Davis",
          "has_booklet": true,
          "is_original_pdf": true,
          "pdf_url": "/api/booklet/pdf?album_id=1440857781",
          "editorial": {
            "summary_quote": "Landmark modal jazz session.",
            "is_mastered_for_itunes": true,
            "audio_traits": ["Hi-Res Lossless", "Apple Digital Master"],
            "tracks": [
              {
                "number": 1,
                "title": "So What",
                "composer": "Miles Davis",
                "vocals": [],
                "instruments": ["Miles Davis (Trumpet)", "Bill Evans (Piano)"],
                "studios": ["CBS 30th Street Studio"],
                "samples": ["Original 3-Track Tape"],
                "isrc": "USSM15900113",
                "audio_badge": "24-bit/192 kHz"
              }
            ]
          }
        }
        """
        let decoded = try JSONDecoder().decode(BookletInfo.self, from: Data(json.utf8))
        #expect(decoded.isAvailable == true)
        #expect(decoded.isOriginalPDF == true)
        #expect(decoded.hasPDFDocument == true)
        #expect(decoded.editorial?.isMasteredForItunes == true)
        #expect(decoded.editorial?.audioTraits.count == 2)
        #expect(decoded.trackCredits.first?.instruments.count == 2)
        #expect(decoded.trackCredits.first?.studios == ["CBS 30th Street Studio"])
        #expect(decoded.trackCredits.first?.samples == ["Original 3-Track Tape"])
        #expect(decoded.trackCredits.first?.isrc == "USSM15900113")
        #expect(decoded.trackCredits.first?.audioBadge == "24-bit/192 kHz")
    }

    @Test("AMRLocalization auto-selects Russian only when primary system language is Russian and defaults all others to English")
    func localizationAutoSelectsRussianOrDefaultsToEnglish() {
        #expect(AMRLocalization.resolveLanguageCode(preferredLanguages: ["ru-RU", "en-US"]) == "ru")
        #expect(AMRLocalization.resolveLanguageCode(preferredLanguages: ["ru_KZ"]) == "ru")
        #expect(AMRLocalization.resolveLanguageCode(preferredLanguages: ["ru"]) == "ru")
        #expect(AMRLocalization.resolveLanguageCode(preferredLanguages: ["en-US", "ru-RU"]) == "en")
        #expect(AMRLocalization.resolveLanguageCode(preferredLanguages: ["de-DE", "ru-DE"]) == "en")
        #expect(AMRLocalization.resolveLanguageCode(preferredLanguages: ["uk-UA", "ru-UA"]) == "en")
        #expect(AMRLocalization.resolveLanguageCode(preferredLanguages: ["fr-FR"]) == "en")
        #expect(AMRLocalization.resolveLanguageCode(preferredLanguages: ["rup-MK"]) == "en")
        #expect(AMRLocalization.resolveLanguageCode(preferredLanguages: []) == "en")

        let prev = AMRLocalization.overrideLanguageForTesting
        defer { AMRLocalization.overrideLanguageForTesting = prev }

        AMRLocalization.overrideLanguageForTesting = .en
        #expect(AMRLocalization.currentLanguageCode == "en")
        #expect(AMRLocalization.string("tab.home", en: "Home", ru: "Главная") == "Home")

        AMRLocalization.overrideLanguageForTesting = .ru
        #expect(AMRLocalization.currentLanguageCode == "ru")
        #expect(AMRLocalization.string("tab.home", en: "Home", ru: "Главная") == "Главная")
    }

    @Test("AMRSessionStore catalog charts, voice ducking, TV library config, and cloud sync RPCs")
    @MainActor
    func sessionStoreChartsDuckingTVConfigAndCloudSync() async throws {
        let store = AMRSessionStore(deviceName: "Test iPhone", deviceType: .mobile)
        await store.startDemoMode()
        try await Task.sleep(for: .milliseconds(250))

        await store.fetchCatalogCharts()
        #expect(!store.catalogCharts.isEmpty)

        await store.setVoiceDucking(true)
        #expect(store.isDuckingActive == true)
        await store.toggleVoiceDucking()
        #expect(store.isDuckingActive == false)

        let updatedTV = TVLibraryConfiguration(
            showMyStation: true,
            showDiscoveryStation: false,
            showFavoritesMix: true,
            showHeavyRotation: false,
            playlistsMode: "selected",
            selectedPlaylistNames: ["Audiophile Reference"],
            albumsMode: "none"
        )
        await store.updateTVLibraryConfiguration(updatedTV)
        #expect(store.tvLibraryConfig.showDiscoveryStation == false)
        #expect(store.tvLibraryConfig.playlistsMode == "selected")
        #expect(store.tvLibraryConfig.selectedPlaylistNames == ["Audiophile Reference"])

        await store.triggerCloudSyncNow()
        #expect(store.cloudSyncStatus?.enabled == true)
    }

    @Test("WLED 11 modes, 9 auto-off intervals, normalized brightness, protected playlist rules, and batch queue_add parity")
    @MainActor
    func wledModesBrightnessProtectedPlaylistsAndQueueParity() async throws {
        let expectedModes = [
            "off", "vu_center", "shockwave", "harmonic", "supernova",
            "prism_center", "duet_wings", "spectrum", "breathing", "ambilight", "static"
        ]
        #expect(WLEDMode.allCases.map(\.rawValue) == expectedModes)
        #expect(WLEDMode.normalize("aurora") == "spectrum")
        #expect(WLEDMode.normalize("vu") == "vu_center")
        #expect(WLEDMode.normalize("prism") == "prism_center")
        #expect(WLEDIdleTimeout.presetSeconds == [0, 15, 30, 60, 120, 300, 600, 900, 1800])
        #expect(WLEDIdleTimeout.shortStatus(for: 15).contains("15"))

        // User-saved AMR playlists must remain deletable; exact system playlists stay protected
        #expect(PlaylistInfo.isProtectedSystemPlaylistName("AMR Playlist") == false)
        #expect(PlaylistInfo.isProtectedSystemPlaylistName("✨ Очередь AMR (02.12)") == false)
        #expect(PlaylistInfo.isProtectedSystemPlaylistName("Очередь AMR") == true)
        #expect(PlaylistInfo.isProtectedSystemPlaylistName("Буфер AMR") == true)
        #expect(PlaylistInfo.isProtectedSystemPlaylistName("Favorite Songs") == true)

        // DSD DoP active carrier rate decoded from `sampleRate`
        let dopJSON = Data(#"{"id":42,"uid":"usb-dac","name":"Chord Qutest","currentSampleRate":192000,"sampleRate":352800}"#.utf8)
        let decodedDAC = try JSONDecoder().decode(AudioOutputDevice.self, from: dopJSON)
        #expect(decodedDAC.currentSampleRate == 352800)

        // TV config sanitizes legacy "all" albums_mode -> "recent"
        let tvJSON = Data(#"{"albums_mode":"all"}"#.utf8)
        let decodedTV = try JSONDecoder().decode(TVLibraryConfiguration.self, from: tvJSON)
        #expect(decodedTV.albumsMode == "recent")

        let store = AMRSessionStore(deviceName: "Test iPhone", deviceType: .mobile)
        await store.startDemoMode()
        try await Task.sleep(for: .milliseconds(200))

        // WLED brightness byte -> 0.0...1.0 roundtrip without clamping to 255
        await store.updateWLEDSettings(mode: "supernova", brightness: 128, idleAutoOffSeconds: 30)
        #expect(store.wledSettings?.mode == "supernova")
        #expect(store.wledSettings?.idleAutoOffSeconds == 30)
        #expect(abs((store.wledSettings?.brightness ?? 0) - 128) <= 2)

        // Batch `appendTracksToQueue` (`queue_add` with `tracks`) actually appends to queue
        let beforeCount = store.queue.tracks.count
        await store.appendTracksToQueue([
            TrackInfo(id: "t-batch-1", name: "Test Song 1", artist: "Artist", album: "Album", duration: 180),
            TrackInfo(id: "t-batch-2", name: "Test Song 2", artist: "Artist", album: "Album", duration: 200)
        ])
        #expect(store.queue.tracks.count == beforeCount + 2)

        // Playback initiation keeps browsing context intact (does not force-open Now Playing sheet)
        #expect(store.hasReceivedInitialPlayerStatus == true)
        let beforeToken = store.playerPresentationRequestToken
        let sampleTrack = TrackInfo(id: "t-play", name: "Now Playing Trigger", artist: "Artist", album: "Album", duration: 210)
        await store.addTrackToQueue(sampleTrack)
        await store.playNextInQueue(sampleTrack)
        #expect(store.playerPresentationRequestToken == beforeToken)

        await store.playTrack(sampleTrack)
        #expect(store.playerPresentationRequestToken == beforeToken)

        await store.playAlbum(AlbumInfo(id: "alb-1", name: "Album", artist: "Artist"))
        #expect(store.playerPresentationRequestToken == beforeToken)

        await store.playPlaylist(PlaylistInfo(name: "Playlist", id: "pl-1"))
        #expect(store.playerPresentationRequestToken == beforeToken)

        await store.playMyPersonalStation()
        #expect(store.playerPresentationRequestToken == beforeToken)
    }

    @Test("Seamless reconnect preserves established session and uses lightweight 3-RPC sync")
    func seamlessReconnectPreservesShellAndUsesLightweightSync() async throws {
        let recorder = RecordingTransport()
        let tempCache = FileManager.default.temporaryDirectory
            .appendingPathComponent("AMRReconnectTests-\(UUID().uuidString)", isDirectory: true)
        let store = AMRSessionStore(
            deviceName: "Test iPhone",
            identityStore: .inMemory(),
            hostProfileStore: .inMemory(),
            libraryCacheStore: LibraryCacheStore(baseDirectoryURL: tempCache),
            transportFactory: { _ in recorder }
        )
        let host = HostProfile(displayName: "Studio Mac", host: "192.168.1.10", port: 8080)
        await store.connect(to: host)
        try await Task.sleep(for: .milliseconds(80))

        #expect(store.hasEstablishedSessionForActiveHost == true)
        #expect(!store.playlists.isEmpty)

        // Simulate sleep/wake transient reconnect states: `hasEstablishedSessionForActiveHost` must stay true
        await recorder.clearCalls()
        await recorder.emit(.connectionStateChanged(.reconnecting(host, attempt: 1, nextRetryAt: Date().addingTimeInterval(0.1))))
        try await Task.sleep(for: .milliseconds(25))
        #expect(store.hasEstablishedSessionForActiveHost == true)

        await recorder.emit(.connectionStateChanged(.connecting(host)))
        await recorder.emit(.connectionStateChanged(.authenticating(host)))
        try await Task.sleep(for: .milliseconds(25))
        #expect(store.hasEstablishedSessionForActiveHost == true)

        // Re-connected on same host: must run lightweight 3-RPC sync instead of re-fetching full catalog
        await recorder.emit(.connectionStateChanged(.connected(host)))
        try await Task.sleep(for: .milliseconds(60))
        let reconnectActions = Set(await recorder.calls.map(\.action))
        #expect(reconnectActions.contains("get_status"))
        #expect(!reconnectActions.contains("get_songs"))
        #expect(!reconnectActions.contains("get_albums"))
        #expect(!reconnectActions.contains("get_explore"))

        // Explicit disconnect resets established session
        await store.disconnectAndReturnToWelcome()
        #expect(store.hasEstablishedSessionForActiveHost == false)
    }

    @Test("AMR v3.1+ PlayerStatus, DSPSettingsState, SignalPathTopologyConfig, and TrackInfo parity decoding")
    func amrLatestModelsAndTopologyDecoding() throws {
        // 1. PlayerStatus 20 new fields + Atmos + conversion tier + Amp offline reason
        let statusJSON = Data(#"""
        {
            "player_state": "playing",
            "position": 12.5,
            "duration": 240.0,
            "volume": 30,
            "lock_volume_100": true,
            "audio_quality": "Dolby Atmos (48 kHz Downmix)",
            "stereo_master_enforced": true,
            "stop_after_current": true,
            "amp_volume_control": true,
            "amp_brand_name": "Yamaha",
            "amp_volume": 32,
            "amp_max_volume": 80,
            "amp_connected": false,
            "amp_powered_on": false,
            "amp_warming_up": true,
            "amp_warmup_remaining_sec": 4,
            "amp_power_on_delay_sec": 6,
            "amp_idle_standby_sec": 900,
            "amp_endpoint": "192.168.1.44:50000",
            "amp_reconnecting": true,
            "amp_reconnect_attempt": 2,
            "amp_next_retry_sec": 5,
            "amp_last_error": "Connection refused (errno 61)",
            "dsp_configured_mode": "sdm_dop",
            "hires_bridge_installed": false,
            "dsp_trellis_order": 8,
            "dsp_trellis_branches": 8,
            "dsp_configured_trellis_branches": 16,
            "dsp_trellis_governor_active": true,
            "is_upnp_native_dsd": true,
            "upnp_dsd_container": "dff"
        }
        """#.utf8)
        let status = try JSONDecoder().decode(PlayerStatus.self, from: statusJSON)
        #expect(status.isStereoMasterEnforced == true)
        #expect(status.stopAfterCurrent == true)
        #expect(status.ampPoweredOn == false)
        #expect(status.ampWarmingUp == true)
        #expect(status.ampWarmupRemainingSec == 4)
        #expect(status.ampPowerOnDelaySec == 6)
        #expect(status.ampIdleStandbySec == 900)
        #expect(status.ampEndpoint == "192.168.1.44:50000")
        #expect(status.ampReconnecting == true)
        #expect(status.ampReconnectAttempt == 2)
        #expect(status.ampNextRetrySec == 5)
        #expect(status.isExternalAmpVolumeInteractive == false)
        #expect(status.isSpatialAtmos == true)
        #expect(status.pwaQualityVerificationTier == .warning)
        #expect(status.localizedAmpOfflineReason != nil)
        #expect(status.dspConfiguredMode == "sdm_dop")
        #expect(status.hiresBridgeInstalled == false)
        #expect(status.dspTrellisOrder == 8)
        #expect(status.dspTrellisBranches == 8)
        #expect(status.dspConfiguredTrellisBranches == 16)
        #expect(status.dspTrellisGovernorActive == true)
        #expect(status.isUpnpNativeDsd == true)
        #expect(status.upnpDsdContainer == "dff")

        // 2. Purple 64-bit DSP conversion tier when lossless upsampled by DSP
        var dspConv = PlayerStatus()
        dspConv.audioQuality = "Lossless (ALAC 16-bit/44.1kHz)"
        dspConv.sourceSampleRate = 44_100
        dspConv.dspMode = "sdm_dop"
        dspConv.dspOutputSampleRate = 11_289_600
        #expect(dspConv.pwaQualityVerificationTier == .conversion)

        // 3. DSPSettingsState 15 new fields + UPnP Native DSD512 & Hi-Res Bridge driver flags
        let dspJSON = Data(#"""
        {
            "active_preset_id": "builtin_dsd512_upnp_naa",
            "mode": "sdm_dop",
            "configured_mode": "sdm_dop",
            "dsd_rate": 512,
            "configured_dsd_rate": 512,
            "oversampler_backend": "metalOverlapSave",
            "oversampler_taps": 262144,
            "trellis_order": 8,
            "active_trellis_order": 4,
            "trellis_branches": 8,
            "configured_trellis_branches": 16,
            "trellis_governor_active": true,
            "trellis_traceback_depth": 20,
            "nos_dither_mode": "lns15_r2r20",
            "nos_target_bits": 20,
            "zoh_compensation": true,
            "is_dlna_active": true,
            "active_output_transport": "upnp_native_dsd",
            "is_upnp_native_dsd": true,
            "upnp_dsd_container": "dff",
            "upnp_dsd_mime": "audio/x-dff",
            "unselected_usb_dac_name": "LAiV Harmony DAC",
            "hires_bridge_installed": false,
            "hires_bridge_ready": false,
            "max_dsd_rate": 512
        }
        """#.utf8)
        let dsp = try JSONDecoder().decode(DSPSettingsState.self, from: dspJSON)
        #expect(dsp.configuredDsdRate == 512)
        #expect(dsp.oversamplerTaps == 262_144)
        #expect(dsp.activeTrellisOrder == 4)
        #expect(dsp.trellisBranches == 8)
        #expect(dsp.configuredTrellisBranches == 16)
        #expect(dsp.trellisGovernorActive == true)
        #expect(dsp.nosTargetBits == 20)
        #expect(dsp.zohCompensation == true)
        #expect(dsp.isUpnpNativeDsdTransport == true)
        #expect(dsp.isBlockedNetworkDevice == false)
        #expect(dsp.needsHiResBridgeDriver == false) // UPnP Native DSD does not require local Hi-Res bridge
        #expect(dsp.unselectedUsbDacName == "LAiV Harmony DAC")

        var localDsp = dsp
        localDsp.isUpnpNativeDsd = false
        localDsp.activeOutputTransport = "usb"
        #expect(localDsp.needsHiResBridgeDriver == true)

        // 4. SignalPathTopologyConfig wire round-trip
        let topoJSON = Data(#"""
        {
            "nodes": [
                {"id": "n1", "role": "ddc", "name": "Singxer SU-6", "connection": "USB → I²S", "details": "OCXO", "placement": "before_dac", "enabled": true},
                {"id": "n2", "role": "preamp", "name": "Tube Pre", "connection": "XLR", "details": "", "placement": "after_dac", "enabled": false}
            ],
            "dac_name_override": "LAiV Harmony DAC",
            "dac_connection_label": "I²S LVDS",
            "updated_at": 1734123456.5
        }
        """#.utf8)
        let topo = try JSONDecoder().decode(SignalPathTopologyConfig.self, from: topoJSON)
        #expect(topo.nodes.count == 2)
        #expect(topo.enabledNodes(for: .beforeDac).map(\.name) == ["Singxer SU-6"])
        #expect(topo.enabledNodes(for: .afterDac).isEmpty)
        #expect(topo.dacNameOverride == "LAiV Harmony DAC")
        #expect(topo.dacConnectionLabel == "I²S LVDS")

        // 5. Collision-free TrackInfo.matchesTrack
        let remasterA = TrackInfo(id: "1440857781", name: "Time", artist: "Pink Floyd", catalogId: "1440857781")
        let remasterB = TrackInfo(id: "1665303755", name: "Time", artist: "Pink Floyd", catalogId: "1665303755")
        let sameCatalog = TrackInfo(id: "other", name: "Time (2023)", artist: "Pink Floyd", catalogId: "1440857781")
        #expect(remasterA.matchesTrack(remasterB) == false)
        #expect(remasterA.matchesTrack(sameCatalog) == true)
    }

    @Test("AMRSessionStore supports Stop After, queue_move, step_volume, Stereo Master, Signal Path Topology & Catalog Artist Detail")
    @MainActor
    func sessionStoreNewAMRFeatures() async throws {
        let store = AMRSessionStore(deviceName: "Test iPhone", deviceType: .mobile)
        await store.startDemoMode()
        try await Task.sleep(for: .milliseconds(200))

        // Stop After Current
        await store.toggleStopAfterCurrent(true)
        #expect(store.stopAfterCurrent == true)
        #expect(store.playerStatus.stopAfterCurrent == true)
        await store.toggleStopAfterCurrent(false)
        #expect(store.stopAfterCurrent == false)

        // Stereo Master Enforcement
        await store.setStereoMasterEnforcement(true)
        #expect(store.playerStatus.isStereoMasterEnforced == true)

        // Signal Path Topology per-DAC read & Mac-only remote edit rollback (AMR 3.1.0)
        await store.loadSignalPathTopology(force: true)
        let originalTopo = store.signalPathTopology
        let customNode = SignalPathCustomNode(role: .ddc, name: "Singxer SU-6", connection: "USB → I²S", details: "OCXO")
        let saved = await store.saveSignalPathTopology(
            SignalPathTopologyConfig(
                deviceUid: "usb:harmony",
                deviceName: "Harmony DAC",
                nodes: [customNode],
                dacNameOverride: "Harmony DAC",
                dacConnectionLabel: "I²S"
            )
        )
        #expect(saved == false)
        #expect(store.signalPathTopology == originalTopo)

        // Optimistic Queue Move (`queue_move`) & Bulk `playTracksNext`
        let tA = TrackInfo(id: "q-move-a", name: "Alpha", artist: "Artist A", duration: 180)
        let tB = TrackInfo(id: "q-move-b", name: "Beta", artist: "Artist B", duration: 190)
        await store.playTracksNext([tA, tB], title: "Test Album")
        #expect(store.queue.upcomingTracks.count >= 2)
        #expect(store.queue.upcomingTracks[0].id == "q-move-a")
        #expect(store.queue.upcomingTracks[1].id == "q-move-b")

        await store.moveQueueTrack(from: 1, to: 0)
        #expect(store.queue.upcomingTracks[0].id == "q-move-b")
        #expect(store.queue.upcomingTracks[1].id == "q-move-a")

        // Unified Catalog Artist Detail (`get_artist_detail`)
        let artistDetail = try await store.fetchArtistDetail(artist: "Miles Davis", source: "catalog")
        #expect(artistDetail.isLibraryView == false)
        #expect(!artistDetail.artist.isEmpty)
    }

    @Test("AMR 3.1.0 RoomAcousticProfile numeric timestamps & isolated DSPSettingsState decoding")
    func roomAcousticNumericTimestampAndDSPIsolation() throws {
        let json = Data(#"""
        {
            "mode": "sdm_dop",
            "dsd_rate": 256,
            "output_sample_rate": 11289600,
            "headroom_db": -0.5,
            "room_acoustic": {
                "enabled": true,
                "active_profile_id": "prof-1",
                "profiles": [
                    {
                        "id": "prof-1",
                        "name": "Studio Desk",
                        "created_at": 1764354000.25,
                        "updated_at": 1764354099,
                        "preamp_gain_db": -2.4,
                        "measured_response_db": [0.5, -1.0, 1.2],
                        "target_curve_db": [0.0, 0.0, 0.0],
                        "corrected_response_db": [0.1, -0.1, 0.0],
                        "eq_bands": []
                    }
                ]
            }
        }
        """#.utf8)

        let decoded = try JSONDecoder().decode(DSPSettingsState.self, from: json)
        #expect(decoded.mode == "sdm_dop")
        #expect(decoded.headroomDb == -0.5)
        #expect(decoded.roomAcoustic?.enabled == true)
        #expect(decoded.roomAcoustic?.activeProfile?.name == "Studio Desk")
        #expect(decoded.roomAcoustic?.activeProfile?.createdAt?.isEmpty == false)
    }

    @Test("AMRLocalization Slavic pluralization and genitive forms")
    func slavicPluralizationForms() {
        AMRLocalization.overrideLanguageForTesting = .ru
        defer { AMRLocalization.overrideLanguageForTesting = nil }

        #expect(AMRLocalization.tracksCount(1) == "1 трек")
        #expect(AMRLocalization.tracksCount(2) == "2 трека")
        #expect(AMRLocalization.tracksCount(5) == "5 треков")
        #expect(AMRLocalization.tracksCount(11) == "11 треков")
        #expect(AMRLocalization.tracksCount(21) == "21 трек")
        #expect(AMRLocalization.tracksCount(24) == "24 трека")
        #expect(AMRLocalization.albumsCount(1) == "1 альбом")
        #expect(AMRLocalization.albumsCount(3) == "3 альбома")
        #expect(AMRLocalization.albumsCount(12) == "12 альбомов")
        #expect(AMRLocalization.playlistsCount(2) == "2 плейлиста")
        #expect(AMRLocalization.releasesCount(5) == "5 релизов")
        #expect(AMRLocalization.branchesCount(1) == "1 ветвь")
        #expect(AMRLocalization.branchesCount(4) == "4 ветви")
        #expect(AMRLocalization.branchesCount(16) == "16 ветвей")
        #expect(AMRLocalization.ruGenitiveTracksWord(forTotal: 1) == "трека")
        #expect(AMRLocalization.ruGenitiveTracksWord(forTotal: 18) == "треков")
        #expect(AMRLocalization.ruGenitiveTracksWord(forTotal: 21) == "трека")

        AMRLocalization.overrideLanguageForTesting = .en
        #expect(AMRLocalization.tracksCount(1) == "1 track")
        #expect(AMRLocalization.tracksCount(4) == "4 tracks")
        #expect(AMRLocalization.branchesCount(1) == "1 branch")
        #expect(AMRLocalization.branchesCount(8) == "8 branches")
    }

    @Test("Queue drag-and-drop optimistic move does not snap back when drag ends")
    @MainActor
    func queueDragOptimisticMoveNoSnapBack() async throws {
        let store = AMRSessionStore(deviceName: "Test iPhone", deviceType: .mobile)
        await store.startDemoMode()
        try await Task.sleep(for: .milliseconds(150))

        let t1 = TrackInfo(id: "drag-1", name: "First", artist: "Artist 1", duration: 180)
        let t2 = TrackInfo(id: "drag-2", name: "Second", artist: "Artist 2", duration: 180)
        let t3 = TrackInfo(id: "drag-3", name: "Third", artist: "Artist 3", duration: 180)
        await store.playTracksNext([t1, t2, t3], title: "Drag Test")

        store.setQueueDragActive(true)
        store.commitQueueMoveOptimistically(from: 2, to: 0)
        store.setQueueDragActive(false)

        #expect(store.queue.upcomingTracks.first?.id == "drag-3")
        try await Task.sleep(for: .milliseconds(250))
        #expect(store.queue.upcomingTracks.first?.id == "drag-3")
    }

    @Test("DemoAMRTransport exposes AMR 3.1.0 version and all 8 built-in DSP presets")
    @MainActor
    func demoTransportAMR310Presets() async throws {
        let store = AMRSessionStore(deviceName: "Test iPad", deviceType: .tablet)
        await store.startDemoMode()
        try await Task.sleep(for: .milliseconds(150))

        #expect(store.serverInfo?.version == "3.1.0-demo")
        let presets = store.dspSettings?.presets ?? []
        #expect(presets.count == 8)
        #expect(presets.contains(where: { $0.id == "builtin_dsd512_upnp_naa" }))
        #expect(presets.contains(where: { $0.id == "builtin_dsd64_spdif" }))
        #expect(presets.contains(where: { $0.id == "builtin_hq_nos_r2r20_minphase" }))
    }

    @Test("ServerSoftwareUpdateStatus decodes AMRMac OTA payload and localizes eligibility reasons")
    func serverSoftwareUpdateModelsAndCrossLocaleReasons() throws {
        defer { AMRLocalization.overrideLanguageForTesting = nil }

        let wireJSON = """
        {
          "current_version": "3.1.0",
          "latest_version": "3.2.0",
          "phase": "update_available",
          "update_available": true,
          "is_busy": false,
          "progress": 0.426,
          "downloaded_bytes": 18450000,
          "total_bytes": 43200000,
          "can_install_remotely": false,
          "cannot_install_reason": "Move Audio & Music Remote.app to /Applications before updating",
          "last_checked_at": 1797280000.5,
          "release": {
            "version": "3.2.0",
            "tag_name": "v3.2.0",
            "title": "AMR 3.2.0 — Studio Clock",
            "notes_summary": "• Headless OTA update support\\n• Improved DoP framing",
            "html_url": "https://github.com/1orgar/amr/releases/tag/v3.2.0",
            "dmg_download_url": "https://github.com/1orgar/amr/releases/download/v3.2.0/AMR-3.2.0.dmg",
            "sha256_download_url": "https://github.com/1orgar/amr/releases/download/v3.2.0/AMR-3.2.0.dmg.sha256",
            "dmg_size_bytes": 43200000,
            "published_at": "2026-12-15T19:00:00Z"
          }
        }
        """.data(using: .utf8)!

        let decoded = try JSONDecoder().decode(ServerSoftwareUpdateStatus.self, from: wireJSON)
        #expect(decoded.currentVersion == "3.1.0")
        #expect(decoded.latestVersion == "3.2.0")
        #expect(decoded.phase == .updateAvailable)
        #expect(decoded.updateAvailable == true)
        #expect(decoded.progressPercent == 43)
        #expect(decoded.canInstallRemotely == false)
        #expect(decoded.release?.title == "AMR 3.2.0 — Studio Clock")
        #expect(decoded.release?.dmgSizeBytes == 43_200_000)

        AMRLocalization.overrideLanguageForTesting = .ru
        #expect(decoded.localizedCannotInstallReason == "Переместите Audio & Music Remote.app в папку /Applications перед обновлением")

        AMRLocalization.overrideLanguageForTesting = .en
        #expect(decoded.localizedCannotInstallReason == "Move Audio & Music Remote.app to /Applications before updating")
    }

    @Test("AMRSessionStore handles live software_update_status notifications, permission guard, and seamless server restart")
    @MainActor
    func serverSoftwareUpdatePushCheckAndRestartGraceFlow() async throws {
        defer { AMRLocalization.overrideLanguageForTesting = nil }
        AMRLocalization.overrideLanguageForTesting = .ru

        let transport = RecordingTransport()
        await transport.configureSoftwareUpdateMock(
            checkResponse: ServerSoftwareUpdateStatus(
                currentVersion: "3.1.0",
                latestVersion: "3.1.0",
                phase: .upToDate,
                updateAvailable: false
            ),
            closeOnInstall: true
        )

        let tempCache = FileManager.default.temporaryDirectory
            .appendingPathComponent("AMRSwUpdateTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempCache) }

        let store = AMRSessionStore(
            deviceName: "Studio iPhone",
            deviceType: .mobile,
            identityStore: .inMemory(),
            hostProfileStore: .inMemory(),
            libraryCacheStore: LibraryCacheStore(baseDirectoryURL: tempCache),
            transportFactory: { _ in transport }
        )
        let host = HostProfile(
            id: "mac-ota-test",
            displayName: "Studio Mac mini",
            host: "192.168.1.50",
            port: 8080,
            serverVersion: "3.1.0"
        )
        await store.connect(to: host, inviteToken: nil)
        try await Task.sleep(for: .milliseconds(150))

        #expect(store.hasAvailableServerUpdate == false)
        #expect(store.shouldShowServerUpdateIndicator == false)

        // 1. Server background check pushes a newly discovered release
        let availableStatus = ServerSoftwareUpdateStatus(
            currentVersion: "3.1.0",
            latestVersion: "3.2.0",
            phase: .updateAvailable,
            updateAvailable: true,
            canInstallRemotely: true,
            release: ServerSoftwareReleaseInfo(
                version: "3.2.0",
                tagName: "v3.2.0",
                title: "AMR 3.2.0",
                notesSummary: "Headless OTA update support",
                htmlURL: "https://github.com/1orgar/amr/releases/tag/v3.2.0"
            )
        )
        await transport.emit(.softwareUpdateStatusUpdated(availableStatus))
        try await Task.sleep(for: .milliseconds(60))

        #expect(store.hasAvailableServerUpdate == true)
        #expect(store.shouldShowServerUpdateIndicator == true)
        #expect(store.canRemoteInstallServerUpdate == true)
        #expect(store.toastMessage == "Доступна новая версия: AMR v3.2.0")

        // 2. Read-only device cannot trigger remote server installation
        let readOnlyAuth = ClientDeviceAuth(
            deviceId: store.deviceId,
            shortId: "TEST01",
            deviceName: "Guest iPhone",
            deviceType: .mobile,
            authorized: true,
            allowLibraryModification: false
        )
        await transport.emit(.deviceAuthUpdated(readOnlyAuth))
        try await Task.sleep(for: .milliseconds(40))
        #expect(store.canRemoteInstallServerUpdate == false)
        await transport.clearCalls()
        await store.installServerUpdate()
        let callsDuringReadOnly = await transport.calls
        #expect(!callsDuringReadOnly.contains(where: { $0.action == "install_software_update" }))

        // 2b. Device with library permission ONLY (without DAC permission) is also blocked per server hardening
        let noDacAuth = ClientDeviceAuth(
            deviceId: store.deviceId,
            shortId: "TEST01",
            deviceName: "LibraryOnly iPhone",
            deviceType: .mobile,
            authorized: true,
            allowDACSelection: false,
            allowLibraryModification: true
        )
        await transport.emit(.deviceAuthUpdated(noDacAuth))
        try await Task.sleep(for: .milliseconds(40))
        #expect(store.canRemoteInstallServerUpdate == false)

        // 3. Restore full admin capability (library + DAC) and trigger remote installation; simulated socket close on Mac swap
        //    must transition smoothly into `.restarting` and keep the connected shell alive while reconnecting!
        let adminAuth = ClientDeviceAuth(
            deviceId: store.deviceId,
            shortId: "TEST01",
            deviceName: "Studio iPhone",
            deviceType: .mobile,
            authorized: true,
            allowDACSelection: true,
            allowLibraryModification: true
        )
        await transport.emit(.deviceAuthUpdated(adminAuth))
        try await Task.sleep(for: .milliseconds(40))
        await store.installServerUpdate()

        let installCalls = await transport.calls
        #expect(installCalls.contains(where: { $0.action == "install_software_update" }))
        #expect(store.isServerRestartingForUpdate == true)
        #expect(store.softwareUpdateStatus?.phase == ServerSoftwareUpdatePhase.restarting)

        await transport.emit(.connectionStateChanged(.reconnecting(host, attempt: 1, nextRetryAt: Date().addingTimeInterval(1))))
        try await Task.sleep(for: .milliseconds(40))
        #expect(store.canDisplayConnectedShell == true)
        #expect(store.isServerUnreachable == false)

        // 4. Updated Mac server comes back online on v3.2.0
        let postRestartStatus = ServerSoftwareUpdateStatus(
            currentVersion: "3.2.0",
            latestVersion: "3.2.0",
            phase: .upToDate,
            updateAvailable: false
        )
        await transport.configureSoftwareUpdateMock(checkResponse: postRestartStatus, closeOnInstall: false)
        await transport.emit(.connectionStateChanged(.connected(host)))
        await transport.emit(.softwareUpdateStatusUpdated(postRestartStatus))
        try await Task.sleep(for: .milliseconds(80))

        #expect(store.isServerRestartingForUpdate == false)
        #expect(store.hasAvailableServerUpdate == false)
        #expect(store.shouldShowServerUpdateIndicator == false)
        #expect(store.effectiveServerVersion == "3.2.0")
        #expect(store.toastMessage == "Сервер AMR обновлён до v3.2.0")
    }

    @Test("AMR 3.1.0 SDM-Link v1 models distinguish Native 1-bit DSD vs DoP & PCM ALSA DMA")
    @MainActor
    func sdmLinkTransportAndPresetEligibility() async throws {
        // 1. SDM-Link Native DSD512 endpoint (`dsd_u32_be`, `supportsNativeDSD: true`)
        let nativeSdmDevJSON = Data(#"""
        {
            "id": 91,
            "uid": "dlna:holo-red-sdm",
            "name": "Holo Audio Red",
            "type": "dlna",
            "protocol": "upnp_native_dsd",
            "isSDMLink": true,
            "hasSDMLinkCapability": true,
            "sdmLinkEnabled": true,
            "sdmLinkTransport": "udp-iso",
            "sdmLinkPort": 49153,
            "supportsNativeDSD": true,
            "supportsDSDDoP": true,
            "supportsNOS": true,
            "maxDSDRate": 512,
            "maxSampleRate": 768000,
            "preferredDSDContainer": "dsd_u32_be",
            "preferredDSDMimeType": "audio/x-sdmlink",
            "isDefault": true
        }
        """#.utf8)
        let nativeSdmDev = try JSONDecoder().decode(AudioOutputDevice.self, from: nativeSdmDevJSON)
        #expect(nativeSdmDev.isSDMLink == true)
        #expect(nativeSdmDev.hasSDMLinkCapability == true)
        #expect(nativeSdmDev.sdmLinkTransportLabel == "UDP-ISO")
        #expect(nativeSdmDev.sdmLinkPort == 49153)
        #expect(nativeSdmDev.isNetworkDSPCapable == true)
        #expect(nativeSdmDev.isTrueNativeDSD == true)
        #expect(nativeSdmDev.isUPnPNativeDSD == true)
        #expect(nativeSdmDev.localizedPickerDisplayTitle == "Holo Audio Red · SDM-LINK · NATIVE DSD")

        // 2. SDM-Link DoP-only endpoint (`dop_s32_le`, `supportsNativeDSD: false`, `protocol: "upnp_native_dsd"`)
        let dopSdmDevJSON = Data(#"""
        {
            "id": 92,
            "uid": "dlna:nanopi-sdm-dop",
            "name": "NanoPi NEO3",
            "type": "dlna",
            "protocol": "upnp_native_dsd",
            "isSDMLink": true,
            "sdmLinkTransport": "tcp",
            "sdmLinkPort": 49153,
            "supportsNativeDSD": false,
            "supportsDSDDoP": true,
            "supportsNOS": true,
            "maxDSDRate": 256,
            "maxSampleRate": 768000,
            "preferredDSDContainer": "dop_s32_le",
            "preferredDSDMimeType": "audio/x-sdmlink",
            "isDefault": true
        }
        """#.utf8)
        let dopSdmDev = try JSONDecoder().decode(AudioOutputDevice.self, from: dopSdmDevJSON)
        #expect(dopSdmDev.isSDMLink == true)
        #expect(dopSdmDev.sdmLinkTransportLabel == "TCP")
        #expect(dopSdmDev.isNetworkDSPCapable == true)
        #expect(dopSdmDev.isTrueNativeDSD == false)
        #expect(dopSdmDev.isUPnPNativeDSD == false)
        #expect(dopSdmDev.localizedPickerDisplayTitle == "NanoPi NEO3 · SDM-LINK")

        // 3. DSPSettingsState SDM-Link ALSA DMA telemetry & DoP vs Native DSD preset eligibility
        let dopSdmDspJSON = Data(#"""
        {
            "mode": "sdm_dop",
            "configured_mode": "sdm_dop",
            "dsd_rate": 256,
            "max_dsd_rate": 256,
            "is_running": true,
            "is_dlna_active": true,
            "is_upnp_native_dsd": false,
            "is_sdm_link": true,
            "sdm_link_transport": "udp-iso",
            "sdm_link_wire_format": "dop_s32_le",
            "sdm_link_port": 49153,
            "sdm_link_buffer_permille": 515,
            "sdm_link_xrun_count": 0,
            "sdm_link_retransmit_count": 3,
            "upnp_dsd_container": "dop_s32_le",
            "upnp_dsd_mime": "audio/x-sdmlink",
            "supports_nos_pcm": true,
            "supports_dsd_dop": true,
            "usb_dac_available": false,
            "active_output_transport": "upnp_native_dsd",
            "hires_bridge_installed": false
        }
        """#.utf8)
        let dopSdmDsp = try JSONDecoder().decode(DSPSettingsState.self, from: dopSdmDspJSON)
        #expect(dopSdmDsp.isSdmLink == true)
        #expect(dopSdmDsp.sdmLinkBufferPermille == 515)
        #expect(dopSdmDsp.sdmLinkRetransmitCount == 3)
        #expect(dopSdmDsp.isNetworkDspCapableTransport == true)
        #expect(dopSdmDsp.isTrueNativeDsdTransport == false)
        #expect(dopSdmDsp.isBlockedNetworkDevice == false)
        #expect(dopSdmDsp.needsHiResBridgeDriver == false)
        #expect(dopSdmDsp.effectiveSdmLinkWireLabel == "DOP_S32_LE")

        let transport = RecordingTransport()
        let tempCache = FileManager.default.temporaryDirectory
            .appendingPathComponent("AMRSDMLinkTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempCache) }

        let store = AMRSessionStore(
            deviceName: "Test iPhone",
            deviceType: .mobile,
            identityStore: .inMemory(),
            hostProfileStore: .inMemory(),
            libraryCacheStore: LibraryCacheStore(baseDirectoryURL: tempCache),
            transportFactory: { _ in transport }
        )
        let host = HostProfile(
            id: "mac-sdm-test",
            displayName: "Studio Mac mini",
            host: "192.168.1.50",
            port: 8080,
            serverVersion: "3.1.0"
        )
        await store.connect(to: host, inviteToken: nil)
        try await Task.sleep(for: .milliseconds(120))

        await transport.emit(.audioDevicesUpdated(AudioDevicesResponse(devices: [dopSdmDev], currentDevice: dopSdmDev)))
        await transport.emit(.dspSettingsUpdated(dopSdmDsp))
        var sdmStatus = store.playerStatus
        sdmStatus.isDlnaActive = true
        sdmStatus.isUpnpNativeDsd = false
        sdmStatus.upnpDsdContainer = "dop_s32_le"
        await transport.emit(.statusUpdated(sdmStatus))
        try await Task.sleep(for: .milliseconds(80))

        #expect(store.isActiveOutputSDMLink == true)
        #expect(store.isNetworkDSPCapableOutput == true)
        #expect(store.isTrueNativeDSDOutput == false)
        #expect(store.needsHiResBridgeDriver == false)

        let dsd256Preset = DSPPresetSummary(id: "dsd256", name: "DSD256", subtitle: "", mode: "sdm_dop", dsdRate: 256)
        let dsd512Preset = DSPPresetSummary(id: "dsd512", name: "DSD512", subtitle: "", mode: "sdm_dop", dsdRate: 512)
        let nosPreset = DSPPresetSummary(id: "nos768", name: "HQ NOS", subtitle: "", mode: "hq_nos_pcm")
        #expect(store.canSelectDSPPreset(dsd256Preset) == true)
        #expect(store.canSelectDSPPreset(dsd512Preset) == false) // DoP capped at DSD256
        #expect(store.canSelectDSPPreset(nosPreset) == true)
    }

    @Test("AMR 3.1.0 SignalPathTopologyConfig decodes controlled preamp/amp role, custom model & input")
    func signalPathControlledAmpRoleDecoding() throws {
        defer { AMRLocalization.overrideLanguageForTesting = nil }

        let topoJSON = Data(#"""
        {
            "device_uid": "dlna:holo-red-sdm",
            "device_name": "Holo Audio Red",
            "nodes": [
                {"id": "pwr1", "role": "power_amp", "name": "Benchmark AHB2", "connection": "XLR Balanced", "details": "Bridged Mono", "placement": "after_amp", "enabled": true},
                {"id": "spk1", "role": "speakers", "name": "KEF Reference 3 Meta", "connection": "Bi-Wire", "details": "", "placement": "after_amp", "enabled": true}
            ],
            "dac_name_override": "Holo Audio May KTE",
            "dac_connection_label": "I²S HDMI",
            "amp_role": "preamp",
            "amp_name_override": "Holo Audio Serene KTE",
            "amp_connection_label": "XLR Balanced",
            "updated_at": 1765850000.0
        }
        """#.utf8)

        let topo = try JSONDecoder().decode(SignalPathTopologyConfig.self, from: topoJSON)
        #expect(topo.ampRole == .preamp)
        #expect(topo.ampNameOverride == "Holo Audio Serene KTE")
        #expect(topo.ampConnectionLabel == "XLR Balanced")
        #expect(topo.enabledNodes(for: .afterAmp).count == 2)

        AMRLocalization.overrideLanguageForTesting = .ru
        #expect(SignalPathControlledAmpRole.preamp.badgeLabel == "ПРЕДУСИЛИТЕЛЬ")
        #expect(SignalPathControlledAmpRole.avProcessor.badgeLabel == "AV-ПРОЦЕССОР")
        #expect(SignalPathControlledAmpRole.headphoneAmp.badgeLabel == "УСИЛИТЕЛЬ НАУШНИКОВ")
        #expect(SignalPathControlledAmpRole.powerAmp.badgeLabel == "УСИЛИТЕЛЬ МОЩНОСТИ")
        #expect(SignalPathControlledAmpRole.integratedAmp.badgeLabel == "УСИЛИТЕЛЬ")

        AMRLocalization.overrideLanguageForTesting = .en
        #expect(SignalPathControlledAmpRole.preamp.badgeLabel == "PREAMPLIFIER")
        #expect(SignalPathControlledAmpRole.avProcessor.badgeLabel == "AV PROCESSOR")

        let reencoded = try JSONEncoder().encode(topo)
        let roundTrip = try JSONDecoder().decode(SignalPathTopologyConfig.self, from: reencoded)
        #expect(roundTrip == topo)
    }
}
