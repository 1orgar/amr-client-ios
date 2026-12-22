import AMRKit
import Foundation
import Testing

@Suite("Security & Persistence Stores")
struct PersistenceTests {
    @Test("KeychainIdentityStore generates persistent deviceId and isolates host secrets")
    func keychainIdentityLifecycle() async throws {
        let store = KeychainIdentityStore.inMemory()
        let firstId = try await store.deviceId()
        let secondId = try await store.deviceId()
        #expect(!firstId.isEmpty)
        #expect(firstId == secondId)

        try await store.setDeviceSecret("secret-mac-1", for: "host-1")
        try await store.setDeviceSecret("secret-mac-2", for: "host-2")

        #expect(try await store.deviceSecret(for: "host-1") == "secret-mac-1")
        #expect(try await store.deviceSecret(for: "host-2") == "secret-mac-2")

        try await store.removeDeviceSecret(for: "host-1")
        #expect(try await store.deviceSecret(for: "host-1") == nil)
    }

    @Test("HostProfileStore deduplicates matching host/port while preserving UUID")
    func hostProfileDeduplication() async {
        let store = HostProfileStore.inMemory()
        let initial = HostProfile(displayName: "Mac Mini", host: "192.168.1.10", port: 8080)
        let saved = await store.upsert(initial)
        await store.setLastActiveHostId(saved.id)

        let updated = HostProfile(displayName: "Studio Mac Mini", host: "192.168.1.10", port: 8080, resolvedIP: "192.168.1.10")
        let merged = await store.upsert(updated)

        #expect(merged.id == saved.id)
        #expect(merged.displayName == "Studio Mac Mini")
        #expect(await store.loadProfiles().count == 1)
        #expect(await store.activeProfile()?.id == saved.id)
    }

    @Test("LibraryCacheStore atomically persists and clears per-host snapshots")
    func libraryDiskCache() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AMRKitTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cache = LibraryCacheStore(baseDirectoryURL: tempDir)
        let snapshot = CachedLibrarySnapshot(
            playlists: [PlaylistInfo(name: "Reference", id: "pl-1")],
            albums: [AlbumInfo(id: "al-1", name: "Nocturne", artist: "Clara")],
            stations: [StationInfo(id: "st-1", name: "My Station")]
        )

        try await cache.saveSnapshot(snapshot, for: "mac-studio")
        let loaded = await cache.loadSnapshot(for: "mac-studio")
        #expect(loaded?.playlists.first?.name == "Reference")
        #expect(loaded?.albums.first?.artist == "Clara")

        try await cache.clearSnapshot(for: "mac-studio")
        #expect(await cache.loadSnapshot(for: "mac-studio") == nil)
    }

    @Test("ScrubberClockEngine interpolates playback smoothly and filters small jitter")
    func scrubberPLL() {
        var clock = ScrubberClockEngine()
        let t0 = Date(timeIntervalSince1970: 1_000)

        clock.synchronize(position: 10, duration: 200, isPlaying: true, trackChanged: true, at: t0)
        let tPlus4 = t0.addingTimeInterval(4.0)
        #expect(abs(clock.position(at: tPlus4) - 14.0) < 0.01)

        // Small server jitter of 0.3s while playing should NOT snap anchor back
        clock.synchronize(position: 13.7, duration: 200, isPlaying: true, trackChanged: false, at: tPlus4)
        #expect(abs(clock.position(at: tPlus4) - 14.0) < 0.01)

        // Large seek/drift >= 0.85s resyncs cleanly
        clock.synchronize(position: 95.0, duration: 200, isPlaying: true, trackChanged: false, at: tPlus4)
        #expect(abs(clock.position(at: tPlus4) - 95.0) < 0.01)

        // User scrubbing overrides position until committed, while keeping play state updated
        clock.beginScrubbing(at: 95.0, now: tPlus4)
        clock.updateScrubbing(to: 150.0)
        clock.synchronize(position: 95.0, duration: 200, isPlaying: false, trackChanged: false, at: tPlus4)
        #expect(clock.isPlaying == false)
        #expect(clock.position(at: tPlus4) == 150.0)
        clock.synchronize(position: 95.0, duration: 200, isPlaying: true, trackChanged: false, at: tPlus4)
        #expect(clock.isPlaying == true)
        clock.commitScrubbing(at: 150.0, now: tPlus4)
        #expect(clock.isScrubbing == false)

        // In-flight pre-seek packet arriving <1.25s after commit must NOT snap scrubber backward
        let tAfterCommit = tPlus4.addingTimeInterval(0.3)
        clock.synchronize(position: 95.3, duration: 200, isPlaying: true, trackChanged: false, at: tAfterCommit)
        #expect(abs(clock.position(at: tAfterCommit) - 150.3) < 0.05)

        // Authoritative server confirmation near seek target clears grace and tracks cleanly
        let tConfirmed = tPlus4.addingTimeInterval(0.5)
        clock.synchronize(position: 150.5, duration: 200, isPlaying: true, trackChanged: false, at: tConfirmed)
        #expect(abs(clock.position(at: tConfirmed) - 150.5) < 0.05)
    }

    @Test("HostProfileStore persists preferLockScreenControls preference")
    func lockScreenPreferencePersistence() async {
        let store = HostProfileStore.inMemory()
        #expect(await store.preferLockScreenControls() == true)
        await store.setPreferLockScreenControls(false)
        #expect(await store.preferLockScreenControls() == false)
        await store.setPreferLockScreenControls(true)
        #expect(await store.preferLockScreenControls() == true)
    }

    @Test("KeychainIdentityStore preserves host authorization across app delete + reinstall and isolates multiple Macs")
    @MainActor
    func reinstallAuthorizationAndOrphanSecretRecovery() async throws {
        let survivingKeychain = KeychainIdentityStore.inMemory()
        let preUninstallDefaults = HostProfileStore.inMemory()
        let tempCache = FileManager.default.temporaryDirectory
            .appendingPathComponent("AMRReinstallTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempCache) }

        let issuedSecret = "a1b2c3d4e5f60718293a4b5c6d7e8f90a1b2c3d4e5f60718293a4b5c6d7e8f90"
        let recorder = AuthHandshakeRecorder(mode: .issueAndVerifySecret(issuedSecret))

        let install1 = AMRSessionStore(
            deviceName: "Kirill iPhone",
            deviceType: .mobile,
            identityStore: survivingKeychain,
            hostProfileStore: preUninstallDefaults,
            libraryCacheStore: LibraryCacheStore(baseDirectoryURL: tempCache),
            transportFactory: { _ in AuthMockTransport(recorder: recorder) }
        )

        await install1.bootstrapOnLaunch()
        let initialDeviceId = install1.deviceId
        let macProfile = HostProfile(
            displayName: "Kirill Mac Studio",
            host: "192.168.1.42",
            port: 8080,
            resolvedIP: "192.168.1.42",
            mDNSHostname: "kirill-mac-studio.local."
        )
        await install1.connect(to: macProfile)
        try await Task.sleep(for: .milliseconds(60))

        #expect(install1.deviceAuth?.authorized == true)
        #expect(try await survivingKeychain.resolveDeviceSecret(for: macProfile) == issuedSecret)

        // Simulate deleting & reinstalling the app: UserDefaults (`HostProfileStore`) is wiped, Keychain survives!
        let postReinstallDefaults = HostProfileStore.inMemory()
        let install2 = AMRSessionStore(
            deviceName: "Kirill iPhone",
            deviceType: .mobile,
            identityStore: survivingKeychain,
            hostProfileStore: postReinstallDefaults,
            libraryCacheStore: LibraryCacheStore(baseDirectoryURL: tempCache),
            transportFactory: { _ in AuthMockTransport(recorder: recorder) }
        )

        await install2.bootstrapOnLaunch()
        try await Task.sleep(for: .milliseconds(60))

        #expect(install2.deviceId == initialDeviceId)
        #expect(install2.savedProfiles.count == 1)
        #expect(install2.deviceAuth?.authorized == true)

        let registrations = await recorder.registrations
        #expect(registrations.count == 2)
        #expect(registrations[1].deviceId == initialDeviceId)
        #expect(registrations[1].deviceSecret == issuedSecret)

        // Also verify legacy orphan recovery (`amr.host.secret.<oldUUID>` without backup) and multi-Mac isolation:
        let legacyKeychain = KeychainIdentityStore.inMemory()
        try await legacyKeychain.setDeviceSecret("legacy_secret_64_chars_0000000000000000", for: "wiped-old-profile-uuid")
        let freshBonjourProfile = HostProfile(
            id: "brand-new-bonjour-uuid",
            displayName: "Kirill Mac Studio",
            host: "192.168.1.42",
            port: 8080,
            mDNSHostname: "kirill-mac-studio.local"
        )
        let migrated = try await legacyKeychain.resolveDeviceSecret(for: freshBonjourProfile)
        #expect(migrated == "legacy_secret_64_chars_0000000000000000")
        try await legacyKeychain.saveHostProfilesBackup([freshBonjourProfile], lastActiveHostId: freshBonjourProfile.id)

        // Connecting to a second distinct Mac must NOT leak the first Mac's secret
        let secondMac = HostProfile(id: "second-mac-uuid", displayName: "Office Mac", host: "192.168.1.99", port: 8080)
        #expect(try await legacyKeychain.resolveDeviceSecret(for: secondMac) == nil)
    }

    @Test("AMRSessionStore rotates stale deviceId automatically when Mac server spoof-rejects missing secret")
    @MainActor
    func spoofRejectionRotatesDeviceIdAndReconnectsCleanly() async throws {
        let keychain = KeychainIdentityStore.inMemory()
        let staleId = try await keychain.deviceId()
        let hostStore = HostProfileStore.inMemory()
        let tempCache = FileManager.default.temporaryDirectory
            .appendingPathComponent("AMRSpoofTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempCache) }

        let recorder = AuthHandshakeRecorder(mode: .spoofRejectDeviceId(staleId, freshSecret: "fresh_secret_after_rotate_1234567890"))
        let store = AMRSessionStore(
            deviceName: "Kirill iPhone",
            deviceType: .mobile,
            identityStore: keychain,
            hostProfileStore: hostStore,
            libraryCacheStore: LibraryCacheStore(baseDirectoryURL: tempCache),
            transportFactory: { _ in AuthMockTransport(recorder: recorder) }
        )

        await store.bootstrapOnLaunch()
        let macProfile = HostProfile(displayName: "AMR Mac", host: "192.168.1.77", port: 8080)
        await store.connect(to: macProfile, inviteToken: "invite_qr_tok")
        try await Task.sleep(for: .milliseconds(80))

        let registrations = await recorder.registrations
        #expect(registrations.count == 2)
        #expect(registrations[0].deviceId == staleId)
        #expect(registrations[1].deviceId != staleId)
        #expect(registrations[1].inviteToken == "invite_qr_tok")
        #expect(store.deviceId == registrations[1].deviceId)
        #expect(try await keychain.deviceId() == registrations[1].deviceId)
        #expect(store.deviceAuth?.authorized == true)
    }

    @Test("AMRSessionStore enforces reconnect grace window and locks out cached shell when away from AMR Server")
    @MainActor
    func offlineGraceWindowAndLockoutLifecycle() async throws {
        let keychain = KeychainIdentityStore.inMemory()
        let hostStore = HostProfileStore.inMemory()
        let tempCache = FileManager.default.temporaryDirectory
            .appendingPathComponent("AMROfflineGraceTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempCache) }
        let cacheStore = LibraryCacheStore(baseDirectoryURL: tempCache)

        let homeMac = HostProfile(
            id: "home-mac-studio",
            displayName: "Home Mac Studio",
            host: "192.168.1.50",
            port: 8080
        )
        _ = await hostStore.upsert(homeMac)
        await hostStore.setLastActiveHostId(homeMac.id)
        try await keychain.setDeviceSecret("saved_secret_home_mac_123456", for: homeMac)
        try await cacheStore.saveSnapshot(
            CachedLibrarySnapshot(playlists: [PlaylistInfo(name: "Audiophile", id: "pl-1")]),
            for: homeMac.id
        )

        let transport = ControllableMockTransport()
        let store = AMRSessionStore(
            deviceName: "Kirill iPhone",
            deviceType: .mobile,
            identityStore: keychain,
            hostProfileStore: hostStore,
            libraryCacheStore: cacheStore,
            reconnectGraceDuration: .milliseconds(120),
            transportFactory: { _ in transport }
        )

        // 1. Cold launch: tries to connect FIRST without opening cached MainShellView prematurely
        await store.bootstrapOnLaunch()
        try await Task.sleep(for: .milliseconds(30))
        #expect(store.hasEstablishedSessionForActiveHost == true)
        #expect(store.canDisplayConnectedShell == false)
        #expect(store.isInitialConnectPending == true)
        #expect(store.isServerUnreachable == false)

        // Initial connect window expires without `.connected` -> transitions from spinner to "Connection Unavailable"
        try await Task.sleep(for: .milliseconds(140))
        #expect(store.canDisplayConnectedShell == false)
        #expect(store.isInitialConnectPending == false)
        #expect(store.isServerUnreachable == true)
        #expect(store.shouldShowWelcome == false)

        // 2. Manual retry ("Повторить") shows inline retry spinner without flashing MainShellView
        await store.reconnectNow()
        #expect(store.isManualReconnectPending == true)
        #expect(store.canDisplayConnectedShell == false)
        try await Task.sleep(for: .milliseconds(150))
        #expect(store.isManualReconnectPending == false)
        #expect(store.canDisplayConnectedShell == false)

        // 3. Server comes online -> MainShellView unlocks and live playback starts
        var syncedTrackTitles: [String] = []
        store.onSystemMediaSyncRequested = { activeStore in
            if let name = activeStore.playerStatus.track?.name {
                syncedTrackTitles.append(name)
            }
        }
        let liveTrack = TrackInfo(id: "tr-1", name: "Everything In Its Right Place", artist: "Radiohead", album: "Kid A", duration: 251)
        var playingStatus = PlayerStatus()
        playingStatus.playerState = "playing"
        playingStatus.track = liveTrack
        playingStatus.position = 42.0
        playingStatus.duration = 251.0
        await transport.setMockPlayerStatus(playingStatus)
        await transport.emit(.connectionStateChanged(.connected(homeMac)))
        await transport.emit(.statusUpdated(playingStatus))
        try await Task.sleep(for: .milliseconds(50))

        #expect(store.canDisplayConnectedShell == true)
        #expect(store.isServerUnreachable == false)
        #expect(store.playerStatus.isPlaying == true)
        #expect(store.scrubberClock.isPlaying == true)
        #expect(syncedTrackTitles.contains("Everything In Its Right Place"))

        // Simulate natural track advancement while screen is locked (no SwiftUI `.onChange` running)
        let nextTrack = TrackInfo(id: "tr-2", name: "Kid A", artist: "Radiohead", album: "Kid A", duration: 284)
        var nextStatus = playingStatus
        nextStatus.track = nextTrack
        nextStatus.position = 0.2
        nextStatus.duration = 284.0
        await transport.setMockPlayerStatus(nextStatus)
        await transport.emit(.trackChanged(nextStatus))
        try await Task.sleep(for: .milliseconds(40))
        #expect(syncedTrackTitles.last == "Kid A")

        // 4. Leaving home Wi-Fi mid-session -> brief grace window, then lockout + frozen playback scrubber
        await transport.emit(.connectionStateChanged(.reconnecting(homeMac, attempt: 1, nextRetryAt: Date().addingTimeInterval(1))))
        try await Task.sleep(for: .milliseconds(30))
        #expect(store.canDisplayConnectedShell == true)
        #expect(store.isServerUnreachable == false)

        try await Task.sleep(for: .milliseconds(140))
        #expect(store.canDisplayConnectedShell == false)
        #expect(store.isServerUnreachable == true)
        #expect(store.playerStatus.isPlaying == false)
        #expect(store.scrubberClock.isPlaying == false)

        // 5. "Другой Mac" returns cleanly to WelcomeConnectionView
        await store.disconnectAndReturnToWelcome()
        #expect(store.activeHostProfile == nil)
        #expect(store.shouldShowWelcome == true)
        #expect(store.isServerUnreachable == false)
    }

    @Test("Background scene state suppresses motion artwork video lookup and restores on foreground")
    @MainActor
    func backgroundSuppressesMotionArtworkAndRestoresOnForeground() async throws {
        let keychain = KeychainIdentityStore.inMemory()
        let hostStore = HostProfileStore.inMemory()
        let tempCache = FileManager.default.temporaryDirectory
            .appendingPathComponent("AMRMotionBgTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempCache) }
        let cacheStore = LibraryCacheStore(baseDirectoryURL: tempCache)

        let homeMac = HostProfile(
            id: "studio-mac-motion",
            displayName: "Studio Mac",
            host: "192.168.1.50",
            port: 8000
        )
        _ = await hostStore.upsert(homeMac)
        await hostStore.setLastActiveHostId(homeMac.id)
        try await keychain.setDeviceSecret("saved_secret_motion_123456", for: homeMac)

        let transport = ControllableMockTransport()
        await transport.setMockMotionArtworkURL("https://mvod.itunes.apple.com/itunes-assets/motion/cover.m3u8")

        let store = AMRSessionStore(
            deviceName: "Kirill iPhone",
            deviceType: .mobile,
            identityStore: keychain,
            hostProfileStore: hostStore,
            libraryCacheStore: cacheStore,
            transportFactory: { _ in transport }
        )

        await store.bootstrapOnLaunch()
        var status = PlayerStatus()
        status.playerState = "playing"
        status.duration = 210
        status.track = TrackInfo(id: "t1", name: "Track One", artist: "Artist", album: "Album One", duration: 210)
        await transport.setMockPlayerStatus(status)
        await transport.emit(.connectionStateChanged(.connected(homeMac)))
        await transport.emit(.statusUpdated(status))
        try await Task.sleep(for: .milliseconds(60))

        #expect(store.currentMotionArtworkURL?.absoluteString == "https://mvod.itunes.apple.com/itunes-assets/motion/cover.m3u8")
        #expect(await transport.motionArtworkRequestCount == 1)

        // Locking screen -> background clears active motion artwork URL immediately
        store.setSceneForeground(false)
        #expect(store.currentMotionArtworkURL == nil)

        // Track changes while locked on Lock Screen must not trigger background video lookups
        var nextStatus = status
        nextStatus.track = TrackInfo(id: "t2", name: "Track Two", artist: "Artist", album: "Album Two", duration: 195)
        await transport.setMockPlayerStatus(nextStatus)
        await transport.emit(.trackChanged(nextStatus))
        try await Task.sleep(for: .milliseconds(60))

        #expect(store.currentMotionArtworkURL == nil)
        #expect(await transport.motionArtworkRequestCount == 1)

        // Unlocking back into foreground immediately resolves motion artwork for the current track
        store.setSceneForeground(true)
        try await Task.sleep(for: .milliseconds(60))
        #expect(store.currentMotionArtworkURL?.absoluteString == "https://mvod.itunes.apple.com/itunes-assets/motion/cover.m3u8")
        #expect(await transport.motionArtworkRequestCount == 2)
    }
}

private actor ControllableMockTransport: AMRTransportProtocol {
    nonisolated let isDemo: Bool = false
    nonisolated let events: AsyncStream<AMRIncomingEvent>
    private let continuation: AsyncStream<AMRIncomingEvent>.Continuation
    private var currentProfile: HostProfile?
    private var mockStatusData: Data = Data("{}".utf8)
    private var mockMotionURL: String = ""
    private(set) var motionArtworkRequestCount: Int = 0

    init() {
        var cont: AsyncStream<AMRIncomingEvent>.Continuation!
        self.events = AsyncStream { cont = $0 }
        self.continuation = cont
    }

    var activeProfile: HostProfile? { currentProfile }

    func setMockPlayerStatus(_ status: PlayerStatus) {
        if let encoded = try? JSONEncoder().encode(status) {
            mockStatusData = encoded
        }
    }

    func setMockMotionArtworkURL(_ urlString: String) {
        mockMotionURL = urlString
    }

    func connect(to profile: HostProfile, registration: AMRClientRegistrationInfo) async {
        currentProfile = profile
        continuation.yield(.connectionStateChanged(.connecting(profile)))
    }

    func emit(_ event: AMRIncomingEvent) {
        continuation.yield(event)
    }

    func disconnect() async {
        currentProfile = nil
        continuation.yield(.connectionStateChanged(.disconnected))
    }

    func reconnectNow() async {
        if let profile = currentProfile {
            continuation.yield(.connectionStateChanged(.connecting(profile)))
        }
    }

    func updateRegistration(_ registration: AMRClientRegistrationInfo) async {}
    func send(action: String, params: [String: AnyCodable]) async throws {}
    func request(action: String, params: [String: AnyCodable], timeout: Duration) async throws -> AMRRPCEnvelope {
        if action == "get_status" {
            return AMRRPCEnvelope(action: action, status: "ok", dataJSON: mockStatusData)
        }
        if action == "get_motion_artwork" {
            motionArtworkRequestCount += 1
            let data = try JSONEncoder().encode(MotionArtworkResponse(motionURL: mockMotionURL))
            return AMRRPCEnvelope(action: action, status: "ok", dataJSON: data)
        }
        return AMRRPCEnvelope(action: action, status: "ok", dataJSON: Data("{}".utf8))
    }
    func fetchHTTPData(pathAndQuery: String) async throws -> Data { Data() }
}

private actor AuthHandshakeRecorder {
    enum Mode: Sendable {
        case issueAndVerifySecret(String)
        case spoofRejectDeviceId(String, freshSecret: String)
    }

    let mode: Mode
    private(set) var registrations: [AMRClientRegistrationInfo] = []

    init(mode: Mode) {
        self.mode = mode
    }

    func record(_ reg: AMRClientRegistrationInfo) -> (spoofRejected: Bool, auth: ClientDeviceAuth) {
        registrations.append(reg)
        switch mode {
        case .issueAndVerifySecret(let expectedSecret):
            let provided = reg.deviceSecret ?? ""
            if registrations.count == 1 || provided == expectedSecret {
                return (
                    false,
                    ClientDeviceAuth(
                        deviceId: reg.deviceId,
                        shortId: String(reg.deviceId.prefix(6)),
                        deviceName: reg.deviceName,
                        deviceType: reg.deviceType,
                        authorized: true,
                        lockScreenControls: reg.lockScreenControls,
                        deviceSecret: expectedSecret
                    )
                )
            } else {
                return (
                    true,
                    ClientDeviceAuth(
                        deviceId: reg.deviceId,
                        shortId: String(reg.deviceId.prefix(6)),
                        deviceName: reg.deviceName,
                        deviceType: reg.deviceType,
                        authorized: false,
                        lockScreenControls: reg.lockScreenControls,
                        deviceSecret: nil
                    )
                )
            }

        case .spoofRejectDeviceId(let staleId, let freshSecret):
            if reg.deviceId == staleId && (reg.deviceSecret ?? "").isEmpty {
                return (
                    true,
                    ClientDeviceAuth(
                        deviceId: reg.deviceId,
                        shortId: String(reg.deviceId.prefix(6)),
                        deviceName: reg.deviceName,
                        deviceType: reg.deviceType,
                        authorized: false,
                        lockScreenControls: reg.lockScreenControls,
                        deviceSecret: nil
                    )
                )
            }
            return (
                false,
                ClientDeviceAuth(
                    deviceId: reg.deviceId,
                    shortId: String(reg.deviceId.prefix(6)),
                    deviceName: reg.deviceName,
                    deviceType: reg.deviceType,
                    authorized: true,
                    lockScreenControls: reg.lockScreenControls,
                    deviceSecret: freshSecret
                )
            )
        }
    }
}

private actor AuthMockTransport: AMRTransportProtocol {
    nonisolated let isDemo: Bool = false
    nonisolated let events: AsyncStream<AMRIncomingEvent>
    private let continuation: AsyncStream<AMRIncomingEvent>.Continuation
    private let recorder: AuthHandshakeRecorder

    init(recorder: AuthHandshakeRecorder) {
        self.recorder = recorder
        var cont: AsyncStream<AMRIncomingEvent>.Continuation!
        self.events = AsyncStream { cont = $0 }
        self.continuation = cont
    }

    var activeProfile: HostProfile? { nil }

    func connect(to profile: HostProfile, registration: AMRClientRegistrationInfo) async {
        let outcome = await recorder.record(registration)
        if outcome.spoofRejected {
            continuation.yield(.deviceRegistrationSpoofRejected(outcome.auth))
            continuation.yield(.connectionStateChanged(.awaitingApproval(profile, auth: outcome.auth)))
        } else {
            continuation.yield(.deviceAuthUpdated(outcome.auth))
            continuation.yield(.connectionStateChanged(outcome.auth.authorized ? .connected(profile) : .awaitingApproval(profile, auth: outcome.auth)))
        }
    }

    func disconnect() async {}
    func reconnectNow() async {}
    func updateRegistration(_ registration: AMRClientRegistrationInfo) async {}
    func send(action: String, params: [String: AnyCodable]) async throws {}
    func request(action: String, params: [String: AnyCodable], timeout: Duration) async throws -> AMRRPCEnvelope {
        AMRRPCEnvelope(action: action, status: "ok", dataJSON: Data("{}".utf8))
    }
    func fetchHTTPData(pathAndQuery: String) async throws -> Data { Data() }
}
