import CoreGraphics
import Foundation
import ImageIO
import Network
import Testing
import UniformTypeIdentifiers
@testable import AMRKit

// MARK: - Scriptable Transport for Wave 5 Deep Coverage

private actor Wave5MockTransport: AMRTransportProtocol {
    nonisolated let isDemo: Bool = false
    nonisolated let events: AsyncStream<AMRIncomingEvent>
    private let continuation: AsyncStream<AMRIncomingEvent>.Continuation

    private var profile: HostProfile?
    private(set) var recordedActions: [(action: String, params: [String: AnyCodable])] = []
    private var responses: [String: Data] = [:]
    private var failActions: Set<String> = []

    init() {
        var cont: AsyncStream<AMRIncomingEvent>.Continuation!
        self.events = AsyncStream<AMRIncomingEvent> { cont = $0 }
        self.continuation = cont
    }

    var activeProfile: HostProfile? { profile }
    var isImmediatelyReadyForCommands: Bool { profile != nil }

    func setResponse(_ json: String, for action: String) {
        responses[action] = Data(json.utf8)
    }

    func setFail(_ action: String, fail: Bool = true) {
        if fail { failActions.insert(action) } else { failActions.remove(action) }
    }

    func clearHistory() {
        recordedActions.removeAll()
    }

    func actionNames() -> [String] {
        recordedActions.map(\.action)
    }

    func emit(_ event: AMRIncomingEvent) {
        continuation.yield(event)
    }

    func connect(to profile: HostProfile, registration: AMRClientRegistrationInfo) async {
        self.profile = profile
        let auth = ClientDeviceAuth(
            deviceId: registration.deviceId,
            shortId: "W5001",
            deviceName: registration.deviceName,
            deviceType: registration.deviceType,
            authorized: true,
            lockScreenControls: true,
            allowDACSelection: true,
            allowDSPPresetSelection: true,
            allowRoomMeasurement: true,
            allowLateNightMode: true,
            allowLibraryModification: true,
            deviceSecret: "w5-secret"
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

    func ensureHealthyConnectionOnWake() async {}
    func updateRegistration(_ registration: AMRClientRegistrationInfo) async {}

    func send(action: String, params: [String: AnyCodable]) async throws {
        recordedActions.append((action, params))
        if failActions.contains(action) {
            throw AMRTransportError.serverError(action: action, message: "Injected send failure")
        }
    }

    func request(action: String, params: [String: AnyCodable], timeout: Duration) async throws -> AMRRPCEnvelope {
        recordedActions.append((action, params))
        if failActions.contains(action) {
            throw AMRTransportError.serverError(action: action, message: "Injected request failure")
        }
        if let raw = responses[action] {
            return AMRRPCEnvelope(action: action, status: "ok", dataJSON: raw)
        }
        switch action {
        case "get_status":
            return try .encoding(PlayerStatus(playerState: "playing", volume: 50, audioQuality: "ALAC 24/192"), action: action)
        case "get_queue":
            return try .encoding(PlaybackQueueInfo(), action: action)
        case "get_playlists":
            return try .encoding(PlaylistsResponse(playlists: [
                PlaylistInfo(name: "Late Night Jazz", trackCount: 12, id: "pl-1", isLocal: true),
                PlaylistInfo(name: "Reference Audiophile", trackCount: 8, id: "pl-2", isLocal: true)
            ]), action: action)
        case "get_artists":
            return try .encoding(ArtistsResponse(artists: []), action: action)
        case "get_albums":
            return try .encoding(AlbumsResponse(albums: []), action: action)
        case "get_songs":
            return try .encoding(SongsResponse(songs: []), action: action)
        case "get_library_recent":
            return try .encoding(LibraryRecentResponse(albums: [], songs: []), action: action)
        case "get_stations":
            return try .encoding(StationsResponse(stations: []), action: action)
        case "get_explore":
            return try .encoding(ExploreFeedResponse(), action: action)
        default:
            return AMRRPCEnvelope(action: action, status: "ok", dataJSON: Data(#"{"status":"ok"}"#.utf8))
        }
    }

    func fetchHTTPData(pathAndQuery: String) async throws -> Data {
        Data()
    }

    func postHTTPData(pathAndQuery: String, contentType: String, additionalHeaders: [String: String], body: Data) async throws -> Data {
        Data(#"{"status":"ok"}"#.utf8)
    }

    func resolveAuthenticatedEndpoint(pathOrURL: String) async -> (url: URL, headers: [String: String])? {
        nil
    }
}

private func makeTinyPNGData(width: Int = 32, height: Int = 32) -> Data {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
    guard let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: width * 4,
        space: colorSpace,
        bitmapInfo: bitmapInfo
    ) else { return Data() }

    ctx.setFillColor(red: 0.92, green: 0.16, blue: 0.28, alpha: 1.0)
    ctx.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
    ctx.setFillColor(red: 0.14, green: 0.68, blue: 0.95, alpha: 1.0)
    ctx.fill(CGRect(x: width / 2, y: 0, width: width / 2, height: height))
    ctx.setFillColor(red: 0.98, green: 0.80, blue: 0.18, alpha: 1.0)
    ctx.fill(CGRect(x: width / 4, y: height / 4, width: width / 2, height: height / 2))

    guard let cg = ctx.makeImage() else { return Data() }
    let mutable = NSMutableData()
    guard let dest = CGImageDestinationCreateWithData(mutable, UTType.png.identifier as CFString, 1, nil) else {
        return Data()
    }
    CGImageDestinationAddImage(dest, cg, nil)
    CGImageDestinationFinalize(dest)
    return mutable as Data
}

@Suite("Wave 5 Coverage — Intents, Widgets, Library Sync, Sleep Timer & HTTP Redirect")
struct CoverageWave5Tests {

    @MainActor
    private func makeConnectedStore() async -> (AMRSessionStore, Wave5MockTransport) {
        let transport = Wave5MockTransport()
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("amr-w5-\(UUID().uuidString)")
        let store = AMRSessionStore(
            deviceName: "Wave5 iPhone",
            deviceType: .mobile,
            identityStore: .inMemory(),
            hostProfileStore: .inMemory(),
            libraryCacheStore: LibraryCacheStore(baseDirectoryURL: tempDir),
            transportFactory: { _ in transport }
        )
        let host = HostProfile(id: "w5-host", displayName: "Studio Mac", host: "192.168.1.99", port: 8080)
        await store.connect(to: host, inviteToken: nil)
        try? await Task.sleep(for: .milliseconds(80))
        return (store, transport)
    }

    // MARK: - 1. All New AppIntents & AMRPlaybackIntentDispatcher

    @Test("All new Control Center & Parameterized Shortcuts AppIntents dispatch cleanly")
    @MainActor
    func allNewAppIntentsAndDispatcher() async throws {
        // Static metadata coverage for every new AppIntent
        _ = AMRToggleVoiceDuckingIntent.title
        _ = AMRToggleVoiceDuckingIntent.description
        _ = AMRToggleVoiceDuckingIntent.openAppWhenRun

        _ = AMRToggleStopAfterTrackIntent.title
        _ = AMRToggleStopAfterTrackIntent.description
        _ = AMRToggleStopAfterTrackIntent.openAppWhenRun

        _ = AMRToggleAmpPowerIntent.title
        _ = AMRToggleAmpPowerIntent.description
        _ = AMRToggleAmpPowerIntent.openAppWhenRun

        _ = AMRCycleDSPPresetIntent.title
        _ = AMRCycleDSPPresetIntent.description
        _ = AMRCycleDSPPresetIntent.openAppWhenRun

        _ = AMRSetAmpPowerIntent.title
        _ = AMRSetAmpPowerIntent.description
        _ = AMRSetAmpPowerIntent.openAppWhenRun

        _ = AMRSetVolumeIntent.title
        _ = AMRSetVolumeIntent.description
        _ = AMRSetVolumeIntent.openAppWhenRun

        _ = AMRSelectDSPPresetIntent.title
        _ = AMRSelectDSPPresetIntent.description
        _ = AMRSelectDSPPresetIntent.openAppWhenRun

        _ = AMRPlayPlaylistIntent.title
        _ = AMRPlayPlaylistIntent.description
        _ = AMRPlayPlaylistIntent.openAppWhenRun

        _ = AMRDSPPresetIntentOption.typeDisplayRepresentation
        #expect(AMRDSPPresetIntentOption.caseDisplayRepresentations.count == 6)

        // Default initializers
        let defaultSetAmp = AMRSetAmpPowerIntent()
        #expect(defaultSetAmp.poweredOn == true)
        let defaultSetVol = AMRSetVolumeIntent()
        #expect(defaultSetVol.volume == 30)
        let defaultSelDsp = AMRSelectDSPPresetIntent()
        #expect(defaultSelDsp.preset == .passthrough)
        let defaultPlayPl = AMRPlayPlaylistIntent()
        #expect(defaultPlayPl.playlistName.isEmpty)

        let (store, transport) = await makeConnectedStore()
        defer { AMRPlaybackIntentDispatcher.shared.onAfterCommandExecuted = nil }

        // Seed DSP presets (passthrough, hq_nos_pcm, dsd128, dsd256, dsd512) + external amp active
        let dsp = DSPSettingsState(
            activePresetId: "builtin_passthrough",
            configuredPresetId: "builtin_passthrough",
            presets: [
                DSPPresetSummary(id: "builtin_passthrough", name: "Bit-Perfect", subtitle: "Direct", mode: "passthrough"),
                DSPPresetSummary(id: "builtin_hq_nos", name: "HQ NOS 768k", subtitle: "NOS PCM", mode: "hq_nos_pcm"),
                DSPPresetSummary(id: "builtin_dsd128", name: "SDM DSD128", subtitle: "DSD128", mode: "sdm_dop", dsdRate: 128),
                DSPPresetSummary(id: "builtin_dsd256", name: "SDM DSD256", subtitle: "DSD256", mode: "sdm_dop", dsdRate: 256),
                DSPPresetSummary(id: "builtin_dsd512", name: "SDM DSD512", subtitle: "DSD512", mode: "sdm_dop", dsdRate: 512)
            ],
            mode: "passthrough",
            dsdRate: 256,
            isRunning: true,
            usbDacAvailable: true,
            supportsNosPcm: true,
            supportsDsdDop: true,
            maxDsdRate: 512
        )
        await transport.emit(.dspSettingsUpdated(dsp))
        await transport.emit(.statusUpdated(PlayerStatus(
            playerState: "playing",
            volume: 50,
            audioQuality: "ALAC 24/192",
            ampVolumeControlEnabled: true,
            ampVolume: 40,
            ampMaxVolume: 80,
            ampConnected: true,
            ampPoweredOn: true
        )))
        try await Task.sleep(for: .milliseconds(60))

        var callbackHits = 0
        AMRPlaybackIntentDispatcher.shared.bind(to: store)
        AMRPlaybackIntentDispatcher.shared.onAfterCommandExecuted = { _ in
            callbackHits += 1
        }

        _ = try await AMRToggleVoiceDuckingIntent().perform()
        _ = try await AMRToggleStopAfterTrackIntent().perform()
        _ = try await AMRToggleAmpPowerIntent().perform()
        _ = try await AMRCycleDSPPresetIntent().perform()
        _ = try await AMRSetAmpPowerIntent(poweredOn: false).perform()
        _ = try await AMRSetVolumeIntent(volume: 35).perform()
        for opt: AMRDSPPresetIntentOption in [.passthrough, .hqNos, .dsd128, .dsd256, .dsd512, .cycle] {
            _ = try await AMRSelectDSPPresetIntent(preset: opt).perform()
        }
        _ = try await AMRPlayPlaylistIntent(playlistName: "Late Night Jazz").perform()
        _ = try await AMRPlayPlaylistIntent(playlistName: "Audiophile").perform()
        _ = try await AMRPlayPlaylistIntent(playlistName: "   ").perform()

        #expect(callbackHits >= 14)

        // Also test empty-presets passthrough fallback in executeSelectDSPPresetIntent
        await transport.emit(.dspSettingsUpdated(DSPSettingsState(presets: [], mode: "passthrough")))
        try await Task.sleep(for: .milliseconds(40))
        await store.executeSelectDSPPresetIntent(option: .passthrough)
        await store.executeSelectDSPPresetIntent(option: .hqNos)

        let actions = await transport.actionNames()
        #expect(actions.contains("set_amp_power"))
        #expect(actions.contains("select_dsp_preset"))
        #expect(actions.contains("set_stop_after_current"))
        #expect(actions.contains("play_playlist"))

        await store.disconnectAndReturnToWelcome()
    }

    // MARK: - 2. AMRWidgetSnapshot & AMRWidgetSnapshotStore

    @Test("AMRWidgetSnapshot covers all badge variants and AMRWidgetSnapshotStore round-trips snapshot + PNG artwork")
    func widgetSnapshotAndStoreFullCoverage() {
        let cases: [(String, Bool, Bool, Bool, String)] = [
            ("Native DSD512", true, true, false, "DSD512"),
            ("Native DSD256", true, true, false, "DSD256"),
            ("DoP DSD128", true, true, false, "DSD128"),
            ("DoP DSD64", true, true, false, "DSD64"),
            ("HQ NOS 768 kHz", true, false, false, "768k"),
            ("HQ NOS 705.6 kHz", true, false, false, "705k"),
            ("PCM 384 kHz", true, false, false, "384k"),
            ("PCM 352.8 kHz", true, false, false, "352k"),
            ("ALAC 24/192", true, false, false, "24/192"),
            ("ALAC 24/176.4", true, false, false, "24/176"),
            ("ALAC 24/96", true, false, false, "24/96"),
            ("ALAC 24/88.2", true, false, false, "24/88"),
            ("PCM 48 kHz", false, false, false, "48k"),
            ("CD 44.1 kHz", false, false, false, "44.1k"),
            ("ALAC", false, false, false, "ALAC"),
            ("FLAC", false, false, false, "FLAC"),
            ("Lossless", false, false, false, "LOSSLESS"),
            ("VeryLongCustomFormatName", false, false, false, "VeryLongCu"),
            ("", false, true, false, "DSD"),
            ("", false, false, true, "SDM"),
            ("", true, false, false, "Hi-Res"),
            ("", false, false, false, "AMR")
        ]

        for (label, hiRes, dsd, sdm, expected) in cases {
            let snap = AMRWidgetSnapshot(
                trackTitle: "Track",
                artist: "Artist",
                isPlaying: true,
                qualityLabel: label,
                isHiRes: hiRes,
                isDSD: dsd,
                isSDMLink: sdm
            )
            #expect(snap.compactFormatBadge == expected)
            #expect(snap.hasTrack == true)
        }

        let emptySnap = AMRWidgetSnapshot(trackTitle: "   ")
        #expect(emptySnap.hasTrack == false)

        let savedSnap = AMRWidgetSnapshot(
            trackTitle: "Money",
            artist: "Pink Floyd",
            album: "DSOTM",
            isPlaying: true,
            qualityLabel: "DSD256",
            isHiRes: true,
            isDSD: true,
            volume: 55,
            isExternalAmpActive: true,
            ampPoweredOn: true,
            hostName: "Studio Mac"
        )
        AMRWidgetSnapshotStore.save(savedSnap, reloadTimelines: false)
        let loaded = AMRWidgetSnapshotStore.load()
        #expect(loaded?.trackTitle == "Money")
        #expect(loaded?.dedupSignature == savedSnap.dedupSignature)

        let pngData = makeTinyPNGData(width: 64, height: 64)
        #expect(!pngData.isEmpty)
        AMRWidgetSnapshotStore.saveArtworkData(pngData, reloadTimelines: false)
        let loadedArt = AMRWidgetSnapshotStore.loadArtworkData()
        #expect(loadedArt != nil && !(loadedArt?.isEmpty ?? true))

        AMRWidgetSnapshotStore.saveArtworkData(nil, reloadTimelines: false)
        #expect(AMRWidgetSnapshotStore.loadArtworkData() == nil)

        AMRWidgetSnapshotStore.clear(reloadTimelines: false)
        #expect(AMRWidgetSnapshotStore.load() == nil)
    }

    // MARK: - 3. AMRSessionStore Library Broadcasts, Optimistic Sync, Rollbacks & Bulk Album Enqueue

    @Test("AMRSessionStore handles library_changed broadcasts, optimistic add/remove rollbacks, and album enqueue")
    @MainActor
    func librarySyncBroadcastsRollbacksAndAlbumEnqueue() async throws {
        let (store, transport) = await makeConnectedStore()

        let trackA = TrackInfo(
            id: "cat-101",
            numericId: 101,
            name: "Us and Them",
            artist: "Pink Floyd",
            album: "The Dark Side of the Moon",
            artworkUrl: "/api/art/101",
            isLocal: false,
            inLibrary: false,
            catalogId: "cat-101"
        )
        let albumA = AlbumInfo(
            id: "alb-101",
            name: "The Dark Side of the Moon",
            artist: "Pink Floyd",
            artwork: "/api/art/alb101",
            tracks: [trackA]
        )
        let playlistA = PlaylistInfo(name: "Evening Reference", trackCount: 5, id: "pl-101", catalogId: "pl.u-101", isLocal: true)
        let protectedPl = PlaylistInfo(name: "Library", id: "pl-sys", isLocal: true)

        // Seed playing track + playlistTracksByKey + albums + artists
        await transport.emit(.statusUpdated(PlayerStatus(playerState: "playing", volume: 45, track: trackA)))
        await transport.emit(.playlistTracksLoaded(PlaylistTracksResponse(playlist: "Evening Reference", id: "pl-101", tracks: [trackA])))
        await transport.emit(.albumsLoaded([albumA]))
        await transport.emit(.playlistsLoaded([playlistA, protectedPl]))
        try await Task.sleep(for: .milliseconds(60))

        // 1. trackAddedToLibrary broadcast marks playerStatus.track + playlistTracksByKey + songs + recentTracks
        await transport.emit(.trackAddedToLibrary(trackA))
        try await Task.sleep(for: .milliseconds(60))
        #expect(store.isTrackInLibrary(trackA) == true)
        #expect(store.playerStatus.track?.inLibrary == true)

        // 2. libraryChanged broadcasts for track, album, artist, playlist, error, and unknown
        await transport.emit(.libraryChanged(LibraryChangeEvent(status: "error", type: "track", id: "cat-101", name: "Us and Them")))
        await transport.emit(.libraryChanged(LibraryChangeEvent(status: "ok", type: "track", deletedCount: 1, id: "cat-101", name: "Us and Them", artist: "Pink Floyd", album: "The Dark Side of the Moon")))
        try await Task.sleep(for: .milliseconds(60))
        #expect(store.playerStatus.track?.inLibrary == false)

        await transport.emit(.trackAddedToLibrary(trackA))
        await transport.emit(.albumsLoaded([albumA]))
        try await Task.sleep(for: .milliseconds(40))
        await transport.emit(.libraryChanged(LibraryChangeEvent(status: "ok", type: "album", deletedCount: 1, id: "alb-101", name: "The Dark Side of the Moon", artist: "Pink Floyd")))
        try await Task.sleep(for: .milliseconds(60))
        #expect(store.albums.isEmpty)

        await transport.emit(.trackAddedToLibrary(trackA))
        await transport.emit(.albumsLoaded([albumA]))
        try await Task.sleep(for: .milliseconds(40))
        await transport.emit(.libraryChanged(LibraryChangeEvent(status: "ok", type: "artist", deletedCount: 1, name: "Pink Floyd", artist: "Pink Floyd")))
        try await Task.sleep(for: .milliseconds(60))
        #expect(store.playerStatus.track?.inLibrary == false)

        await transport.emit(.playlistsLoaded([playlistA]))
        try await Task.sleep(for: .milliseconds(40))
        await transport.emit(.libraryChanged(LibraryChangeEvent(status: "ok", type: "playlist", playlistDeleted: true, id: "pl-101", catalogId: "pl.u-101", name: "Evening Reference")))
        await transport.emit(.libraryChanged(LibraryChangeEvent(status: "ok", type: "unknown_kind")))
        try await Task.sleep(for: .milliseconds(60))

        // 3. addToLibrary: server status=error rollback & thrown error rollback
        await transport.setResponse(#"{"status":"error","message":"Cloud busy"}"#, for: "add_to_library")
        await store.addToLibrary(trackA)
        #expect(store.toastMessage == "Cloud busy")
        #expect(store.playerStatus.track?.inLibrary == false)

        await transport.setFail("add_to_library", fail: true)
        await store.addToLibrary(trackA)
        #expect(store.playerStatus.track?.inLibrary == false)
        await transport.setFail("add_to_library", fail: false)
        await transport.setResponse(#"{"status":"ok"}"#, for: "add_to_library")

        // 4. removeFromLibrary: deleted_count=0, throw, and ok
        await transport.setResponse(#"{"status":"ok","deleted_count":0,"message":"Not found"}"#, for: "remove_from_library")
        await store.removeFromLibrary(trackA)
        #expect(store.toastMessage == "Not found")

        await transport.setFail("remove_from_library", fail: true)
        await store.removeFromLibrary(trackA)
        await transport.setFail("remove_from_library", fail: false)
        await transport.setResponse(#"{"status":"ok","deleted_count":1}"#, for: "remove_from_library")
        await store.removeFromLibrary(trackA)

        // 5. addAlbumToLibrary & removeAlbumFromLibrary (ok, error ack, throw)
        await transport.setResponse(#"{"status":"error","message":"Album failed"}"#, for: "add_playlist_to_library")
        await store.addAlbumToLibrary(albumA)
        #expect(store.toastMessage == "Album failed")
        await transport.setFail("add_playlist_to_library", fail: true)
        await store.addAlbumToLibrary(albumA)
        await transport.setFail("add_playlist_to_library", fail: false)
        await transport.setResponse(#"{"status":"ok"}"#, for: "add_playlist_to_library")
        await store.addAlbumToLibrary(albumA, tracks: [trackA])

        await transport.setResponse(#"{"status":"error","deleted_count":0}"#, for: "remove_from_library")
        await store.removeAlbumFromLibrary(albumA)
        await transport.setFail("remove_from_library", fail: true)
        await store.removeAlbumFromLibrary(albumA)
        await transport.setFail("remove_from_library", fail: false)
        await transport.setResponse(#"{"status":"ok","deleted_count":1}"#, for: "remove_from_library")
        await store.removeAlbumFromLibrary(albumA)

        // 6. addCatalogPlaylistToLibrary & removePlaylistFromLibrary & removeArtistFromLibrary
        await store.addCatalogPlaylistToLibrary(playlistA, tracks: nil)
        await transport.setResponse(#"{"status":"error","message":"Pl add fail"}"#, for: "add_playlist_to_library")
        await store.addCatalogPlaylistToLibrary(playlistA, tracks: [trackA])
        await transport.setFail("add_playlist_to_library", fail: true)
        await store.addCatalogPlaylistToLibrary(playlistA, tracks: [trackA])
        await transport.setFail("add_playlist_to_library", fail: false)
        await transport.setResponse(#"{"status":"ok"}"#, for: "add_playlist_to_library")

        await store.removePlaylistFromLibrary(protectedPl)
        #expect(store.bannerError != nil)
        await transport.setResponse(#"{"status":"error","message":"Protected"}"#, for: "remove_from_library")
        await store.removePlaylistFromLibrary(playlistA)
        await transport.setFail("remove_from_library", fail: true)
        await store.removePlaylistFromLibrary(playlistA)
        await transport.setFail("remove_from_library", fail: false)
        await transport.setResponse(#"{"status":"ok","deleted_count":1}"#, for: "remove_from_library")
        await store.removePlaylistFromLibrary(playlistA)

        await transport.setResponse(#"{"status":"error","deleted_count":0}"#, for: "remove_from_library")
        await store.removeArtistFromLibrary(artist: "Pink Floyd", id: "art-1")
        await transport.setFail("remove_from_library", fail: true)
        await store.removeArtistFromLibrary(artist: "Pink Floyd", id: "art-1")
        await transport.setFail("remove_from_library", fail: false)
        await transport.setResponse(#"{"status":"ok","deleted_count":1}"#, for: "remove_from_library")
        await store.removeArtistFromLibrary(artist: "Pink Floyd", id: "art-1")

        // 7. saveQueueToPlaylist & savePlaylistToLibrary (ok with resolved name, error ack, throw)
        await transport.setResponse(#"{"status":"ok","playlist":"Resolved Queue Name"}"#, for: "save_queue_to_playlist")
        await store.saveQueueToPlaylist(name: "My Queue", tracks: [trackA])
        await transport.setResponse(#"{"status":"error","message":"Queue save err"}"#, for: "save_queue_to_playlist")
        await store.saveQueueToPlaylist(name: "My Queue", tracks: [trackA])
        await transport.setFail("save_queue_to_playlist", fail: true)
        await store.saveQueueToPlaylist(name: "My Queue", tracks: [trackA])

        await transport.setResponse(#"{"status":"ok"}"#, for: "add_playlist_to_library")
        await store.savePlaylistToLibrary(name: "AI Mix", tracks: [trackA])
        await transport.setResponse(#"{"status":"error","message":"Save mix err"}"#, for: "add_playlist_to_library")
        await store.savePlaylistToLibrary(name: "AI Mix", tracks: [trackA])
        await transport.setFail("add_playlist_to_library", fail: true)
        await store.savePlaylistToLibrary(name: "AI Mix", tracks: [trackA])

        // 8. enqueueAlbumNext & enqueueAlbumLast (both preloaded & fetchAlbumDetail fallback)
        await store.enqueueAlbumNext(albumA)
        await store.enqueueAlbumLast(albumA)

        let stubAlbum = AlbumInfo(id: "alb-fetch-2", name: "Wish You Were Here", artist: "Pink Floyd", artwork: "/api/art/wywh")
        let detailJSON = #"{"id":"alb-fetch-2","name":"Wish You Were Here","artist":"Pink Floyd","tracks":[{"id":"t-wywh","name":"Shine On","artist":"","album":""}]}"#
        await transport.setResponse(detailJSON, for: "get_album_detail")
        await store.enqueueAlbumNext(stubAlbum)
        await store.enqueueAlbumLast(stubAlbum)

        // Empty album fallback (no-op)
        await transport.setResponse(#"{"id":"alb-empty","name":"Empty","artist":"X","tracks":[]}"#, for: "get_album_detail")
        await store.enqueueAlbumNext(AlbumInfo(id: "alb-empty", name: "Empty", artist: "X"))

        // 9. Unauthorized deviceAuthUpdated clears ampWarmingUp
        await transport.emit(.statusUpdated(PlayerStatus(playerState: "playing", track: trackA, ampVolumeControlEnabled: true, ampConnected: true, ampWarmingUp: true, ampWarmupRemainingSec: 5)))
        try await Task.sleep(for: .milliseconds(40))
        await transport.emit(.deviceAuthUpdated(ClientDeviceAuth(deviceId: "d", shortId: "D1", deviceName: "Test", authorized: false, removed: true)))
        try await Task.sleep(for: .milliseconds(40))
        #expect(store.playerStatus.ampWarmingUp == false)

        await store.disconnectAndReturnToWelcome()
    }

    // MARK: - 4. Sleep Timer End-to-End Completion (End of Track, End of Album, Auto Amp Standby)

    @Test("Sleep Timer completes cleanly on End of Track and End of Album with optional Amp Standby")
    @MainActor
    func sleepTimerCompletionWithAmpStandby() async throws {
        let (store, transport) = await makeConnectedStore()
        store.sleepTimerAmpStandbyEnabled = true

        let track1 = TrackInfo(id: "s1", name: "Track 1", artist: "Artist A", album: "Album One")
        let track2 = TrackInfo(id: "s2", name: "Track 2", artist: "Artist B", album: "Album Two")

        // 1. End of Track: playing -> stopped triggers finishSleepTimerPlayback + amp Standby
        await transport.emit(.statusUpdated(PlayerStatus(
            playerState: "playing",
            volume: 50,
            track: track1,
            ampVolumeControlEnabled: true,
            ampVolume: 40,
            ampConnected: true,
            ampPoweredOn: true
        )))
        try await Task.sleep(for: .milliseconds(50))

        await store.startSleepTimerEndOfTrack()
        #expect(store.sleepTimerMode == .endOfTrack)
        await transport.clearHistory()

        await transport.emit(.statusUpdated(PlayerStatus(
            playerState: "stopped",
            volume: 50,
            track: track1,
            ampVolumeControlEnabled: true,
            ampVolume: 40,
            ampConnected: true,
            ampPoweredOn: true
        )))
        try await Task.sleep(for: .milliseconds(450))
        #expect(store.sleepTimerMode == .off)
        let afterTrackActions = await transport.actionNames()
        #expect(afterTrackActions.contains("set_amp_power"))

        // 2. End of Album: playing -> stopped completes sleep timer cleanly
        await transport.emit(.statusUpdated(PlayerStatus(playerState: "playing", volume: 50, track: track1)))
        try await Task.sleep(for: .milliseconds(50))
        store.startSleepTimerEndOfAlbum()
        await transport.emit(.statusUpdated(PlayerStatus(playerState: "stopped", volume: 50, track: track1)))
        try await Task.sleep(for: .milliseconds(450))
        #expect(store.sleepTimerMode == .off)

        // 3. End of Album: playing Album One -> playing Album Two triggers pause + amp Standby
        await transport.emit(.statusUpdated(PlayerStatus(
            playerState: "playing",
            volume: 50,
            track: track1,
            ampVolumeControlEnabled: true,
            ampVolume: 40,
            ampConnected: true,
            ampPoweredOn: true
        )))
        try await Task.sleep(for: .milliseconds(50))
        store.startSleepTimerEndOfAlbum()
        await transport.clearHistory()

        await transport.emit(.trackChanged(PlayerStatus(
            playerState: "playing",
            volume: 50,
            track: track2,
            ampVolumeControlEnabled: true,
            ampVolume: 40,
            ampConnected: true,
            ampPoweredOn: true
        )))
        try await Task.sleep(for: .milliseconds(450))
        #expect(store.sleepTimerMode == .off)
        let afterAlbumActions = await transport.actionNames()
        #expect(afterAlbumActions.contains("pause"))
        #expect(afterAlbumActions.contains("set_amp_power"))

        // 4. Countdown timer ticks at least once and cancels cleanly
        store.startSleepTimer(minutes: 1)
        try await Task.sleep(for: .milliseconds(1150))
        #expect((store.sleepTimerRemainingSec ?? 60) <= 60)
        store.cancelSleepTimer()
        #expect(store.sleepTimerMode == .off)

        await store.disconnectAndReturnToWelcome()
    }

    // MARK: - 5. Step Volume Fallback, Signal Path Topology Rollback & AI Palette Saliency

    @Test("AMRSessionStore stepVolume 3.0.x fallback, amp offline grace banner, topology save/rollback, and AI palette")
    @MainActor
    func stepVolumeFallbackTopologyRollbackAndPalette() async throws {
        let (store, transport) = await makeConnectedStore()

        // External amp stepVolume with amp_volume & volume acks (requires isVolumeLockedTo100: true)
        await transport.emit(.statusUpdated(PlayerStatus(
            playerState: "playing",
            volume: 100,
            isVolumeLockedTo100: true,
            ampVolumeControlEnabled: true,
            ampVolume: 40,
            ampMaxVolume: 80,
            ampConnected: true,
            ampPoweredOn: true
        )))
        try await Task.sleep(for: .milliseconds(50))

        await transport.setResponse(#"{"amp_volume":43,"amp_muted":false}"#, for: "step_volume")
        await store.stepVolume(by: 3)
        #expect(store.playerStatus.ampVolume == 43)

        await transport.setResponse(#"{"volume":41,"amp_muted":true}"#, for: "step_volume")
        await store.stepVolume(by: -2)
        #expect(store.playerStatus.ampVolume == 41)
        #expect(store.playerStatus.ampMuted == true)

        // Amp offline grace window (no immediate error -> banner appears after 1.3s), then immediate error, then reconnect clear
        await transport.emit(.statusUpdated(PlayerStatus(
            playerState: "playing",
            volume: 100,
            isVolumeLockedTo100: true,
            ampVolumeControlEnabled: true,
            ampVolume: 41,
            ampMaxVolume: 80,
            ampConnected: false,
            ampPoweredOn: true
        )))
        try await Task.sleep(for: .milliseconds(1450))
        #expect(store.isAmpOfflineBannerVisible == true)

        await transport.emit(.statusUpdated(PlayerStatus(
            playerState: "playing",
            volume: 100,
            isVolumeLockedTo100: true,
            ampVolumeControlEnabled: true,
            ampVolume: 41,
            ampMaxVolume: 80,
            ampConnected: false,
            ampPoweredOn: true,
            ampReconnectAttempt: 2
        )))
        try await Task.sleep(for: .milliseconds(40))
        #expect(store.isAmpOfflineBannerVisible == true)

        await transport.emit(.statusUpdated(PlayerStatus(
            playerState: "playing",
            volume: 40,
            isVolumeLockedTo100: false,
            ampVolumeControlEnabled: false
        )))
        try await Task.sleep(for: .milliseconds(50))
        #expect(store.isAmpOfflineBannerVisible == false)

        // Force step_volume RPC error so AMR 3.0.x fallback (`set_volume`) executes
        await transport.setFail("step_volume", fail: true)
        await store.stepVolume(by: 3)
        let actions = await transport.actionNames()
        #expect(actions.contains("set_volume"))

        // Signal Path Topology: success + reset + error rollback + permission denied
        var customTopo = SignalPathTopologyConfig()
        customTopo.dacNameOverride = "Denafrips Terminator"
        await transport.setResponse(#"{"dac_name_override":"Denafrips Terminator"}"#, for: "set_signal_path_topology")
        let savedOk = await store.saveSignalPathTopology(customTopo)
        #expect(savedOk == true)
        #expect(store.signalPathTopology.dacNameOverride == "Denafrips Terminator")

        await transport.setResponse(#"{}"#, for: "set_signal_path_topology")
        await store.resetSignalPathTopology()

        await transport.setFail("set_signal_path_topology", fail: true)
        let rollbackOk = await store.saveSignalPathTopology(customTopo)
        #expect(rollbackOk == false)
        #expect(store.signalPathTopology.dacNameOverride.isEmpty)

        // Permission-denied branch
        await transport.emit(.deviceAuthUpdated(ClientDeviceAuth(
            deviceId: "d",
            shortId: "D1",
            deviceName: "Wave5",
            authorized: true,
            allowDACSelection: false
        )))
        try await Task.sleep(for: .milliseconds(40))
        let deniedOk = await store.saveSignalPathTopology(customTopo)
        #expect(deniedOk == false)

        // Hydrated serverInfo with available update (AMR 3.0.x fallback when get_software_update_status is unavailable)
        let infoTransport = Wave5MockTransport()
        await infoTransport.setFail("get_software_update_status", fail: true)
        await infoTransport.setResponse(
            #"{"version":"3.1.0","primary_url":"http://192.168.1.99:8080","platform":"macOS","update_available":true,"latest_version":"3.2.0"}"#,
            for: "get_info"
        )
        let infoDir = FileManager.default.temporaryDirectory.appendingPathComponent("amr-w5-info-\(UUID().uuidString)")
        let infoStore = AMRSessionStore(
            deviceName: "Wave5 Info iPhone",
            deviceType: .mobile,
            identityStore: .inMemory(),
            hostProfileStore: .inMemory(),
            libraryCacheStore: LibraryCacheStore(baseDirectoryURL: infoDir),
            transportFactory: { _ in infoTransport }
        )
        let infoHost = HostProfile(id: "w5-info-host", displayName: "Studio Mac", host: "192.168.1.99", port: 8080)
        await infoStore.connect(to: infoHost, inviteToken: nil)
        try await Task.sleep(for: .milliseconds(160))
        #expect(infoStore.softwareUpdateStatus?.latestVersion == "3.2.0")
        await infoStore.disconnectAndReturnToWelcome()

        // AIArtworkPaletteExtractor with a real multi-color 64x64 PNG exercises full Vision/grid pipeline
        let png = makeTinyPNGData(width: 64, height: 64)
        let palette = await AIArtworkPaletteExtractor().extractAmbientRGB(from: png, cacheKey: "w5-png")
        #expect(!palette.isEmpty)

        await store.disconnectAndReturnToWelcome()
    }

    // MARK: - 5b. AudioOutputDevice Localized Capability Subtitles

    @Test("AudioOutputDevice.localizedCapabilitySubtitle covers SDM-Link, UPnP Native DSD, DLNA, and local CoreAudio DACs")
    func audioOutputDeviceLocalizedCapabilitySubtitles() {
        let sdmNative = AudioOutputDevice(
            id: 1,
            uid: "sdm-1",
            name: "RPi Holo",
            maxDSDRate: 512,
            maxSampleRate: 768_000,
            supportsNativeDSD: true,
            preferredDSDContainer: "dsd_u32_be",
            isSDMLink: true,
            sdmLinkTransport: "tcp"
        )
        #expect(sdmNative.localizedCapabilitySubtitle.contains("SDM-Link v1"))
        #expect(sdmNative.localizedCapabilitySubtitle.contains("DSD512"))
        #expect(sdmNative.localizedCapabilitySubtitle.contains("DSD_U32_BE"))

        let sdmPcm = AudioOutputDevice(
            id: 2,
            uid: "sdm-2",
            name: "RPi PCM",
            maxSampleRate: 384_000,
            supportsNativeDSD: false,
            preferredDSDContainer: "s32_le",
            isSDMLink: true,
            sdmLinkTransport: "udp"
        )
        #expect(sdmPcm.localizedCapabilitySubtitle.contains("PCM 384 kHz"))

        let upnpNative = AudioOutputDevice(
            id: 3,
            uid: "upnp-1",
            name: "Lumin U2",
            type: "dlna",
            transportProtocol: "upnp_native_dsd",
            maxDSDRate: 256,
            supportsNativeDSD: true,
            preferredDSDContainer: "dff",
            isNetwork: true
        )
        #expect(upnpNative.localizedCapabilitySubtitle.contains("Native DSD256"))

        let dlnaWithRate = AudioOutputDevice(
            id: 4,
            uid: "dlna-1",
            name: "WiiM Pro",
            type: "dlna",
            transportProtocol: "dlna",
            maxSampleRate: 192_000,
            isNetwork: true
        )
        #expect(dlnaWithRate.localizedCapabilitySubtitle == "DLNA / UPnP · PCM 192 kHz")

        let dlnaPlain = AudioOutputDevice(
            id: 5,
            uid: "dlna-2",
            name: "DLNA Renderer",
            type: "dlna",
            isNetwork: true
        )
        #expect(dlnaPlain.localizedCapabilitySubtitle == "DLNA / UPnP")

        let localWhole = AudioOutputDevice(
            id: 6,
            uid: "usb-1",
            name: "Denafrips Ares",
            currentSampleRate: 96_000,
            availableSampleRates: [44_100, 48_000, 96_000, 192_000],
            isUSB: true
        )
        #expect(localWhole.localizedCapabilitySubtitle.contains("96 kHz"))
        #expect(localWhole.localizedCapabilitySubtitle.contains("Bit-Perfect"))

        let localFrac = AudioOutputDevice(
            id: 7,
            uid: "usb-2",
            name: "Mac Studio",
            currentSampleRate: 44_100,
            availableSampleRates: [44_100]
        )
        #expect(localFrac.localizedCapabilitySubtitle.contains("44.1 kHz"))
    }

    // MARK: - 6. AMRHTTPClient Redirect Sanitization & Non-ASCII URL Encoding

    @Test("AMRHTTPClient strips device auth headers on cross-origin 302 redirects and encodes non-ASCII paths")
    func httpClientRedirectSanitizationAndPercentEncoding() async throws {
        // Start a tiny local loopback HTTP server returning 302 from /redirect to http://localhost:<port>/echo
        // (127.0.0.1 -> localhost is cross-origin by host string, triggering header stripping!)
        let listener = try NWListener(using: .tcp, on: .any)
        let queue = DispatchQueue(label: "amr.w5.http.redirect.test")
        let capturedEchoHeaders = LockedStringBox()
        let portReady = AsyncStream<UInt16> { cont in
            listener.stateUpdateHandler = { state in
                if case .ready = state, let p = listener.port?.rawValue {
                    cont.yield(p)
                    cont.finish()
                }
            }
        }

        listener.newConnectionHandler = { conn in
            conn.start(queue: queue)
            conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                let req = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                let firstLine = req.split(separator: "\r\n").first.map(String.init) ?? ""
                let p = listener.port?.rawValue ?? 80
                let response: String
                if firstLine.contains("/redirect") {
                    response = "HTTP/1.1 302 Found\r\nLocation: http://localhost:\(p)/echo\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                } else {
                    capturedEchoHeaders.set(req)
                    let body = #"{"ok":true}"#
                    response = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                }
                conn.send(content: Data(response.utf8), completion: .contentProcessed { _ in
                    conn.cancel()
                })
            }
        }
        listener.start(queue: queue)
        defer { listener.cancel() }

        var boundPort: UInt16 = 0
        for await p in portReady { boundPort = p; break }
        #expect(boundPort > 0)

        let profile = HostProfile(id: "redir-host", displayName: "Loopback", host: "127.0.0.1", port: Int(boundPort))
        let res = try await AMRHTTPClient.shared.fetchData(
            profile: profile,
            pathAndQuery: "/redirect",
            deviceId: "dev-123",
            deviceSecret: "top-secret-token"
        )
        #expect(String(data: res, encoding: .utf8)?.contains("ok") == true)
        let echoed = capturedEchoHeaders.get()
        #expect(!echoed.contains("top-secret-token"))
        #expect(!echoed.contains("dev-123"))

        // Non-ASCII / unescaped braces+pipes query exercises percentEncodedURL fallback path cleanly
        let encodedRes = try await AMRHTTPClient.shared.fetchData(
            profile: profile,
            pathAndQuery: #"/echo?q={"artist":"Пинк Флойд"}|1973"#,
            deviceId: "dev-123",
            deviceSecret: "secret"
        )
        #expect(String(data: encodedRes, encoding: .utf8)?.contains("ok") == true)
    }
}

private final class LockedStringBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: String = ""
    func set(_ newValue: String) { lock.withLock { value = newValue } }
    func get() -> String { lock.withLock { value } }
}
