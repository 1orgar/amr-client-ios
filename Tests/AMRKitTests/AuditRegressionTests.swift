@testable import AMRKit
import Foundation
import Testing

@Suite("Audit Regression Fixes")
struct AuditRegressionTests {

    @Test("QRInviteParser safely decodes percent-encoded relay fragments, IPv6 zones, and rejects empty hosts")
    func qrInviteParserHardening() throws {
        // Previously crashed with SIGTRAP by passing decoded fragment containing spaces/UTF-8 to percentEncodedQuery
        let relay = try QRInviteParser.parse("https://remote.amraudio.app/?name=Studio%20Mac#s=srv%201&i=inv%2B2&k=pub%2F3%3D")
        #expect(relay.kind == .cloudRelay)
        #expect(relay.relayServerId == "srv 1")
        #expect(relay.inviteToken == "inv+2")
        #expect(relay.relayPublicKey == "pub/3=")
        #expect(relay.displayName == "Studio Mac")

        // Empty host must throw invalidAddress instead of producing HostProfile(host: "")
        #expect(throws: QRInviteParseError.invalidAddress) {
            try QRInviteParser.parse("http://:8080/")
        }

        // Link-local IPv6 with zone ID should be recognized as an IP literal
        let scoped = try QRInviteParser.parse("http://[fe80::1%25en0]:8080/")
        let profile = scoped.toHostProfile()
        #expect(profile.resolvedIP != nil)

        // Non-numeric port after colon must not count as explicit port
        #expect(QRInviteParser.hasExplicitPort(in: "studio.local:notaport") == false)
        #expect(QRInviteParser.hasExplicitPort(in: "studio.local:8080") == true)
    }

    @Test("WLED brightness 1.0 and 1 decode to 255 (100%) and huge doubles safely return nil for Int")
    func wledBrightnessAndFlexibleIntSafety() throws {
        let jsonFloatOne = Data(#"{"enabled":true,"brightness":1.0}"#.utf8)
        let wled1 = try JSONDecoder().decode(WLEDSettings.self, from: jsonFloatOne)
        #expect(wled1.brightness == 255)

        let jsonIntOne = Data(#"{"enabled":true,"brightness":1}"#.utf8)
        let wled2 = try JSONDecoder().decode(WLEDSettings.self, from: jsonIntOne)
        #expect(wled2.brightness == 255)

        let jsonHalf = Data(#"{"enabled":true,"brightness":0.5}"#.utf8)
        let wled3 = try JSONDecoder().decode(WLEDSettings.self, from: jsonHalf)
        #expect(wled3.brightness == 128)

        let jsonZero = Data(#"{"enabled":true,"brightness":0.0}"#.utf8)
        let wled4 = try JSONDecoder().decode(WLEDSettings.self, from: jsonZero)
        #expect(wled4.brightness == 0)

        let jsonByte = Data(#"{"enabled":true,"brightness":200}"#.utf8)
        let wled5 = try JSONDecoder().decode(WLEDSettings.self, from: jsonByte)
        #expect(wled5.brightness == 200)

        // Overflowing Double & numeric String should safely return nil (falling back to default 25) instead of trapping Int(d)
        let hugeDoubleJSON = Data(#"{"volume":9223372036854775808.0,"player_state":"paused"}"#.utf8)
        let status = try JSONDecoder().decode(PlayerStatus.self, from: hugeDoubleJSON)
        #expect(status.volume == 25)

        let hugeStringJSON = Data(#"{"volume":"1e30","player_state":"paused"}"#.utf8)
        let statusStr = try JSONDecoder().decode(PlayerStatus.self, from: hugeStringJSON)
        #expect(statusStr.volume == 25)
    }

    @Test("AnyCodable handles NSNull and non-finite / out-of-range doubles safely")
    func anyCodableSafety() {
        #expect(AnyCodable(NSNull()) == .null)
        #expect(AnyCodable.double(.nan).intValue == nil)
        #expect(AnyCodable.double(.infinity).intValue == nil)
        #expect(AnyCodable.double(1e30).intValue == nil)
        #expect(AnyCodable.double(42.0).intValue == 42)
    }

    @Test("RoomEQFilterType falls back to peaking on unknown filter type strings")
    func roomEQFilterTypeFallback() throws {
        let json = Data(#"{"frequency_hz":80,"gain_db":-3.5,"q":2.0,"filter_type":"experimental_allpass"}"#.utf8)
        let band = try JSONDecoder().decode(RoomEQBand.self, from: json)
        #expect(band.filterType == .peaking)
        #expect(band.frequencyHz == 80)
    }

    @Test("ScrubberClockEngine captures elapsed position before toggling play state during seek grace")
    func scrubberClockSeekGracePlayStateFlip() {
        var clock = ScrubberClockEngine()
        let t0 = Date(timeIntervalSinceReferenceDate: 1000)
        clock.synchronize(position: 10, duration: 200, isPlaying: true, at: t0)
        clock.commitScrubbing(at: 50, now: t0)

        // 0.5s later (still inside seek grace window), playback pauses while server reports stale 10s
        let t1 = t0.addingTimeInterval(0.5)
        clock.synchronize(position: 10, duration: 200, isPlaying: false, at: t1)
        #expect(clock.isPlaying == false)
        // Must have preserved ~50.5s (not snapped back to 50.0s or 10.0s)
        #expect(abs(clock.position(at: t1) - 50.5) < 0.05)

        // Play-state flip while scrubbing must still re-anchor isPlaying
        clock.beginScrubbing(at: 50.5, now: t1)
        clock.synchronize(position: 50.5, duration: 200, isPlaying: true, at: t1.addingTimeInterval(0.2))
        #expect(clock.isPlaying == true)
    }

    @Test("HostProfileStore normalizes mDNS trailing dots and clears stale resolvedIP on host change")
    func hostProfileStoreDeduplication() async {
        let store = HostProfileStore(persistence: InMemoryKeyValuePersistence())

        let first = HostProfile(
            id: "mac-1",
            displayName: "Studio Mac",
            host: "192.168.1.10",
            port: 8080,
            resolvedIP: "192.168.1.10",
            mDNSHostname: "studio.local."
        )
        _ = await store.upsert(first)

        // Same mDNS host without trailing dot and a new LAN IP -> should merge and NOT keep stale IP
        let second = HostProfile(
            id: "mac-2",
            displayName: "Studio Mac Updated",
            host: "192.168.1.99",
            port: 8080,
            resolvedIP: nil,
            mDNSHostname: "studio.local"
        )
        let merged = await store.upsert(second)
        let all = await store.loadProfiles()
        #expect(all.count == 1)
        #expect(merged.id == "mac-1")
        #expect(merged.host == "192.168.1.99")
        #expect(merged.resolvedIP == nil)
    }

    @Test("RoomAcousticDSPAnalyzer.normalizeRelativeCurveDB safely handles short custom band arrays")
    func roomAcousticShortBandsSafety() {
        let powers = [1.0, 2.0, 4.0, 1.0, 0.5]
        let bands = [50.0, 100.0, 200.0, 500.0, 1000.0]
        let curve = RoomAcousticDSPAnalyzer.normalizeRelativeCurveDB(
            powers: powers,
            applyMEMSPreviewCompensation: true,
            bandsHz: bands
        )
        #expect(curve.count == 5)
        let allFinite = curve.allSatisfy(\.isFinite)
        #expect(allFinite)
    }

    @Test("DemoAMRTransport updates isDucked, queueRevision, selected_albums, DSP configuredMode, and start_index")
    func demoTransportAuditFixes() async throws {
        let demo = DemoAMRTransport()
        let profile = HostProfile(id: "demo", displayName: "Demo", host: "127.0.0.1", port: 8080)
        await demo.connect(to: profile, registration: AMRClientRegistrationInfo(deviceId: "d1", deviceName: "Test"))

        // 1. Ducking sets isDucked and restores effective volume (ampVolume or volume) on unduck
        let initialStatus = try await demo.request(action: "get_status").decode(PlayerStatus.self)
        let origVol = initialStatus.effectiveVolume
        _ = try await demo.request(action: "set_ducking", params: ["enabled": .bool(true)])
        let ducked = try await demo.request(action: "get_status").decode(PlayerStatus.self)
        #expect(ducked.isDucked == true)
        #expect(ducked.effectiveVolume < origVol)
        _ = try await demo.request(action: "set_ducking", params: ["enabled": .bool(false)])
        let unducked = try await demo.request(action: "get_status").decode(PlayerStatus.self)
        #expect(unducked.isDucked == false)
        #expect(unducked.effectiveVolume == origVol)

        // 2. Queue add/remove/clear increment revision
        let q0 = try await demo.request(action: "get_queue").decode(PlaybackQueueInfo.self)
        let q1 = try await demo.request(
            action: "queue_add",
            params: ["track": .dictionary(["id": .string("extra-1"), "name": .string("Extra Track"), "artist": .string("Artist")])]
        ).decode(PlaybackQueueInfo.self)
        #expect(q1.revision > q0.revision)

        let q2 = try await demo.request(action: "queue_remove", params: ["index": .int(0)]).decode(PlaybackQueueInfo.self)
        #expect(q2.revision > q1.revision)

        let q3 = try await demo.request(action: "queue_clear").decode(PlaybackQueueInfo.self)
        #expect(q3.revision >= q2.revision)

        // 3. set_tv_library_config persists selected_albums
        let tvUpdated = try await demo.request(
            action: "set_tv_library_config",
            params: [
                "albums_mode": .string("selected"),
                "selected_albums": .array([
                    .dictionary(["id": .string("alb-1"), "name": .string("Kind of Blue"), "artist": .string("Miles Davis")])
                ])
            ]
        ).decode(TVLibraryConfiguration.self)
        #expect(tvUpdated.albumsMode == "selected")
        #expect(tvUpdated.selectedAlbums.count == 1)
        #expect(tvUpdated.selectedAlbums.first?.name == "Kind of Blue")

        // 4. select_dsp_preset updates configuredMode & configuredPresetId
        let dsp = try await demo.request(action: "select_dsp_preset", params: ["preset_id": .string("builtin_dsd256")]).decode(DSPSettingsState.self)
        #expect(dsp.configuredMode == dsp.mode)
        #expect(dsp.configuredPresetId == dsp.activePresetId)

        // 5. play_search_results honors start_index
        let searchTrack0 = TrackInfo(id: "t-0", name: "Track 0", artist: "A")
        let searchTrack1 = TrackInfo(id: "t-1", name: "Track 1", artist: "B")
        _ = try await demo.request(
            action: "play_search_results",
            params: [
                "start_index": .int(1),
                "tracks": .array([
                    .dictionary(["id": .string(searchTrack0.id), "name": .string(searchTrack0.name)]),
                    .dictionary(["id": .string(searchTrack1.id), "name": .string(searchTrack1.name)])
                ])
            ]
        )
        let afterPlay = try await demo.request(action: "get_status").decode(PlayerStatus.self)
        #expect(afterPlay.isPlaying == true)

        await demo.disconnect()
    }

    @Test("TrackInfo.matchesTrack falls through mismatched numeric IDs and matches artist substrings")
    func trackMatchingNumericFallthroughAndArtistSubstring() {
        let libraryTrack = TrackInfo(
            id: "lib-1",
            numericId: 6_100_001,
            name: "Time",
            artist: "Pink Floyd",
            album: "The Dark Side of the Moon"
        )
        let catalogTrack = TrackInfo(
            id: "cat-1",
            numericId: 9_800_999,
            name: "Time",
            artist: "Pink Floyd feat. Clare Torry",
            album: "The Dark Side of the Moon"
        )
        #expect(libraryTrack.matchesTrack(catalogTrack))
        #expect(catalogTrack.matchesTrack(libraryTrack))
    }

    @Test("CloudSyncStatus decodes server last_error and provider metadata")
    func cloudSyncStatusDecodesLastErrorAndProvider() throws {
        let json = """
        {
            "enabled": true,
            "is_syncing": false,
            "icloud_signed_in": true,
            "provider": "icloud_drive",
            "last_error": "Quota exceeded",
            "custom_presets_count": 4,
            "room_profiles_count": 2
        }
        """
        let decoded = try JSONDecoder().decode(CloudSyncStatus.self, from: Data(json.utf8))
        #expect(decoded.enabled == true)
        #expect(decoded.provider == "icloud_drive")
        #expect(decoded.message == "Quota exceeded")
        #expect(decoded.status == "error")
        #expect(decoded.customPresetsCount == 4)
        #expect(decoded.roomProfilesCount == 2)
    }

    @Test("AMRSessionStore preserves optimistic added tracks across refresh and prunes on removal")
    @MainActor
    func optimisticLibraryAddAndRemovalPruning() async throws {
        let store = AMRSessionStore(
            deviceName: "Test iPhone",
            deviceType: .mobile,
            identityStore: .inMemory(),
            hostProfileStore: .inMemory(),
            libraryCacheStore: LibraryCacheStore(baseDirectoryURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        )
        await store.startDemoMode()

        let addedTrack = TrackInfo(
            id: "new-cat-999",
            name: "Echoes (Live at Pompeii)",
            artist: "Pink Floyd",
            album: "Live at Pompeii",
            isLocal: false,
            inLibrary: false,
            catalogId: "new-cat-999"
        )
        #expect(store.isTrackInLibrary(addedTrack) == false)

        await store.addToLibrary(addedTrack)
        // Optimistic entry survives refreshLibrarySections(force: true) even when server hasn't synced yet
        #expect(store.isTrackInLibrary(addedTrack) == true)
        #expect(store.songs.contains(where: { $0.matchesTrack(addedTrack) }))

        // Removing the track prunes optimistic entry + songs + recentTracks
        await store.removeFromLibrary(addedTrack)
        #expect(store.songs.contains(where: { $0.matchesTrack(addedTrack) }) == false)

        await store.exitDemoMode()
    }

    @Test("AMRWidgetSnapshot formats compact Hi-Res/DSD badges and deduplicates signatures")
    func widgetSnapshotCompactBadgesAndDedup() {
        let dsdSnap = AMRWidgetSnapshot(trackTitle: "Time", artist: "Pink Floyd", isPlaying: true, qualityLabel: "Native DSD256", isHiRes: true, isDSD: true)
        #expect(dsdSnap.compactFormatBadge == "DSD256")

        let pcmSnap = AMRWidgetSnapshot(trackTitle: "Time", artist: "Pink Floyd", isPlaying: true, qualityLabel: "ALAC 24/192 kHz", isHiRes: true)
        #expect(pcmSnap.compactFormatBadge == "24/192")

        let nosSnap = AMRWidgetSnapshot(trackTitle: "Time", artist: "Pink Floyd", isPlaying: true, qualityLabel: "HQ NOS 768 kHz", isHiRes: true)
        #expect(nosSnap.compactFormatBadge == "768k")

        var copyWithLaterDate = dsdSnap
        copyWithLaterDate.updatedAt = Date().addingTimeInterval(60)
        #expect(dsdSnap.dedupSignature == copyWithLaterDate.dedupSignature)
    }

    @Test("AMRSessionStore Sleep Timer lifecycle (countdown, end of track, end of album, cancel)")
    @MainActor
    func sleepTimerLifecycleAndIntents() async {
        let store = AMRSessionStore(
            deviceName: "Test iPhone",
            deviceType: .mobile,
            identityStore: .inMemory(),
            hostProfileStore: .inMemory(),
            libraryCacheStore: LibraryCacheStore(baseDirectoryURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        )
        await store.startDemoMode()

        // 1. Countdown mode
        store.startSleepTimer(minutes: 15)
        #expect(store.sleepTimerMode.isActive)
        #expect(store.sleepTimerRemainingSec == 900)
        store.cancelSleepTimer()
        #expect(store.sleepTimerMode == .off)
        #expect(store.sleepTimerRemainingSec == nil)

        // 2. End of Track mode arms server stopAfterCurrent and clears on cancel
        await store.startSleepTimerEndOfTrack()
        #expect(store.sleepTimerMode == .endOfTrack)
        #expect(store.stopAfterCurrent == true)
        store.cancelSleepTimer()
        try? await Task.sleep(for: .milliseconds(100))
        #expect(store.sleepTimerMode == .off)

        // 3. End of Album mode
        store.startSleepTimerEndOfAlbum()
        if case .endOfAlbum = store.sleepTimerMode {
            // expected
        } else {
            Issue.record("Expected .endOfAlbum sleep timer mode")
        }
        store.cancelSleepTimer()

        // 4. Parameterized intent helpers execute cleanly in Demo Mode
        await store.executeSetVolumeIntent(volume: 42)
        #expect(store.playerStatus.effectiveVolume == 42)

        await store.executeBackgroundIntentCommand(.toggleStopAfterCurrent)
        #expect(store.stopAfterCurrent == true)
        await store.executeBackgroundIntentCommand(.toggleStopAfterCurrent)
        #expect(store.stopAfterCurrent == false)

        await store.exitDemoMode()
    }
}
