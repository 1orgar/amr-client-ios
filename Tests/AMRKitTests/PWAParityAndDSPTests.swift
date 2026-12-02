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

        // 3. DSP preset sends `preset_id` + `id`
        let dsdPreset = DSPPresetSummary(id: "builtin_dsd256_sacd", name: "SACD Reference", subtitle: "", mode: "sdm_dop", dsdRate: 256)
        await store.selectDSPPreset(dsdPreset)
        let dspCall = try #require(await recorder.calls.last(where: { $0.action == "select_dsp_preset" }))
        #expect(dspCall.params["preset_id"]?.stringValue == "builtin_dsd256_sacd")
        #expect(dspCall.params["id"]?.stringValue == "builtin_dsd256_sacd")

        // 4. Station playback preserves stream `url`
        let station = StationInfo(id: "st-am1", name: "Apple Music 1", url: "https://music.apple.com/station/ra.978194965", isLive: true)
        await store.playStation(station)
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

    @Test("AMRLocalization English override resolves English strings deterministically")
    func localizationEnglishPrimaryOverride() {
        let prev = AMRLocalization.languagePreference
        defer { AMRLocalization.languagePreference = prev }

        AMRLocalization.languagePreference = .en
        #expect(AMRLocalization.currentLanguageCode == "en")
        #expect(AMRLocalization.string("tab.home", en: "Home", ru: "Главная") == "Home")

        AMRLocalization.languagePreference = .ru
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
}
