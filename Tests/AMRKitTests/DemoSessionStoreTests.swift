import AMRKit
import CoreGraphics
import Foundation
import Testing

@MainActor
@Suite("AMRSessionStore & App Store Demo Mode")
struct DemoSessionStoreTests {
    private func makeIsolatedStore() -> AMRSessionStore {
        let tempCache = FileManager.default.temporaryDirectory
            .appendingPathComponent("AMRSessionTests-\(UUID().uuidString)", isDirectory: true)
        return AMRSessionStore(
            deviceName: "Test iPhone",
            deviceType: .mobile,
            identityStore: .inMemory(),
            hostProfileStore: .inMemory(),
            libraryCacheStore: LibraryCacheStore(baseDirectoryURL: tempCache)
        )
    }

    @Test("First launch with no saved host stays on Welcome without auto-starting Bonjour")
    func firstLaunchStaysOnWelcome() async {
        let store = makeIsolatedStore()
        await store.bootstrapOnLaunch()

        #expect(store.isInitialStartupComplete == true)
        #expect(store.shouldShowWelcome == true)
        #expect(store.bonjourService.state == .idle)
        #expect(store.connectionState == .disconnected)
    }

    @Test("Demo Mode hydrates catalog, enforces ampMaxVolume, and exits cleanly")
    func demoModeLifecycle() async throws {
        let store = makeIsolatedStore()
        await store.bootstrapOnLaunch()
        await store.startDemoMode()

        #expect(store.isDemoMode == true)
        #expect(store.shouldShowWelcome == false)
        #expect(store.playerStatus.track?.name == "Midnight in Kyoto")
        #expect(!store.playlists.isEmpty)
        #expect(!store.albums.isEmpty)
        #expect(!store.stations.isEmpty)
        #expect(store.audioDevices?.devices.count == 3)
        #expect(store.audioDevices?.devices.contains(where: \.isSDMLink) == true)

        // Volume must clamp to ampMaxVolume (85 in DemoAMRTransport)
        await store.setVolume(120)
        #expect(store.playerStatus.effectiveVolume == 85)

        // Switching DSP preset updates DSPSettingsState
        await store.selectDSPPreset(name: "builtin_dsd256_sacd")
        try await Task.sleep(for: .milliseconds(50))
        #expect(store.dspSettings?.activePresetId == "builtin_dsd256_sacd")
        #expect(store.playerStatus.isBitPerfect == false)

        // Switching back to Bit-Perfect Passthrough & toggling Mastering/DRC
        await store.selectDSPPreset(name: "Bit-Perfect Passthrough")
        await store.setMasteringDeclipMode("auto")
        await store.setLateNightDRCMode("gentle")
        try await Task.sleep(for: .milliseconds(50))
        #expect(store.masteringRestoration?.declipMode == "auto")
        #expect(store.lateNightDRC?.mode == "gentle")

        // Album inspection & AI track vibe work offline
        let firstAlbum = try #require(store.albums.first)
        let fetchedAlbum = try await store.fetchAlbumDetail(for: firstAlbum)
        #expect(!(fetchedAlbum.tracks ?? []).isEmpty)

        let track = try #require(store.playerStatus.track)
        let aiVibe = try await store.curateAIFromTrack(track, autoPlay: true)
        #expect(!aiVibe.songs.isEmpty)

        // Search & Booklet work offline
        let searchResp = try await store.search(query: "Kenji", scope: "all", requestId: 1)
        #expect(searchResp.songs.first?.artist == "Kenji Sato Trio")
        #expect(searchResp.albums.first?.name == "Blue Note Tokyo Sessions")
        #expect(searchResp.artists.first?.name == "Kenji Sato Trio")
        let playlistsOnly = try await store.search(query: "Reference", scope: "playlists", requestId: 2)
        #expect(playlistsOnly.songs.isEmpty)
        #expect(playlistsOnly.playlists.first?.name == "Audiophile Reference 24/192")

        let booklet = try await store.fetchBooklet(albumId: "demo-album-1")
        #expect(booklet.hasBooklet == true)

        // Exiting demo returns cleanly to Welcome without polluting savedProfiles
        await store.exitDemoMode()
        #expect(store.isDemoMode == false)
        #expect(store.shouldShowWelcome == true)
        #expect(store.savedProfiles.isEmpty)
    }

    @Test("AIArtworkPaletteExtractor generates 4 cover colors and updates AMRSessionStore")
    func aiPaletteExtractionFromCoverArtwork() async throws {
        let size = 64
        var rgba = [UInt8](repeating: 255, count: size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let idx = (y * size + x) * 4
                if x < size / 2 && y < size / 2 {
                    rgba[idx] = 225; rgba[idx + 1] = 40; rgba[idx + 2] = 75
                } else if x >= size / 2 && y < size / 2 {
                    rgba[idx] = 35; rgba[idx + 1] = 145; rgba[idx + 2] = 235
                } else {
                    rgba[idx] = 230; rgba[idx + 1] = 165; rgba[idx + 2] = 45
                }
            }
        }
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try #require(CGContext(
            data: &rgba,
            width: size,
            height: size,
            bitsPerComponent: 8,
            bytesPerRow: size * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let cgImage = try #require(ctx.makeImage())

        let palette = await AIArtworkPaletteExtractor.shared.extractAmbientRGB(from: cgImage, cacheKey: "unit-test-cover")
        #expect(palette.count == 4)
        for color in palette {
            #expect(color.count == 3)
            #expect(color.allSatisfy { (0...255).contains($0) })
        }

        let store = makeIsolatedStore()
        await store.bootstrapOnLaunch()
        await store.startDemoMode()
        let currentArt = try #require(store.playerStatus.track?.artworkUrl)
        await store.extractLocalVisionPaletteIfNeeded(from: cgImage, artworkPath: currentArt)
        #expect(store.ambientRGB == palette)
    }

    @Test("Booklet availability hides button state when switching to a release without a booklet")
    func bookletAvailabilityTracksCurrentRelease() async throws {
        let store = makeIsolatedStore()
        await store.bootstrapOnLaunch()
        await store.startDemoMode()
        try await Task.sleep(for: .milliseconds(80))
        #expect(store.hasCurrentTrackBooklet == true)

        // Track 2 belongs to the same album (Blue Note Tokyo Sessions), so booklet stays available
        await store.nextTrack()
        try await Task.sleep(for: .milliseconds(80))
        #expect(store.hasCurrentTrackBooklet == true)

        // Track 3 switches to Acoustic Mirror (no demo booklet), so button state clears
        await store.nextTrack()
        try await Task.sleep(for: .milliseconds(80))
        #expect(store.hasCurrentTrackBooklet == false)
        #expect(store.currentTrackBooklet == nil)
    }

    @Test("Booklet cache lookup skips requests without album or id")
    func emptyAlbumBookletLookupReturnsNil() async {
        let store = makeIsolatedStore()
        await store.bootstrapOnLaunch()
        await store.startDemoMode()
        let result = await store.cachedOrFetchBooklet(albumId: nil, album: "   ", artist: "Artist")
        #expect(result == nil)
    }

    @Test("Volume updates are ignored when system volume is locked without amp control")
    func lockedVolumeIgnoresSetVolume() async {
        let store = makeIsolatedStore()
        #expect(store.playerStatus.isVolumeLockedTo100 == true)
        #expect(store.playerStatus.isExternalAmpActive == false)
        #expect(store.playerStatus.isVolumeControlAvailable == false)

        let initialVolume = store.playerStatus.volume
        await store.setVolume(15)
        #expect(store.playerStatus.volume == initialVolume)
    }

    @Test("Album detail unwraps server envelope and preserves tracks")
    func fetchAlbumDetailUnwrapsEnvelopeAndPreservesTracks() async throws {
        let store = makeIsolatedStore()
        await store.bootstrapOnLaunch()
        await store.startDemoMode()

        let stub = AlbumInfo(
            id: "demo-album-1",
            name: "Blue Note Tokyo Sessions",
            artist: "Kenji Sato Trio",
            artwork: "/assets/stations/jazz.png"
        )
        let detail = try await store.fetchAlbumDetail(for: stub, source: "library")
        #expect(detail.id == "demo-album-1")
        #expect(detail.name == "Blue Note Tokyo Sessions")
        #expect(detail.artist == "Kenji Sato Trio")
        #expect((detail.tracks?.count ?? 0) >= 2)
    }

    @Test("Library artist detail loads albums and tracks without starting radio")
    func libraryArtistDetailLoadsWithoutStartingRadio() async throws {
        let store = makeIsolatedStore()
        await store.bootstrapOnLaunch()
        await store.startDemoMode()

        let detail = try await store.fetchLibraryArtistDetail(artist: "Kenji Sato Trio")
        #expect(detail.artist == "Kenji Sato Trio")
        #expect(!detail.albums.isEmpty)
        #expect(!detail.songs.isEmpty)
        #expect(store.playerStatus.isRadio == false)
    }

    @Test("Queue upcoming, history playback, remove, save, and clear follow AMRMac indices")
    func queueUpcomingAndHistoryActionsWork() async {
        let store = makeIsolatedStore()
        await store.bootstrapOnLaunch()
        await store.startDemoMode()

        let initialUpcoming = store.queue.upcomingTracks
        #expect(initialUpcoming.count >= 3)
        let targetTrack = initialUpcoming[1]

        await store.playQueueIndex(1)
        try? await Task.sleep(for: .milliseconds(80))
        #expect(store.playerStatus.track?.name == targetTrack.name)
        #expect(!store.queue.historyTracks.isEmpty)

        let mostRecentHistory = store.queue.historyTracks[0]
        await store.playHistoryIndex(0)
        try? await Task.sleep(for: .milliseconds(80))
        #expect(store.playerStatus.track?.name == mostRecentHistory.name)

        let upcomingBeforeRemove = store.queue.upcomingTracks.count
        await store.removeQueueIndex(0)
        try? await Task.sleep(for: .milliseconds(80))
        #expect(store.queue.upcomingTracks.count == upcomingBeforeRemove - 1)

        await store.saveQueueToPlaylist(name: "Saved Session Mix", tracks: store.queue.upcomingTracks)
        try? await Task.sleep(for: .milliseconds(80))
        #expect(store.playlists.contains(where: { $0.name == "Saved Session Mix" }))

        await store.clearQueue()
        try? await Task.sleep(for: .milliseconds(80))
        #expect(store.queue.upcomingTracks.isEmpty)
    }

    @Test("Cloud Catalog auth state transitions cleanly in System & Device flow")
    func cloudCatalogAuthorizationLifecycle() async throws {
        let store = makeIsolatedStore()
        await store.bootstrapOnLaunch()
        await store.startDemoMode()

        await store.refreshCloudCatalogAuth(force: true)
        #expect(store.isCloudCatalogAuthorized == true)
        #expect(store.userTokenStatus?.hasUserToken == true)

        let devToken = try await store.fetchAppleMusicDeveloperToken()
        #expect(!devToken.isEmpty)

        let redirectURL = try await store.prepareCloudCatalogAuthRedirectURL()
        #expect(redirectURL.absoluteString.contains("invite=demo-invite-token"))

        try await store.signOutCloudCatalog()
        #expect(store.isCloudCatalogAuthorized == false)
        #expect(store.userTokenStatus?.hasUserToken == false)

        try await store.submitCloudCatalogUserToken("demo-token-reauthorized")
        #expect(store.isCloudCatalogAuthorized == true)
        #expect(store.userTokenStatus?.hasUserToken == true)

        let formatted = AMRLocalization.format("test.tracks_fmt", en: "%d tracks", ru: "%d треков", 12)
        #expect(formatted == "12 tracks" || formatted == "12 треков")
    }

    @Test("Demand-driven RTA polling activates only while consumers are attached and playing")
    func demandDrivenRTAPollingLifecycle() async throws {
        let store = makeIsolatedStore()
        await store.bootstrapOnLaunch()
        await store.startDemoMode()

        #expect(store.isRTAPollingActive == false)
        #expect(store.rtaLevels.count == 32)

        let consumerId = UUID()
        store.setRTAConsumerActive(id: consumerId, active: true)
        #expect(store.isRTAPollingActive == true)

        try await Task.sleep(for: .milliseconds(120))
        #expect(store.rtaLevels.count == 32)
        #expect(store.rtaLevels.contains(where: { $0 > 0.06 }))

        await store.pause()
        try await Task.sleep(for: .milliseconds(40))
        #expect(store.isRTAPollingActive == false)

        await store.play()
        try await Task.sleep(for: .milliseconds(40))
        #expect(store.isRTAPollingActive == true)

        store.setRTAConsumerActive(id: consumerId, active: false)
        #expect(store.isRTAPollingActive == false)
    }

    @Test("Lock screen Live Activity preference persists across session stores and artwork cache decodes data URIs")
    func lockScreenPersistenceAndInlineDataURIArtwork() async throws {
        let sharedHostStore = HostProfileStore.inMemory()
        let tempCache = FileManager.default.temporaryDirectory
            .appendingPathComponent("AMRSessionTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempCache) }

        let firstStore = AMRSessionStore(
            deviceName: "Test iPhone",
            deviceType: .mobile,
            identityStore: .inMemory(),
            hostProfileStore: sharedHostStore,
            libraryCacheStore: LibraryCacheStore(baseDirectoryURL: tempCache)
        )
        await firstStore.bootstrapOnLaunch()
        #expect(firstStore.preferLockScreenControls == true)
        await firstStore.updateLockScreenControls(false)
        #expect(firstStore.preferLockScreenControls == false)

        let secondStore = AMRSessionStore(
            deviceName: "Test iPhone",
            deviceType: .mobile,
            identityStore: .inMemory(),
            hostProfileStore: sharedHostStore,
            libraryCacheStore: LibraryCacheStore(baseDirectoryURL: tempCache)
        )
        await secondStore.bootstrapOnLaunch()
        #expect(secondStore.preferLockScreenControls == false)

        let onePixelPNG = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        let cache = ArtworkCacheManager(diskDirectoryURL: tempCache.appendingPathComponent("art", isDirectory: true))
        let resolved = try await cache.resolveArtwork(for: onePixelPNG)
        if case .imageData(let bytes) = resolved {
            #expect(bytes.count > 20)
        } else {
            Issue.record("Expected inline data URI to resolve to .imageData")
        }
    }
}
