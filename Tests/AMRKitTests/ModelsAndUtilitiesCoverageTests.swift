import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import AMRKit

@Suite("Models, Helpers, Security, Cache & Intents Coverage")
struct ModelsAndUtilitiesCoverageTests {

    // MARK: - AnyCodable & DecodingHelpers

    @Test("AnyCodable round-trips all JSON types, NSNumber booleans, non-finite floats, and typed getters")
    func anyCodableComprehensive() throws {
        struct CustomThing: CustomStringConvertible { var description: String { "custom-obj" } }

        let nsBoolTrue = NSNumber(value: true)
        let nsBoolFalse = NSNumber(value: false)
        let nested = AnyCodable([
            "str": "hello",
            "int": 42,
            "dbl": 3.5,
            "nanDbl": Double.nan,
            "flt": Float(2.25),
            "infFlt": Float.infinity,
            "boolT": true,
            "nsBoolT": nsBoolTrue,
            "nsBoolF": nsBoolFalse,
            "arr": [1, "two", false, NSNull()] as [Any],
            "existing": AnyCodable.string("kept"),
            "nilVal": Optional<String>.none as Any,
            "custom": CustomThing()
        ] as [String: Any])

        let encoded = try JSONEncoder().encode(nested)
        let decoded = try JSONDecoder().decode(AnyCodable.self, from: encoded)
        let dict = try #require(decoded.dictionaryValue)

        #expect(dict["str"]?.stringValue == "hello")
        #expect(dict["int"]?.intValue == 42)
        #expect(dict["int"]?.doubleValue == 42.0)
        #expect(dict["int"]?.boolValue == true)
        #expect(dict["dbl"]?.doubleValue == 3.5)
        #expect(dict["dbl"]?.intValue == 3)
        #expect(dict["nanDbl"]?.doubleValue == 0.0)
        #expect(dict["flt"]?.doubleValue == 2.25)
        #expect(dict["infFlt"]?.doubleValue == 0.0)
        #expect(dict["boolT"]?.boolValue == true)
        #expect(dict["nsBoolT"]?.boolValue == true)
        #expect(dict["nsBoolF"]?.boolValue == false)
        #expect(dict["existing"]?.stringValue == "kept")
        #expect(dict["custom"]?.stringValue == "custom-obj")
        #expect(dict["arr"]?.arrayValue?.count == 4)

        // String-to-number coercion and nil fallbacks
        #expect(AnyCodable.string("123").intValue == 123)
        #expect(AnyCodable.string("12.5").doubleValue == 12.5)
        #expect(AnyCodable.int(0).boolValue == false)
        #expect(AnyCodable.null.stringValue == nil)
        #expect(AnyCodable.null.intValue == nil)
        #expect(AnyCodable.null.doubleValue == nil)
        #expect(AnyCodable.null.boolValue == nil)
        #expect(AnyCodable.null.dictionaryValue == nil)
        #expect(AnyCodable.null.arrayValue == nil)
        #expect(AnyCodable(nil) == .null)

        // Encode/decode null explicitly
        let nullData = try JSONEncoder().encode(AnyCodable.null)
        #expect(try JSONDecoder().decode(AnyCodable.self, from: nullData) == .null)
        let nonFiniteData = try JSONEncoder().encode(AnyCodable.double(.nan))
        #expect(try JSONDecoder().decode(AnyCodable.self, from: nonFiniteData).doubleValue == 0.0)
    }

    @Test("DecodingHelpers decodes flexible string, bool, int, double, and byte levels")
    func decodingHelpersComprehensive() throws {
        struct FlexBox: Decodable {
            let s1: String?
            let s2: String?
            let s3: String?
            let s4: String?
            let sMiss: String?
            let b1: Bool?
            let b2: Bool?
            let b3: Bool?
            let b4: Bool?
            let bBad: Bool?
            let i1: Int?
            let i2: Int?
            let i3: Int?
            let i4: Int?
            let iBad: Int?
            let d1: Double?
            let d2: Double?
            let d3: Double?
            let dBad: Double?
            let byteInt: Int?
            let byteNorm: Int?
            let byteHigh: Int?
            let byteStrNorm: Int?
            let byteStrRaw: Int?
            let byteBad: Int?

            enum CodingKeys: String, CodingKey {
                case s1, s2, s3, s4, sMiss
                case b1, b2, b3, b4, bBad
                case i1, i2, i3, i4, iBad
                case d1, d2, d3, dBad
                case byteInt, byteNorm, byteHigh, byteStrNorm, byteStrRaw, byteBad
            }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                s1 = c.decodeFlexibleStringIfPresent(forKey: .s1)
                s2 = c.decodeFlexibleStringIfPresent(forKey: .s2)
                s3 = c.decodeFlexibleStringIfPresent(forKey: .s3)
                s4 = c.decodeFlexibleStringIfPresent(forKey: .s4)
                sMiss = c.decodeFlexibleStringIfPresent(forKey: .sMiss)
                b1 = c.decodeFlexibleBoolIfPresent(forKey: .b1)
                b2 = c.decodeFlexibleBoolIfPresent(forKey: .b2)
                b3 = c.decodeFlexibleBoolIfPresent(forKey: .b3)
                b4 = c.decodeFlexibleBoolIfPresent(forKey: .b4)
                bBad = c.decodeFlexibleBoolIfPresent(forKey: .bBad)
                i1 = c.decodeFlexibleIntIfPresent(forKey: .i1)
                i2 = c.decodeFlexibleIntIfPresent(forKey: .i2)
                i3 = c.decodeFlexibleIntIfPresent(forKey: .i3)
                i4 = c.decodeFlexibleIntIfPresent(forKey: .i4)
                iBad = c.decodeFlexibleIntIfPresent(forKey: .iBad)
                d1 = c.decodeFlexibleDoubleIfPresent(forKey: .d1)
                d2 = c.decodeFlexibleDoubleIfPresent(forKey: .d2)
                d3 = c.decodeFlexibleDoubleIfPresent(forKey: .d3)
                dBad = c.decodeFlexibleDoubleIfPresent(forKey: .dBad)
                byteInt = c.decodeByteLevelIfPresent(forKey: .byteInt)
                byteNorm = c.decodeByteLevelIfPresent(forKey: .byteNorm)
                byteHigh = c.decodeByteLevelIfPresent(forKey: .byteHigh)
                byteStrNorm = c.decodeByteLevelIfPresent(forKey: .byteStrNorm)
                byteStrRaw = c.decodeByteLevelIfPresent(forKey: .byteStrRaw)
                byteBad = c.decodeByteLevelIfPresent(forKey: .byteBad)
            }
        }

        let json = Data(#"""
        {
            "s1": "text",
            "s2": 77,
            "s3": 12.5,
            "s4": true,
            "b1": true,
            "b2": 1,
            "b3": "yes",
            "b4": "no",
            "bBad": "maybe",
            "i1": 10,
            "i2": 10.6,
            "i3": "42",
            "i4": "99.4",
            "iBad": "abc",
            "d1": 1.25,
            "d2": 7,
            "d3": "3.14",
            "dBad": "xyz",
            "byteInt": 300,
            "byteNorm": 0.5,
            "byteHigh": 180.4,
            "byteStrNorm": "1.0",
            "byteStrRaw": "120",
            "byteBad": "nope"
        }
        """#.utf8)

        let box = try JSONDecoder().decode(FlexBox.self, from: json)
        #expect(box.s1 == "text")
        #expect(box.s2 == "77")
        #expect(box.s3 == "12.5")
        #expect(box.s4 == "true")
        #expect(box.sMiss == nil)
        #expect(box.b1 == true)
        #expect(box.b2 == true)
        #expect(box.b3 == true)
        #expect(box.b4 == false)
        #expect(box.bBad == nil)
        #expect(box.i1 == 10)
        #expect(box.i2 == 11)
        #expect(box.i3 == 42)
        #expect(box.i4 == 99)
        #expect(box.iBad == nil)
        #expect(box.d1 == 1.25)
        #expect(box.d2 == 7.0)
        #expect(box.d3 == 3.14)
        #expect(box.dBad == nil)
        #expect(box.byteInt == 255)
        #expect(box.byteNorm == 128)
        #expect(box.byteHigh == 180)
        #expect(box.byteStrNorm == 255)
        #expect(box.byteStrRaw == 120)
        #expect(box.byteBad == nil)
    }

    // MARK: - Localization, Transport Errors, QR Errors & Scrubber

    @Test("AMRTransportError, QRInviteParseError, AMRLocalization & ScrubberClockEngine edge paths")
    func errorsLocalizationAndScrubber() async throws {
        defer { AMRLocalization.overrideLanguageForTesting = nil }

        for lang in [AMRLanguage.en, AMRLanguage.ru] {
            AMRLocalization.overrideLanguageForTesting = lang
            #expect(AMRLocalization.isRussian == (lang == .ru))
            #expect(AMRLocalization.currentLanguageCode == (lang == .ru ? "ru" : "en"))
            #expect(!AMRLocalization.topSongsCount(1).isEmpty)
            #expect(!AMRLocalization.topSongsCount(2).isEmpty)
            #expect(!AMRLocalization.topSongsCount(5).isEmpty)

            let transportErrors: [AMRTransportError] = [
                .notConnected,
                .invalidURL,
                .unauthorized("denied"),
                .unauthorized(nil),
                .serverError(action: "play", message: "boom"),
                .requestCancelled(action: "search"),
                .timeout(action: "ping"),
                .invalidResponse("bad"),
                .transportClosed("eof")
            ]
            for err in transportErrors {
                #expect(!(err.errorDescription ?? "").isEmpty)
            }

            let qrErrors: [QRInviteParseError] = [
                .emptyInput,
                .invalidAddress,
                .unsupportedScheme("ftp")
            ]
            for err in qrErrors {
                #expect(!(err.errorDescription ?? "").isEmpty)
            }
        }

        AMRLocalization.overrideLanguageForTesting = nil
        #expect(AMRLocalization.resolveLanguage(preferredLanguages: ["ru-RU"]) == .ru)
        #expect(AMRLocalization.resolveLanguage(preferredLanguages: ["en-US"]) == .en)
        #expect(AMRLocalization.resolveLanguage(preferredLanguages: []) == .en)

        // Default protocol extension methods on a minimal conformer
        actor MinimalTransport: AMRTransportProtocol {
            nonisolated let isDemo = false
            var activeProfile: HostProfile? { nil }
            nonisolated let events = AsyncStream<AMRIncomingEvent> { $0.finish() }
            var sentActions: [String] = []
            func connect(to profile: HostProfile, registration: AMRClientRegistrationInfo) async {}
            func disconnect() async {}
            func reconnectNow() async {}
            func updateRegistration(_ registration: AMRClientRegistrationInfo) async {}
            func send(action: String, params: [String: AnyCodable]) async throws { sentActions.append(action) }
            func request(action: String, params: [String: AnyCodable], timeout: Duration) async throws -> AMRRPCEnvelope {
                AMRRPCEnvelope(action: action, status: "ok", dataJSON: Data("{}".utf8))
            }
            func fetchHTTPData(pathAndQuery: String) async throws -> Data { Data() }
        }
        let minimal = MinimalTransport()
        #expect(await minimal.isImmediatelyReadyForCommands == true)
        await minimal.ensureHealthyConnectionOnWake()
        try await minimal.send(action: "ping")
        #expect(await minimal.sentActions == ["ping"])
        #expect(await minimal.resolveAuthenticatedEndpoint(pathOrURL: "https://example.com/a.mp4") != nil)
        #expect(await minimal.resolveAuthenticatedEndpoint(pathOrURL: "/relative/only") == nil)
        do {
            _ = try await minimal.postHTTPData(pathAndQuery: "/x", contentType: "text/plain", additionalHeaders: [:], body: Data())
            Issue.record("Expected invalidURL from default postHTTPData")
        } catch AMRTransportError.invalidURL {
            // expected
        }

        // ScrubberClockEngine cancel & large jump branches
        var clock = ScrubberClockEngine()
        let t0 = Date(timeIntervalSince1970: 1_000)
        clock.synchronize(position: 20, duration: 200, isPlaying: true, trackChanged: true, at: t0)
        clock.beginScrubbing(at: 50, now: t0.addingTimeInterval(2))
        #expect(clock.position(at: t0.addingTimeInterval(3)) == 50)
        clock.cancelScrubbing()
        // After cancel, sync resumes normally including seek/large delta and track change
        clock.synchronize(position: 100, duration: 200, isPlaying: false, trackChanged: false, at: t0.addingTimeInterval(4))
        #expect(clock.position(at: t0.addingTimeInterval(10)) == 100)
        clock.synchronize(position: 100.2, duration: 200, isPlaying: true, trackChanged: false, at: t0.addingTimeInterval(10))
        clock.synchronize(position: 120.0, duration: 200, isPlaying: true, trackChanged: false, at: t0.addingTimeInterval(11))
        #expect(clock.position(at: t0.addingTimeInterval(11)) == 120.0)

        // Extra QRInviteParser branches
        let withHttpsDefault = try QRInviteParser.parse("https://mac.local/?invite=abc123")
        #expect(withHttpsDefault.port == 443)
        #expect(withHttpsDefault.isTLS == true)
        #expect(withHttpsDefault.toHostProfile().isTLS == true)
        let bareHost = try QRInviteParser.parse("studio.local")
        #expect(bareHost.host == "studio.local")
        #expect(bareHost.port == 8080)
        #expect(throws: QRInviteParseError.self) {
            _ = try QRInviteParser.parse("http://192.168.1.5:70000/")
        }
    }

    // MARK: - PlayerModels, DSPModels, CatalogModels, BookletModels, RoomAcousticModels, AIModels, ResponseModels

    @Test("PlayerModels quality badges, verification tiers, amp offline reasons, and TrackInfo helpers")
    func playerModelsExhaustive() throws {
        defer { AMRLocalization.overrideLanguageForTesting = nil }
        AMRLocalization.overrideLanguageForTesting = .en

        // TrackInfo helpers
        let localTrack = TrackInfo(
            id: "123",
            numericId: 6_000_001,
            name: "Blue in Green",
            artist: "Miles Davis",
            album: "Kind of Blue",
            duration: 327,
            isLocal: true,
            url: "https://music.apple.com/us/album/kind-of-blue/268443092?i=268443150",
            persistentId: "AABBCCDD11223344"
        )
        #expect(localTrack.formattedDuration == "5:27")
        #expect(TrackInfo(id: "z", name: "Empty", artist: "A", duration: 0).formattedDuration == "0:00")
        #expect(localTrack.isLikelyInLibrary == true)
        #expect(localTrack.extractedCatalogAlbumId == "268443092")

        let samePid = TrackInfo(id: "other", name: "Different", artist: "Miles", persistentId: "aabbccdd11223344")
        #expect(localTrack.matchesTrack(samePid) == true)
        let sameNum = TrackInfo(id: "x", numericId: 6_000_001, name: "Other", artist: "Other")
        #expect(localTrack.matchesTrack(sameNum) == true)
        let sameTitleSmallNumA = TrackInfo(id: "1", numericId: 12, name: "So What", artist: "")
        let sameTitleSmallNumB = TrackInfo(id: "2", numericId: 12, name: "So What", artist: "")
        #expect(sameTitleSmallNumA.matchesTrack(sameTitleSmallNumB) == true)
        let sameTitleNoArtist = TrackInfo(id: "3", name: "So What", artist: "")
        #expect(sameTitleSmallNumA.matchesTrack(sameTitleNoArtist) == true)

        // shortQualityPill variants
        for (q, expected) in [
            ("Hi-Res Lossless (ALAC 24-bit/192kHz)", "Hi-Res 24/192"),
            ("Hi-Res Lossless (ALAC 24-bit/176.4kHz)", "Hi-Res 24/176"),
            ("Hi-Res Lossless (ALAC 24-bit/96kHz)", "Hi-Res 24/96"),
            ("Hi-Res Lossless (ALAC 24-bit/88.2kHz)", "Hi-Res 24/88.2"),
            ("Lossless (ALAC 24-bit/48kHz)", "ALAC 24/48"),
            ("Lossless (ALAC 16-bit/44.1kHz)", "ALAC 16/44.1"),
            ("AAC 256 kbps", "AAC 256"),
            ("Custom PCM", "Custom PCM")
        ] {
            var st = PlayerStatus()
            st.audioQuality = q
            #expect(st.shortQualityPill == expected)
        }

        // pwaQualityBadgeText + pwaQualityVerificationTier branches
        var stalled = PlayerStatus()
        stalled.isStreamStalled = true
        #expect(stalled.pwaQualityVerificationTier == .warning)
        #expect(stalled.pwaQualityBadgeText.contains("CDN"))

        var buffering = PlayerStatus()
        buffering.isBuffering = true
        buffering.position = 0.0
        #expect(buffering.pwaQualityBadgeText.contains("CLOUD"))

        var atmos = PlayerStatus()
        atmos.audioQuality = "Dolby Atmos"
        atmos.sourceSampleRate = 48_000
        #expect(atmos.pwaQualityVerificationTier == .warning)
        #expect(atmos.pwaQualityBadgeText.contains("DOLBY ATMOS"))

        var hqNos = PlayerStatus()
        hqNos.dspMode = "hq_nos_pcm"
        hqNos.dspBadge = "HQ NOS PCM · LNS15"
        hqNos.dspOutputSampleRate = 705_600
        hqNos.sourceSampleRate = 44_100
        #expect(hqNos.pwaQualityBadgeText.contains("705.6"))
        #expect(hqNos.pwaQualityVerificationTier == .conversion)

        var aac = PlayerStatus()
        aac.audioQuality = "AAC 256"
        aac.sourceBitRate = 256
        aac.audioDeviceSampleRate = 96_000
        #expect(aac.pwaQualityBadgeText.contains("AAC"))
        #expect(aac.pwaQualityVerificationTier == .warning)

        var bitPerf = PlayerStatus()
        bitPerf.isBitPerfect = true
        bitPerf.sourceSampleRate = 96_000
        bitPerf.sourceBitDepth = 24
        #expect(bitPerf.pwaQualityBadgeText == "BIT-PERFECT • 96 KHZ / 24-BIT")
        #expect(bitPerf.pwaQualityVerificationTier == .verified)

        var bitPerfNoRate = PlayerStatus()
        bitPerfNoRate.isBitPerfect = true
        bitPerfNoRate.audioQuality = "Hi-Res Lossless"
        #expect(bitPerfNoRate.pwaQualityBadgeText == "HI-RES LOSSLESS BIT-PERFECT")

        var plainLossless = PlayerStatus()
        plainLossless.isBitPerfect = false
        plainLossless.audioQuality = ""
        #expect(plainLossless.pwaQualityBadgeText == "LOSSLESS")
        #expect(plainLossless.pwaQualityVerificationTier == .unverified)

        // Spectral verification tiers: degraded, zeroPadded warning, conversion, verified, analyzing
        var specDegraded = PlayerStatus()
        specDegraded.spectralAnalysis = SpectralAnalysisInfo(isEnabled: true, verdict: "upsampled_fake", isAuthentic: false)
        #expect(specDegraded.pwaQualityVerificationTier == .degraded)

        var specZeroPad = PlayerStatus()
        specZeroPad.spectralAnalysis = SpectralAnalysisInfo(isEnabled: true, verdict: "ok", isAuthentic: true, isZeroPadded: true)
        #expect(specZeroPad.pwaQualityVerificationTier == .warning)

        var specUpsampledDac = PlayerStatus()
        specUpsampledDac.sourceSampleRate = 44_100
        specUpsampledDac.audioDeviceSampleRate = 192_000
        specUpsampledDac.spectralAnalysis = SpectralAnalysisInfo(isEnabled: true, verdict: "authentic", isAuthentic: true)
        #expect(specUpsampledDac.pwaQualityVerificationTier == .warning)

        var specConv = PlayerStatus()
        specConv.dspMode = "sdm_dop"
        specConv.dspOutputSampleRate = 11_289_600
        specConv.spectralAnalysis = SpectralAnalysisInfo(isEnabled: true, verdict: "authentic", isAuthentic: true)
        #expect(specConv.pwaQualityVerificationTier == .conversion)

        var specAnalyzing = PlayerStatus()
        specAnalyzing.spectralAnalysis = SpectralAnalysisInfo(isEnabled: true, verdict: "analyzing")
        #expect(specAnalyzing.pwaQualityVerificationTier == .unverified)

        // localizedAmpOfflineReason branches
        for reason in [
            "Connection reset by peer (errno 54)",
            "Connection refused (code=61)",
            "Operation timed out",
            "Host is down / unreachable",
            "Custom amplifier error"
        ] {
            var st = PlayerStatus()
            st.ampLastError = reason
            #expect(!(st.localizedAmpOfflineReason ?? "").isEmpty)
        }
        #expect(PlayerStatus().localizedAmpOfflineReason == nil)
    }

    @Test("DeviceAndAudioModels, DSPModels, CatalogModels, BookletModels, RoomAcousticModels, AIModels & ResponseModels")
    func remainingModelsCoverage() throws {
        defer { AMRLocalization.overrideLanguageForTesting = nil }

        for lang in [AMRLanguage.en, AMRLanguage.ru] {
            AMRLocalization.overrideLanguageForTesting = lang

            // WLEDMode & WLEDIdleTimeout
            #expect(WLEDMode.activeEffectModes.count == WLEDMode.allCases.count - 1)
            for mode in WLEDMode.allCases {
                #expect(!mode.localizedTitle.isEmpty)
                #expect(!mode.shortLabel.isEmpty)
                #expect(mode.id == mode.rawValue)
            }
            #expect(WLEDMode.normalize("aurora") == "spectrum")
            #expect(WLEDMode.normalize("sunset") == "vu_center")
            #expect(WLEDMode.normalize("prism") == "prism_center")
            #expect(WLEDMode.normalize("pulse") == "breathing")
            #expect(WLEDMode.normalize("solid") == "static")
            #expect(WLEDMode.normalize("unknown_mode") == "vu_center")
            #expect(!WLEDMode.localizedTitle(for: "aurora").isEmpty)
            #expect(!WLEDMode.shortLabel(for: "prism").isEmpty)

            for sec in WLEDIdleTimeout.presetSeconds + [1, 5, 45, 240] {
                #expect(!WLEDIdleTimeout.menuTitle(for: sec).isEmpty)
                #expect(!WLEDIdleTimeout.shortStatus(for: sec).isEmpty)
            }

            // SignalPath enums
            for placement in SignalPathStagePlacement.allCases {
                #expect(placement.id == placement.rawValue)
                #expect(!placement.localizedTitle.isEmpty)
            }
            for role in SignalPathStageRole.allCases {
                #expect(role.id == role.rawValue)
                _ = role.defaultPlacement
                #expect(!role.defaultConnection.isEmpty)
                #expect(!role.localizedTitle.isEmpty)
                #expect(!role.badgeLabel.isEmpty)
            }
            for ampRole in SignalPathControlledAmpRole.allCases {
                #expect(ampRole.id == ampRole.rawValue)
                #expect(!ampRole.localizedTitle.isEmpty)
                #expect(!ampRole.badgeLabel.isEmpty)
            }

            // DSPEngineMode & RoomEQFilterType
            for mode in DSPEngineMode.allCases {
                #expect(!mode.displayName.isEmpty)
            }
            for filter in RoomEQFilterType.allCases {
                #expect(!filter.displayTitle.isEmpty)
            }
        }

        // TVLibraryAlbumSelection & ClientDeviceAuth encode & AudioOutputDevice badges
        let selKey = TVLibraryAlbumSelection.makeSelectionKey(name: "Kind of Blue", artist: "Miles Davis")
        let sel = TVLibraryAlbumSelection(key: selKey, id: "alb-1", name: "Kind of Blue", artist: "Miles Davis")
        let selRT = try JSONDecoder().decode(TVLibraryAlbumSelection.self, from: JSONEncoder().encode(sel))
        #expect(selRT.key == selKey)
        let selNoKey = try JSONDecoder().decode(TVLibraryAlbumSelection.self, from: Data(#"{"name":"A","artist":"B"}"#.utf8))
        #expect(!selNoKey.key.isEmpty)

        let auth = ClientDeviceAuth(deviceId: "d1", shortId: "ABC123", deviceName: "iPhone", deviceType: .mobile, authorized: true, deviceSecret: "sec")
        let authRT = try JSONDecoder().decode(ClientDeviceAuth.self, from: JSONEncoder().encode(auth))
        #expect(authRT.deviceId == "d1")
        #expect(authRT.id == "d1")

        let usbDev = AudioOutputDevice(id: 1, uid: "u1", name: "USB DAC", isUSB: true)
        #expect(usbDev.localizedPickerDisplayTitle == "USB DAC")
        let dlnaDev = AudioOutputDevice(id: 2, uid: "u2", name: "Node", type: "dlna", transportProtocol: "bluos")
        #expect(dlnaDev.localizedPickerDisplayTitle == "Node · DLNA")
        let upnpDsd = AudioOutputDevice(id: 3, uid: "u3", name: "MPD", type: "dlna", transportProtocol: "upnp_native_dsd", supportsNativeDSD: true)
        #expect(upnpDsd.localizedPickerDisplayTitle == "MPD · NATIVE DSD")
        let devRT = try JSONDecoder().decode(AudioOutputDevice.self, from: JSONEncoder().encode(upnpDsd))
        #expect(devRT.uid == "u3")

        // SignalPathCustomNode & Topology encode + toParamsDictionary
        let node = SignalPathCustomNode(role: .ddc, name: "Singxer SU-6")
        let topo = SignalPathTopologyConfig(deviceUid: "u1", deviceName: "DAC", nodes: [node], dacNameOverride: "May", dacConnectionLabel: "I2S", ampRole: .preamp, ampNameOverride: "Serene", ampConnectionLabel: "XLR")
        #expect(topo.toParamsDictionary()["amp_role"]?.stringValue == "preamp")

        // DSPSettingsState edge getters + CloudSyncStatus branches
        var sdmTcp = DSPSettingsState(isUpnpNativeDsd: false, upnpDsdContainer: "s32_le", isSdmLink: true, sdmLinkTransport: "tcp", sdmLinkWireFormat: "s32_le")
        #expect(sdmTcp.sdmLinkTransportLabel == "TCP")
        #expect(sdmTcp.isTrueNativeDsdTransport == false)
        #expect(sdmTcp.effectiveMaxDSDRate == 0)
        sdmTcp.sdmLinkWireFormat = "dsd_u32_le"
        sdmTcp.isUpnpNativeDsd = true
        #expect(sdmTcp.isTrueNativeDsdTransport == true)
        #expect(sdmTcp.effectiveMaxDSDRate == 512)

        for cloudJSON in [
            #"{"enabled":false}"#,
            #"{"enabled":true,"is_syncing":true}"#,
            #"{"enabled":true,"icloud_signed_in":false}"#,
            #"{"enabled":true,"icloud_signed_in":true,"last_sync_timestamp":1700000000}"#
        ] {
            let cs = try JSONDecoder().decode(CloudSyncStatus.self, from: Data(cloudJSON.utf8))
            let csRT = try JSONDecoder().decode(CloudSyncStatus.self, from: JSONEncoder().encode(cs))
            #expect(csRT.status == cs.status)
        }

        // CatalogModels, BookletModels, RoomAcousticModels
        let pl = PlaylistInfo(name: "Jazz", trackCount: 5, id: "pl-1")
        #expect(pl.stableId == "pl-1")
        let ar = ArtistInfo(name: "Miles", id: "ar-1")
        #expect(ar.stableId == "ar-1")
        let al = AlbumInfo(id: "al-1", name: "Kind of Blue", artist: "Miles", releaseDate: "1959-08-17")
        #expect(al.stableId == "al-1")
        #expect(al.formattedReleaseYear == "1959")
        let alNoYear = AlbumInfo(id: "", name: "X", artist: "Y", releaseDate: "unknown")
        #expect(!alNoYear.stableId.isEmpty)
        #expect(alNoYear.formattedReleaseYear == "unknown")
        let alEmptyYear = AlbumInfo(id: "", name: "X", artist: "Y", releaseDate: "   ")
        #expect(alEmptyYear.formattedReleaseYear == nil)

        let bPage = BookletPageInfo(pageNumber: 2, title: "Notes")
        #expect(bPage.id == 2)
        let bCredit = BookletTrackCreditInfo(trackNumber: 1, title: "So What")
        #expect(!bCredit.id.isEmpty)
        let bInfo = BookletInfo(albumId: "al-1", albumName: "KOB", artistName: "Miles", hasBooklet: true, pages: [bPage])
        #expect(!bInfo.id.isEmpty)
        let bInfoFallback = BookletInfo(albumName: "KOB", artistName: "Miles")
        #expect(!bInfoFallback.id.isEmpty)

        let band = RoomEQBand(frequencyHz: 63, gainDB: -4.0, q: 2.5, filterType: .peaking)
        #expect(!band.id.isEmpty)

        // AIModels
        let chip = AIPromptItem(label: "Jazz", prompt: "Late jazz", labelRU: "Джаз", promptRU: "Ночной джаз", labelEN: "Jazz EN", promptEN: "Late jazz EN", isPinned: true)
        #expect(chip.id == "Late jazz")
        #expect(chip.localizedLabel(languageCode: "ru") == "Джаз")
        #expect(chip.localizedLabel(languageCode: "en") == "Jazz EN")
        #expect(chip.localizedPrompt(languageCode: "ru") == "Ночной джаз")
        #expect(chip.localizedPrompt(languageCode: "en") == "Late jazz EN")
        let chipStrPinned = try JSONDecoder().decode(AIPromptItem.self, from: Data(#"{"label":"A","prompt":"B","pinned":"1"}"#.utf8))
        #expect(chipStrPinned.isPinned == true)
        let aiSettings = AICuratorSettings(enabled: true, isAppleSilicon: true, engine: "ANE", suggestions: [chip], pinned: [chip])
        let aiSettingsRT = try JSONDecoder().decode(AICuratorSettings.self, from: JSONEncoder().encode(aiSettings))
        #expect(aiSettingsRT.enabled == true)
        let curate = AICurateResult(prompt: "p", title: "t", subtitle: "s", tags: ["jazz"], songs: [], albums: [], requestId: 1, autoPlay: true)
        _ = try JSONDecoder().decode(AICurateResult.self, from: JSONEncoder().encode(curate))
        let bridge = SonicBridgeResult(fromQuery: "A", toQuery: "B", title: "Bridge", stepCount: 8, cosineDistance: 0.42)
        _ = try JSONDecoder().decode(SonicBridgeResult.self, from: JSONEncoder().encode(bridge))

        // ResponseModels: PlaylistTracksResponse, PersonalMixesResponse, ServerSoftwareUpdateStatus all server message localizations
        let pt = PlaylistTracksResponse(playlist: "Mix", id: "p1", tracks: [])
        let ptRT = try JSONDecoder().decode(PlaylistTracksResponse.self, from: JSONEncoder().encode(pt))
        #expect(ptRT.playlist == "Mix")
        let pm = PersonalMixesResponse(mixes: [], stations: [])
        #expect(pm.mixes.isEmpty)

        for phase: ServerSoftwareUpdatePhase in [.idle, .checking, .upToDate, .updateAvailable, .downloading, .verifying, .installing, .restarting, .error] {
            _ = phase.isBusyPhase
            _ = phase.isInstallingOrRestarting
        }
        let knownMessages = [
            "Running outside an .app bundle",
            "Move Audio & Music Remote.app to /Applications before updating",
            "Application volume is read-only",
            "Requires macOS administrator privileges",
            "Remote software update is disabled for this device",
            "An update operation is already in progress",
            "Automatic installation is unavailable",
            "Some unexpected custom error"
        ]
        for lang in [AMRLanguage.en, AMRLanguage.ru] {
            AMRLocalization.overrideLanguageForTesting = lang
            for msg in knownMessages {
                let sw = ServerSoftwareUpdateStatus(phase: .error, isBusy: false, cannotInstallReason: msg, error: msg)
                #expect(!(sw.localizedCannotInstallReason ?? "").isEmpty)
                #expect(!(sw.localizedErrorMessage ?? "").isEmpty)
                #expect(sw.effectiveIsBusy == false)
            }
            let swBusy = ServerSoftwareUpdateStatus(phase: .downloading, isBusy: false)
            #expect(swBusy.effectiveIsBusy == true)
        }
    }

    // MARK: - AIArtworkPaletteExtractor

    @Test("AIArtworkPaletteExtractor handles encoded PNG, monochrome, dark, vibrant, cache hit/eviction, and invalid data")
    func artworkPaletteExtractorComprehensive() async throws {
        let extractor = AIArtworkPaletteExtractor()
        #expect(await extractor.extractAmbientRGB(from: Data()).isEmpty)
        #expect(await extractor.extractAmbientRGB(from: Data("not-an-image".utf8)).isEmpty)

        func makeImageAndPNG(r: UInt8, g: UInt8, b: UInt8, a: UInt8 = 255, multiHue: Bool = false) -> (CGImage, Data) {
            let side = 64
            var rgba = [UInt8](repeating: 0, count: side * side * 4)
            for y in 0..<side {
                for x in 0..<side {
                    let i = (y * side + x) * 4
                    if multiHue {
                        if x < 32 && y < 32 {
                            rgba[i] = 220; rgba[i + 1] = 40; rgba[i + 2] = 60; rgba[i + 3] = 255
                        } else if x >= 32 && y < 32 {
                            rgba[i] = 40; rgba[i + 1] = 200; rgba[i + 2] = 90; rgba[i + 3] = 255
                        } else if x < 32 && y >= 32 {
                            rgba[i] = 50; rgba[i + 1] = 110; rgba[i + 2] = 230; rgba[i + 3] = 255
                        } else {
                            rgba[i] = 130; rgba[i + 1] = 128; rgba[i + 2] = 126; rgba[i + 3] = 255
                        }
                    } else {
                        rgba[i] = r; rgba[i + 1] = g; rgba[i + 2] = b; rgba[i + 3] = a
                    }
                }
            }
            let cs = CGColorSpaceCreateDeviceRGB()
            let ctx = CGContext(data: &rgba, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            let cg = ctx.makeImage()!
            let outData = NSMutableData()
            let dest = CGImageDestinationCreateWithData(outData, UTType.png.identifier as CFString, 1, nil)!
            CGImageDestinationAddImage(dest, cg, nil)
            CGImageDestinationFinalize(dest)
            return (cg, outData as Data)
        }

        let (multiImg, multiPNG) = makeImageAndPNG(r: 0, g: 0, b: 0, multiHue: true)
        let fromData = await extractor.extractAmbientRGB(from: multiPNG, cacheKey: "multi-png")
        #expect(fromData.count == 4)
        // Cache hit path
        let cachedHit = await extractor.extractAmbientRGB(from: Data("ignored".utf8), cacheKey: "multi-png")
        #expect(cachedHit == fromData)

        let fromCG = await extractor.extractAmbientRGB(from: multiImg, cacheKey: "multi-cg")
        #expect(fromCG.count == 4)
        #expect(await extractor.extractAmbientRGB(from: multiImg, cacheKey: "multi-cg") == fromCG)

        // Pure dark image triggers fallback average + low-peak boost
        let (darkImg, _) = makeImageAndPNG(r: 8, g: 10, b: 12)
        let darkPalette = await extractor.extractAmbientRGB(from: darkImg)
        #expect(darkPalette.count == 4)

        // Transparent image triggers empty fallback defaults (42, 38, 62)
        let (transparentImg, _) = makeImageAndPNG(r: 0, g: 0, b: 0, a: 0)
        let transparentPalette = await extractor.extractAmbientRGB(from: transparentImg)
        #expect(transparentPalette.count == 4)

        // Cool monochrome gray hits bucket 13
        let (coolGray, _) = makeImageAndPNG(r: 120, g: 122, b: 128)
        #expect(await extractor.extractAmbientRGB(from: coolGray).count == 4)

        // Eviction (> 64 entries)
        for i in 0..<68 {
            _ = await extractor.extractAmbientRGB(from: darkImg, cacheKey: "evict-\(i)")
        }
    }

    // MARK: - KeychainIdentityStore & HostProfileStore

    @Test("SystemKeychainBackingStore, KeychainIdentityStore & UserDefaultsPersistence CRUD")
    func keychainAndHostStoreEdgeCases() async throws {
        // Real SystemKeychainBackingStore with isolated test service (gracefully tolerates -34018 on unsigned simulator runs)
        let uniqueService = "org.ksholokhov.amr.ios.test.\(UUID().uuidString)"
        let sysBackend = SystemKeychainBackingStore(service: uniqueService)
        let account = "test.account.1"
        defer { try? sysBackend.delete(account: account) }

        do {
            #expect(try sysBackend.readData(account: account) == nil)
            try sysBackend.writeData(Data("first".utf8), account: account)
            #expect(try sysBackend.readData(account: account) == Data("first".utf8))
            try sysBackend.writeData(Data("second".utf8), account: account)
            #expect(try sysBackend.readData(account: account) == Data("second".utf8))
            let entries = try sysBackend.allEntries(withPrefix: "test.account.")
            #expect(entries.count == 1)
            try sysBackend.delete(account: account)
            #expect(try sysBackend.readData(account: account) == nil)
            #expect(try sysBackend.allEntries(withPrefix: "test.account.").isEmpty)
        } catch KeychainStoreError.unexpectedStatus(let status) where status == errSecMissingEntitlement {
            // Expected on CODE_SIGNING_ALLOWED=NO simulator test runs without a keychain-access-groups entitlement.
            _ = try? sysBackend.writeData(Data("x".utf8), account: account)
            _ = try? sysBackend.allEntries(withPrefix: "test.")
            _ = try? sysBackend.delete(account: account)
        }

        // KeychainStoreError descriptions
        #expect(!(KeychainStoreError.unexpectedStatus(-25300).errorDescription ?? "").isEmpty)
        #expect(!(KeychainStoreError.encodingFailed.errorDescription ?? "").isEmpty)

        // KeychainIdentityStore customDeviceName, removeDeviceSecret, removeDeviceSecrets, orphan recovery
        let idStore = KeychainIdentityStore.inMemory()
        try await idStore.setCustomDeviceName("  Living Room iPad  ")
        #expect(try await idStore.customDeviceName() == "Living Room iPad")
        try await idStore.setCustomDeviceName("   ")
        #expect(try await idStore.customDeviceName() == nil)

        // Orphan recovery when 1 orphaned host secret exists and no backup exists
        try await idStore.setDeviceSecret("orphan-secret-xyz", for: "old-host-uuid")
        let freshProfile = HostProfile(id: "new-host-uuid", displayName: "Mac", host: "192.168.1.99", port: 8080, mDNSHostname: "studio.local")
        #expect(try await idStore.resolveDeviceSecret(for: freshProfile) == "orphan-secret-xyz")
        try await idStore.removeDeviceSecrets(for: freshProfile)
        try await idStore.removeDeviceSecret(for: "old-host-uuid")
        #expect(try await idStore.resolveDeviceSecret(for: freshProfile) == nil)

        // UserDefaultsPersistence & HostProfileStore
        let suiteName = "org.ksholokhov.amr.tests.\(UUID().uuidString)"
        let ud = UserDefaults(suiteName: suiteName)!
        defer { ud.removePersistentDomain(forName: suiteName) }
        let kv = UserDefaultsPersistence(defaults: ud)
        kv.set(Data("abc".utf8), forKey: "k1")
        #expect(kv.data(forKey: "k1") == Data("abc".utf8))
        kv.set(nil as Data?, forKey: "k1")
        #expect(kv.data(forKey: "k1") == nil)
        kv.set("val", forKey: "s1")
        #expect(kv.string(forKey: "s1") == "val")
        kv.set(nil as String?, forKey: "s1")
        #expect(kv.string(forKey: "s1") == nil)

        let hostStore = HostProfileStore(persistence: kv)
        let p1 = HostProfile(id: "h1", displayName: "Mac 1", host: "fe80::1%en0", port: 8443, mDNSHostname: "mac1.local", isTLS: true)
        #expect(p1.formattedHostForURL == "[fe80::1%25en0]")
        #expect(p1.webSocketURL?.absoluteString == "wss://[fe80::1%25en0]:8443/")
        #expect(p1.httpBaseURL?.absoluteString == "https://[fe80::1%25en0]:8443")

        await hostStore.upsert(p1)
        await hostStore.setLastActiveHostId("h1")
        #expect(await hostStore.activeProfile()?.id == "h1")
        await hostStore.setPreferHardwareVolumeControls(true)
        #expect(await hostStore.preferHardwareVolumeControls() == true)
        await hostStore.setPreferHardwareVolumeControls(false)
        #expect(await hostStore.preferHardwareVolumeControls() == false)
        await hostStore.remove(id: "h1")
        #expect(await hostStore.activeProfile() == nil)
    }

    // MARK: - Live Activity Attributes & App Intents

    @Test("AMRPlaybackActivityAttributes & AMRPlaybackCommandIntent dispatch all commands")
    @MainActor
    func liveActivityAttributesAndAppIntents() async throws {
        let state = AMRPlaybackActivityAttributes.ContentState(
            trackTitle: "Midnight in Kyoto",
            artistName: "Kenji Sato Trio",
            albumName: "Blue Note",
            qualityLabel: "BIT-PERFECT • 192 KHZ / 24-BIT",
            isPlaying: true,
            isFavorited: true,
            progress: 45,
            duration: 240,
            playbackStartDate: Date(),
            playbackEndDate: Date().addingTimeInterval(195),
            tintRGB: [250, 35, 59],
            artworkJPEGData: Data([0xFF, 0xD8])
        )
        let attrs = AMRPlaybackActivityAttributes(hostName: "Studio Mac")
        #expect(attrs.hostName == "Studio Mac")
        let stateRT = try JSONDecoder().decode(AMRPlaybackActivityAttributes.ContentState.self, from: JSONEncoder().encode(state))
        #expect(stateRT == state)

        // AppEnum metadata & package
        _ = AMRPlaybackIntentCommand.typeDisplayRepresentation
        #expect(AMRPlaybackIntentCommand.caseDisplayRepresentations.count == 10)
        _ = AMRDSPPresetIntentOption.typeDisplayRepresentation
        #expect(AMRDSPPresetIntentOption.caseDisplayRepresentations.count == 6)
        _ = AMRKitAppIntentsPackage()
        _ = AMRPlaybackCommandIntent.title
        _ = AMRPlaybackCommandIntent.description
        _ = AMRPlaybackCommandIntent.openAppWhenRun
        _ = AMRPlayMyStationIntent.title
        _ = AMRPlayMyStationIntent.description
        _ = AMRPlayMyStationIntent.openAppWhenRun
        _ = AMRTogglePlayPauseIntent.title
        _ = AMRTogglePlayPauseIntent.description
        _ = AMRTogglePlayPauseIntent.openAppWhenRun
        _ = AMRNextTrackIntent.title
        _ = AMRNextTrackIntent.description
        _ = AMRNextTrackIntent.openAppWhenRun
        _ = AMRToggleLateNightIntent.title
        _ = AMRToggleLateNightIntent.description
        _ = AMRToggleLateNightIntent.openAppWhenRun

        let store = AMRSessionStore(
            deviceName: "Intent iPhone",
            deviceType: .mobile,
            identityStore: .inMemory(),
            hostProfileStore: .inMemory()
        )
        await store.startDemoMode()
        try await Task.sleep(for: .milliseconds(120))

        var callbackCount = 0
        AMRPlaybackIntentDispatcher.shared.bind(to: store)
        AMRPlaybackIntentDispatcher.shared.onAfterCommandExecuted = { _ in
            callbackCount += 1
        }
        defer { AMRPlaybackIntentDispatcher.shared.onAfterCommandExecuted = nil }

        _ = try await AMRPlaybackCommandIntent().perform()
        _ = try await AMRPlaybackCommandIntent(command: .previousTrack).perform()
        _ = try await AMRPlaybackCommandIntent(command: .toggleFavorite).perform()
        _ = try await AMRPlaybackCommandIntent(command: .toggleVoiceDucking).perform()
        _ = try await AMRPlayMyStationIntent().perform()
        _ = try await AMRTogglePlayPauseIntent().perform()
        _ = try await AMRNextTrackIntent().perform()
        _ = try await AMRToggleLateNightIntent().perform()

        #expect(callbackCount == 8)
    }

    // MARK: - ArtworkCacheManager

    @Test("ArtworkCacheManager resolves bundled covers, data URIs, transport fetches, disk cache, and SVG fallbacks")
    func artworkCacheManagerComprehensive() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("AMRArtworkCacheTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cache = ArtworkCacheManager(diskDirectoryURL: tempDir)

        // Bundled asset mapping
        #expect(ArtworkCacheManager.bundledAssetName(for: "/assets/stations/my_station.png") == "CoverPersonal")
        #expect(ArtworkCacheManager.bundledAssetName(for: "/assets/stations/discovery.png") == "CoverDiscovery")
        #expect(ArtworkCacheManager.bundledAssetName(for: "/assets/stations/apple_music_1.png") == "CoverAppleMusic1")
        #expect(ArtworkCacheManager.bundledAssetName(for: "/assets/stations/heavy_rotation.png") == "CoverHits")
        #expect(ArtworkCacheManager.bundledAssetName(for: "/assets/stations/jazz.png") == "CoverJazz")
        #expect(ArtworkCacheManager.bundledAssetName(for: "asset://unknown") == "CoverPersonal")
        #expect(ArtworkCacheManager.bundledAssetName(for: "https://cdn.example.com/art.jpg") == nil)

        #expect(try await cache.resolveArtwork(for: "/assets/stations/rock.png") == .bundledAsset("CoverRock"))

        // Inline data:image URIs (base64 & percent-encoded)
        let rawBytes = Data([1, 2, 3, 4])
        let b64URI = "data:image/png;base64,\(rawBytes.base64EncodedString())"
        #expect(try await cache.resolveArtwork(for: b64URI) == .imageData(rawBytes))
        let plainURI = "data:image/svg+xml,hello%20world"
        #expect(try await cache.resolveArtwork(for: plainURI) == .imageData(Data("hello world".utf8)))

        // Empty URL & missing transport errors
        do {
            _ = try await cache.resolveArtwork(for: "   ")
            Issue.record("Expected invalidURL")
        } catch AMRTransportError.invalidURL {}

        do {
            _ = try await cache.resolveArtwork(for: "/api/artwork?id=1", transport: nil)
            Issue.record("Expected notConnected")
        } catch AMRTransportError.notConnected {}

        // Mock HTTP transport returning PNG bytes & SVG payloads
        actor StubArtworkTransport: AMRTransportProtocol {
            nonisolated let isDemo = false
            var activeProfile: HostProfile? { nil }
            nonisolated let events = AsyncStream<AMRIncomingEvent> { $0.finish() }
            var fetchCount = 0
            func connect(to profile: HostProfile, registration: AMRClientRegistrationInfo) async {}
            func disconnect() async {}
            func reconnectNow() async {}
            func updateRegistration(_ registration: AMRClientRegistrationInfo) async {}
            func send(action: String, params: [String: AnyCodable]) async throws {}
            func request(action: String, params: [String: AnyCodable], timeout: Duration) async throws -> AMRRPCEnvelope {
                AMRRPCEnvelope(action: action, status: "ok", dataJSON: Data("{}".utf8))
            }
            func fetchHTTPData(pathAndQuery: String) async throws -> Data {
                fetchCount += 1
                if pathAndQuery.contains("svg") {
                    return Data("<svg xmlns='http://www.w3.org/2000/svg'></svg>".utf8)
                }
                return Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A])
            }
        }
        let stub = StubArtworkTransport()

        // First fetch -> hits transport + writes memory + disk (triggers trim check on write #40)
        let first = try await cache.resolveArtwork(for: "/api/artwork?id=cover1", transport: stub)
        #expect(first == .imageData(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A])))
        #expect(await stub.fetchCount == 1)

        // Second fetch -> hits memory cache
        let second = try await cache.resolveArtwork(for: "/api/artwork?id=cover1", transport: stub)
        #expect(second == first)
        #expect(await stub.fetchCount == 1)

        // Fresh cache instance on same diskDirectoryURL -> hits disk cache!
        let secondCache = ArtworkCacheManager(diskDirectoryURL: tempDir)
        let fromDisk = try await secondCache.resolveArtwork(for: "/api/artwork?id=cover1", transport: stub)
        #expect(fromDisk == first)
        #expect(await stub.fetchCount == 1)

        // SVG station responses map cleanly to bundled raster covers
        #expect(try await cache.resolveArtwork(for: "/api/heavy_svg", transport: stub) == .bundledAsset("CoverHits"))
        #expect(try await cache.resolveArtwork(for: "/api/discovery_svg", transport: stub) == .bundledAsset("CoverDiscovery"))
        #expect(try await cache.resolveArtwork(for: "/api/other_svg", transport: stub) == .bundledAsset("CoverPersonal"))

        await cache.clearCache()
        #expect(FileManager.default.fileExists(atPath: tempDir.path) == false)
    }

    @Test("AMRWatchSyncPayload round-trips active host, saved hosts, Demo Mode, and LAN invite token for WatchConnectivity")
    func watchSyncPayloadRoundTrip() throws {
        let host = HostProfile(
            id: "mac-studio",
            displayName: "Studio Mac",
            host: "studio.local",
            port: 8080,
            resolvedIP: "192.168.1.50",
            mDNSHostname: "studio.local",
            serverVersion: "3.1.0"
        )
        let payload = AMRWatchSyncPayload(
            activeHost: host,
            savedHosts: [host],
            isDemoMode: false,
            inviteToken: "inv-watch-999"
        )
        let dict = payload.toWatchConnectivityDictionary()
        let decoded = try #require(AMRWatchSyncPayload.fromWatchConnectivityDictionary(dict))
        #expect(decoded.activeHost == host)
        #expect(decoded.savedHosts == [host])
        #expect(decoded.isDemoMode == false)
        #expect(decoded.inviteToken == "inv-watch-999")

        #expect(AMRWatchSyncPayload.fromWatchConnectivityDictionary([:]) == nil)
        #expect(AMRWatchSyncPayload.fromWatchConnectivityDictionary([AMRWatchSyncPayload.contextPayloadKey: Data("bad".utf8)]) == nil)
    }

    @Test("AMR 3.1.x Dec 16-22 server parity: format detection, Atmos pill, TrackInfo fallbacks, ClockGridPolicy, and AudioOutputDevice network flags")
    func amrLatestParityChecks() throws {
        // 1. TrackInfo canonical signature & resolvedArtworkPath fallbacks
        let directTrack = TrackInfo(id: "12345678", name: "So What", artist: "Miles Davis", album: "Kind of Blue", duration: 545, artworkUrl: "https://cdn.example/cover.jpg")
        #expect(directTrack.canonicalTrackSignature == "miles davis|so what")
        #expect(directTrack.resolvedArtworkPath == "https://cdn.example/cover.jpg")

        let b64Track = TrackInfo(id: "1", name: "B64", artist: "Art", album: "Alb", duration: 100, artworkUrl: "", artworkDataBase64: "AAAA")
        #expect(b64Track.resolvedArtworkPath == "data:image/jpeg;base64,AAAA")

        let localTrack = TrackInfo(id: "42", numericId: 42, name: "Local", artist: "Art", album: "Alb", duration: 100, artworkUrl: "", isLocal: true)
        #expect(localTrack.resolvedArtworkPath == "/api/artwork/track?id=42")

        let searchTrack = TrackInfo(id: "catalog:1440818890", name: "Blue", artist: "Miles", album: "KoB", duration: 200, artworkUrl: "")
        #expect(searchTrack.resolvedArtworkPath.contains("/api/artwork/search"))
        #expect(searchTrack.resolvedArtworkPath.contains("cid=1440818890"))

        // 2. PlayerStatus pending format detection & Dolby Atmos 48k shortQualityPill
        var detecting = PlayerStatus(playerState: "playing", position: 1.5, duration: 200, audioQuality: "Detecting Format…", sourceSampleRate: 48_000, sourceBitDepth: 24)
        #expect(detecting.isAwaitingFormatDetection == true)
        #expect(detecting.pwaQualityVerificationTier == .unverified)
        #expect(detecting.pwaQualityBadgeText.contains("DETECTING FORMAT"))
        #expect(!detecting.shortQualityPill.contains("ALAC"))

        detecting.audioQuality = "Dolby Atmos (48 kHz Downmix)"
        #expect(detecting.isAwaitingFormatDetection == false)
        #expect(detecting.shortQualityPill == "Dolby Atmos")
        #expect(detecting.pwaQualityVerificationTier == .warning)

        // Hi-Res 192kHz -> DSD256 is verified (green), whereas 44.1kHz -> DSD256 is conversion (purple), and DSD64 on 192kHz is warning
        let hiResDsd = PlayerStatus(playerState: "playing", position: 10, duration: 200, audioQuality: "Hi-Res Lossless", dspMode: "sdm_dop", dspOutputSampleRate: 11_289_600, sourceSampleRate: 192_000, sourceBitDepth: 24)
        #expect(hiResDsd.pwaQualityVerificationTier == .verified)
        let cdDsd = PlayerStatus(playerState: "playing", position: 10, duration: 200, audioQuality: "Lossless", dspMode: "sdm_dop", dspOutputSampleRate: 11_289_600, sourceSampleRate: 44_100, sourceBitDepth: 16)
        #expect(cdDsd.pwaQualityVerificationTier == .conversion)
        let weakDsd = PlayerStatus(playerState: "playing", position: 10, duration: 200, audioQuality: "Hi-Res Lossless", dspMode: "sdm_dop", dspOutputSampleRate: 2_822_400, sourceSampleRate: 192_000, sourceBitDepth: 24)
        #expect(weakDsd.isInsufficientDsd == true)
        #expect(weakDsd.pwaQualityVerificationTier == .warning)

        // 3. ClockGridPolicy forceDualGridDoP & legacy hybrid48kPCM fallback
        let forced = try JSONDecoder().decode(ClockGridPolicy.self, from: Data(#""forceDualGridDoP""#.utf8))
        #expect(forced == .forceDualGridDoP)
        let legacy = try JSONDecoder().decode(ClockGridPolicy.self, from: Data(#""hybrid48kPCM""#.utf8))
        #expect(legacy == .adaptiveDualGrid)

        // 4. AudioOutputDevice broad isDLNA detection & capability subtitle
        let netDev = try JSONDecoder().decode(AudioOutputDevice.self, from: Data(#"{"id":9,"uid":"dlna:nanopi","name":"NanoPi NEO3","is_network":true,"is_sdm_link":true,"supports_native_dsd":true,"max_dsd_rate":512,"max_sample_rate":768000,"preferred_dsd_container":"dsd_u32_be","sdm_link_transport":"udp_iso"}"#.utf8))
        #expect(netDev.isDLNA == true)
        #expect(netDev.isNetwork == true)
        #expect(netDev.localizedCapabilitySubtitle.contains("SDM-Link v1 UDP-ISO"))
        #expect(netDev.localizedCapabilitySubtitle.contains("DSD512"))
    }
}
