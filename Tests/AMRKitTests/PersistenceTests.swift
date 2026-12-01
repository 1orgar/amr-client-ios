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
}
