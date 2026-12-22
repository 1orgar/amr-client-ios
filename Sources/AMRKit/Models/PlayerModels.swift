import Foundation

// MARK: - Spectral Integrity & Upsampling Analysis

public struct SpectralAnalysisInfo: Codable, Sendable, Equatable {
    public var isEnabled: Bool
    public var isCached: Bool
    public var verdict: String
    public var verdictTitle: String
    public var verdictDescription: String
    public var isAuthentic: Bool
    public var sampleRate: Int
    public var claimedBitDepth: Int
    public var effectiveBitDepth: Int
    public var isZeroPadded: Bool
    public var cutoffFrequencyHz: Double
    public var nyquistFrequencyHz: Double
    public var ultrasonicEnergyDb: Double
    public var highBandEnergyDb: Double
    public var dynamicRangeCrestDb: Double
    public var analyzedFramesCount: Int
    public var rtaBands: [Double]
    public var ttDrScore: Int?
    public var ttDrStatus: String
    public var integratedLufs: Double?
    public var shortTermLufs: Double?
    public var momentaryLufs: Double?
    public var loudnessRangeLu: Double?
    public var truePeakDbtp: Double?
    public var ispClipCount: Int
    public var phaseCorrelation: Double
    public var stereoWidthPercent: Double
    public var channelBalanceDb: Double

    enum CodingKeys: String, CodingKey {
        case isEnabled = "is_enabled"
        case isCached = "is_cached"
        case verdict
        case verdictTitle = "verdict_title"
        case verdictDescription = "verdict_description"
        case isAuthentic = "is_authentic"
        case sampleRate = "sample_rate"
        case claimedBitDepth = "claimed_bit_depth"
        case effectiveBitDepth = "effective_bit_depth"
        case isZeroPadded = "is_zero_padded"
        case cutoffFrequencyHz = "cutoff_frequency_hz"
        case nyquistFrequencyHz = "nyquist_frequency_hz"
        case ultrasonicEnergyDb = "ultrasonic_energy_db"
        case highBandEnergyDb = "high_band_energy_db"
        case dynamicRangeCrestDb = "dynamic_range_crest_db"
        case analyzedFramesCount = "analyzed_frames_count"
        case rtaBands = "rta_bands"
        case ttDrScore = "tt_dr_score"
        case ttDrStatus = "tt_dr_status"
        case integratedLufs = "integrated_lufs"
        case shortTermLufs = "short_term_lufs"
        case momentaryLufs = "momentary_lufs"
        case loudnessRangeLu = "loudness_range_lu"
        case truePeakDbtp = "true_peak_dbtp"
        case ispClipCount = "isp_clip_count"
        case phaseCorrelation = "phase_correlation"
        case stereoWidthPercent = "stereo_width_percent"
        case channelBalanceDb = "channel_balance_db"
    }

    public init(
        isEnabled: Bool = true,
        isCached: Bool = false,
        verdict: String = "analyzing",
        verdictTitle: String = AMRLocalization.string("signal.spectral.analyzing", en: "Spectral Analysis…", ru: "Спектральный анализ…"),
        verdictDescription: String = "",
        isAuthentic: Bool = true,
        sampleRate: Int = 44100,
        claimedBitDepth: Int = 16,
        effectiveBitDepth: Int = 16,
        isZeroPadded: Bool = false,
        cutoffFrequencyHz: Double = 22050,
        nyquistFrequencyHz: Double = 22050,
        ultrasonicEnergyDb: Double = -96.0,
        highBandEnergyDb: Double = -45.0,
        dynamicRangeCrestDb: Double = 12.0,
        analyzedFramesCount: Int = 0,
        rtaBands: [Double] = Array(repeating: 0.0, count: 32),
        ttDrScore: Int? = nil,
        ttDrStatus: String = "analyzing",
        integratedLufs: Double? = nil,
        shortTermLufs: Double? = nil,
        momentaryLufs: Double? = nil,
        loudnessRangeLu: Double? = nil,
        truePeakDbtp: Double? = nil,
        ispClipCount: Int = 0,
        phaseCorrelation: Double = 1.0,
        stereoWidthPercent: Double = 0.0,
        channelBalanceDb: Double = 0.0
    ) {
        self.isEnabled = isEnabled
        self.isCached = isCached
        self.verdict = verdict
        self.verdictTitle = verdictTitle
        self.verdictDescription = verdictDescription
        self.isAuthentic = isAuthentic
        self.sampleRate = sampleRate
        self.claimedBitDepth = claimedBitDepth
        self.effectiveBitDepth = effectiveBitDepth
        self.isZeroPadded = isZeroPadded
        self.cutoffFrequencyHz = cutoffFrequencyHz
        self.nyquistFrequencyHz = nyquistFrequencyHz
        self.ultrasonicEnergyDb = ultrasonicEnergyDb
        self.highBandEnergyDb = highBandEnergyDb
        self.dynamicRangeCrestDb = dynamicRangeCrestDb
        self.analyzedFramesCount = analyzedFramesCount
        self.rtaBands = rtaBands
        self.ttDrScore = ttDrScore
        self.ttDrStatus = ttDrStatus
        self.integratedLufs = integratedLufs
        self.shortTermLufs = shortTermLufs
        self.momentaryLufs = momentaryLufs
        self.loudnessRangeLu = loudnessRangeLu
        self.truePeakDbtp = truePeakDbtp
        self.ispClipCount = ispClipCount
        self.phaseCorrelation = phaseCorrelation
        self.stereoWidthPercent = stereoWidthPercent
        self.channelBalanceDb = channelBalanceDb
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.isCached = try container.decodeIfPresent(Bool.self, forKey: .isCached) ?? false
        self.verdict = try container.decodeIfPresent(String.self, forKey: .verdict) ?? "analyzing"
        self.verdictTitle = try container.decodeIfPresent(String.self, forKey: .verdictTitle)
            ?? AMRLocalization.string("signal.spectral.analyzing", en: "Spectral Analysis…", ru: "Спектральный анализ…")
        self.verdictDescription = try container.decodeIfPresent(String.self, forKey: .verdictDescription) ?? ""
        self.isAuthentic = try container.decodeIfPresent(Bool.self, forKey: .isAuthentic) ?? true
        self.sampleRate = try container.decodeIfPresent(Int.self, forKey: .sampleRate) ?? 44100
        self.claimedBitDepth = try container.decodeIfPresent(Int.self, forKey: .claimedBitDepth) ?? 16
        self.effectiveBitDepth = try container.decodeIfPresent(Int.self, forKey: .effectiveBitDepth) ?? 16
        self.isZeroPadded = try container.decodeIfPresent(Bool.self, forKey: .isZeroPadded) ?? false
        self.cutoffFrequencyHz = try container.decodeIfPresent(Double.self, forKey: .cutoffFrequencyHz) ?? 22050
        self.nyquistFrequencyHz = try container.decodeIfPresent(Double.self, forKey: .nyquistFrequencyHz) ?? 22050
        self.ultrasonicEnergyDb = try container.decodeIfPresent(Double.self, forKey: .ultrasonicEnergyDb) ?? -96.0
        self.highBandEnergyDb = try container.decodeIfPresent(Double.self, forKey: .highBandEnergyDb) ?? -45.0
        self.dynamicRangeCrestDb = try container.decodeIfPresent(Double.self, forKey: .dynamicRangeCrestDb) ?? 12.0
        self.analyzedFramesCount = try container.decodeIfPresent(Int.self, forKey: .analyzedFramesCount) ?? 0
        self.rtaBands = try container.decodeIfPresent([Double].self, forKey: .rtaBands) ?? Array(repeating: 0.0, count: 32)
        self.ttDrScore = try container.decodeIfPresent(Int.self, forKey: .ttDrScore)
        self.ttDrStatus = try container.decodeIfPresent(String.self, forKey: .ttDrStatus) ?? "analyzing"
        self.integratedLufs = try container.decodeIfPresent(Double.self, forKey: .integratedLufs)
        self.shortTermLufs = try container.decodeIfPresent(Double.self, forKey: .shortTermLufs)
        self.momentaryLufs = try container.decodeIfPresent(Double.self, forKey: .momentaryLufs)
        self.loudnessRangeLu = try container.decodeIfPresent(Double.self, forKey: .loudnessRangeLu)
        self.truePeakDbtp = try container.decodeIfPresent(Double.self, forKey: .truePeakDbtp)
        self.ispClipCount = try container.decodeIfPresent(Int.self, forKey: .ispClipCount) ?? 0
        self.phaseCorrelation = try container.decodeIfPresent(Double.self, forKey: .phaseCorrelation) ?? 1.0
        self.stereoWidthPercent = try container.decodeIfPresent(Double.self, forKey: .stereoWidthPercent) ?? 0.0
        self.channelBalanceDb = try container.decodeIfPresent(Double.self, forKey: .channelBalanceDb) ?? 0.0
    }
}

// MARK: - Track Info

public struct TrackInfo: Codable, Sendable, Identifiable, Equatable, Hashable {
    public var id: String
    public var numericId: Int?
    public var name: String
    public var artist: String
    public var album: String
    public var duration: Double
    public var hasArtwork: Bool
    public var artworkUrl: String
    public var artworkDataBase64: String?
    public var favorited: Bool
    public var isLocal: Bool?
    public var inLibrary: Bool?
    public var playedCount: Int?
    public var playedDate: Double?
    public var dateAdded: Double?
    public var url: String?
    public var previewUrl: String?
    public var index: Int?
    public var isCurrent: Bool?
    public var sampleRate: Int?
    public var bitDepth: Int?
    public var bitRate: Int?
    public var catalogId: String?
    public var persistentId: String?

    public var isLikelyInLibrary: Bool {
        inLibrary == true || isLocal == true
    }

    /// Canonical track identity signature matching AMR PWA `getCanonicalTrackSignature(t)`.
    /// Used to deduplicate same-track artwork URL upgrades and Vision palette lookups across ID changes.
    public var canonicalTrackSignature: String {
        let normArtist = Self.normalizedMatchToken(artist)
        let normName = Self.normalizedMatchToken(name)
        if !normName.isEmpty || !normArtist.isEmpty {
            return "\(normArtist)|\(normName)"
        }
        if let cat = Self.extractStableCatalogId(catalogId: catalogId, id: id) {
            return "cid:\(cat)"
        }
        let trimmedId = id.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedId.isEmpty ? "" : "id:\(trimmedId)"
    }

    /// Best-available artwork path matching AMR PWA `getArtworkSrc`:
    /// 1) Explicit `artworkUrl`
    /// 2) Embedded `data:image/jpeg;base64,<artworkDataBase64>`
    /// 3) Local track endpoint `/api/artwork/track?id=<numericId>`
    /// 4) Catalog/metadata search fallback `/api/artwork/search?name=...&artist=...&album=...&cid=...`
    public var resolvedArtworkPath: String {
        let direct = artworkUrl.trimmingCharacters(in: .whitespacesAndNewlines)
        if !direct.isEmpty {
            return direct
        }
        if let b64 = artworkDataBase64?.trimmingCharacters(in: .whitespacesAndNewlines), !b64.isEmpty {
            if b64.hasPrefix("data:") {
                return b64
            }
            return "data:image/jpeg;base64,\(b64)"
        }
        if isLocal == true, let numId = numericId, numId > 0 {
            return "/api/artwork/track?id=\(numId)"
        }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanArtist = artist.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanAlbum = album.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty || !cleanArtist.isEmpty else {
            return ""
        }
        var items: [URLQueryItem] = []
        if !cleanName.isEmpty { items.append(URLQueryItem(name: "name", value: cleanName)) }
        if !cleanArtist.isEmpty { items.append(URLQueryItem(name: "artist", value: cleanArtist)) }
        if !cleanAlbum.isEmpty { items.append(URLQueryItem(name: "album", value: cleanAlbum)) }
        if let cid = Self.extractNumericCatalogId(catalogId: catalogId, id: id) {
            items.append(URLQueryItem(name: "cid", value: cid))
        }
        var comps = URLComponents()
        comps.path = "/api/artwork/search"
        comps.queryItems = items
        return comps.string ?? ""
    }

    private static func extractNumericCatalogId(catalogId: String?, id: String) -> String? {
        for raw in [catalogId ?? "", id] {
            var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.lowercased().hasPrefix("catalog:") {
                trimmed = String(trimmed.dropFirst("catalog:".count))
            }
            if trimmed.count >= 7, trimmed.allSatisfy(\.isNumber) {
                return trimmed
            }
        }
        return nil
    }

    /// Collision-free track identity match matching AMR PWA `tracksMatchClient`:
    /// prioritizes stable Apple Music catalog IDs and persistent hex IDs before falling back to title + artist.
    public func matchesTrack(_ other: TrackInfo) -> Bool {
        let lhsCat = Self.extractStableCatalogId(catalogId: catalogId, id: id)
        let rhsCat = Self.extractStableCatalogId(catalogId: other.catalogId, id: other.id)
        if let lhsCat, let rhsCat {
            return lhsCat == rhsCat
        }
        let lhsPid = Self.extractStablePersistentHex(persistentId)
        let rhsPid = Self.extractStablePersistentHex(other.persistentId)
        if let lhsPid, let rhsPid {
            return lhsPid == rhsPid
        }
        if let lhsNum = numericId, let rhsNum = other.numericId, lhsNum >= 5_000_000, rhsNum >= 5_000_000 {
            return lhsNum == rhsNum
        }
        let lhsName = Self.normalizedMatchToken(name)
        let rhsName = Self.normalizedMatchToken(other.name)
        guard !lhsName.isEmpty, lhsName == rhsName else { return false }
        if let lhsNum = numericId, let rhsNum = other.numericId, lhsNum > 0, lhsNum == rhsNum {
            return true
        }
        let lhsArtist = Self.normalizedMatchToken(artist)
        let rhsArtist = Self.normalizedMatchToken(other.artist)
        if !lhsArtist.isEmpty, !rhsArtist.isEmpty {
            return lhsArtist == rhsArtist
        }
        return true
    }

    private static func extractStableCatalogId(catalogId: String?, id: String) -> String? {
        for raw in [catalogId ?? "", id] {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if trimmed.count >= 7, trimmed.allSatisfy(\.isNumber) {
                return trimmed
            }
            if trimmed.hasPrefix("i."), trimmed.count > 4 {
                return trimmed
            }
        }
        return nil
    }

    private static func extractStablePersistentHex(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let upper = raw.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard (8...32).contains(upper.count), upper.allSatisfy(\.isHexDigit) else { return nil }
        return upper
    }

    private static func normalizedMatchToken(_ raw: String) -> String {
        raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    public var formattedDuration: String {
        guard duration > 0 else { return "0:00" }
        let total = Int(duration)
        let mins = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", mins, secs)
    }

    /// Extracts a genuine Apple Music catalog **album** ID from `url` (`/album/<slug>/<albumId>`),
    /// ignoring `?i=<songId>` and `/song/<songId>` so song IDs are never mistaken for album IDs.
    public var extractedCatalogAlbumId: String? {
        guard let rawURL = url?.trimmingCharacters(in: .whitespacesAndNewlines), !rawURL.isEmpty else {
            return nil
        }
        let pathPart = String(rawURL.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
            .split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
        guard pathPart.contains("/album/") else { return nil }
        let segments = pathPart.split(separator: "/").map(String.init)
        guard let albumIdx = segments.firstIndex(of: "album") else { return nil }
        let tail = segments.dropFirst(albumIdx + 1)
        for candidate in tail.reversed() {
            if candidate.count >= 7, candidate.allSatisfy(\.isNumber) {
                return candidate
            }
        }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case id
        case numericId = "numeric_id"
        case numericIdCamel = "numericId"
        case name
        case artist
        case album
        case duration
        case hasArtwork = "has_artwork"
        case artworkUrl = "artwork_url"
        case artwork
        case artworkDataBase64 = "artwork_data_base64"
        case favorited
        case isLocal = "is_local"
        case isLocalCamel = "isLocal"
        case inLibrary = "in_library"
        case inLibraryCamel = "inLibrary"
        case playedCount = "played_count"
        case playedDate = "played_date"
        case dateAdded = "date_added"
        case url
        case previewUrl = "preview_url"
        case index
        case isCurrent = "is_current"
        case sampleRate = "sample_rate"
        case bitDepth = "bit_depth"
        case bitRate = "bit_rate"
        case catalogId = "catalog_id"
        case persistentId = "persistent_id"
    }

    public init(
        id: String = UUID().uuidString,
        numericId: Int? = nil,
        name: String = "",
        artist: String = "",
        album: String = "",
        duration: Double = 0,
        hasArtwork: Bool = false,
        artworkUrl: String = "",
        artworkDataBase64: String? = nil,
        favorited: Bool = false,
        isLocal: Bool? = true,
        inLibrary: Bool? = nil,
        playedCount: Int? = nil,
        playedDate: Double? = nil,
        dateAdded: Double? = nil,
        url: String? = nil,
        previewUrl: String? = nil,
        index: Int? = nil,
        isCurrent: Bool? = nil,
        sampleRate: Int? = nil,
        bitDepth: Int? = nil,
        bitRate: Int? = nil,
        catalogId: String? = nil,
        persistentId: String? = nil
    ) {
        self.id = id
        self.numericId = numericId
        self.name = name
        self.artist = artist
        self.album = album
        self.duration = duration
        self.hasArtwork = hasArtwork
        self.artworkUrl = artworkUrl
        self.artworkDataBase64 = artworkDataBase64
        self.favorited = favorited
        self.isLocal = isLocal
        self.inLibrary = inLibrary
        self.playedCount = playedCount
        self.playedDate = playedDate
        self.dateAdded = dateAdded
        self.url = url
        self.previewUrl = previewUrl
        self.index = index
        self.isCurrent = isCurrent
        self.sampleRate = sampleRate
        self.bitDepth = bitDepth
        self.bitRate = bitRate
        self.catalogId = catalogId
        self.persistentId = persistentId
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let idStr = try? container.decodeIfPresent(String.self, forKey: .id) {
            self.id = idStr
        } else if let idInt = try? container.decodeIfPresent(Int.self, forKey: .id) {
            self.id = String(idInt)
        } else {
            self.id = UUID().uuidString
        }
        self.numericId = try container.decodeIfPresent(Int.self, forKey: .numericId)
            ?? container.decodeIfPresent(Int.self, forKey: .numericIdCamel)
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.artist = try container.decodeIfPresent(String.self, forKey: .artist) ?? ""
        self.album = try container.decodeIfPresent(String.self, forKey: .album) ?? ""
        self.duration = try container.decodeIfPresent(Double.self, forKey: .duration) ?? 0
        let decodedArtUrl = (try? container.decodeIfPresent(String.self, forKey: .artworkUrl))
            ?? (try? container.decodeIfPresent(String.self, forKey: .artwork))
            ?? ""
        self.artworkUrl = decodedArtUrl
        self.hasArtwork = (try? container.decodeIfPresent(Bool.self, forKey: .hasArtwork)) ?? !decodedArtUrl.isEmpty
        self.artworkDataBase64 = try container.decodeIfPresent(String.self, forKey: .artworkDataBase64)
        self.favorited = try container.decodeIfPresent(Bool.self, forKey: .favorited) ?? false
        self.isLocal = try container.decodeIfPresent(Bool.self, forKey: .isLocal)
            ?? container.decodeIfPresent(Bool.self, forKey: .isLocalCamel)
        self.inLibrary = try container.decodeIfPresent(Bool.self, forKey: .inLibrary)
            ?? container.decodeIfPresent(Bool.self, forKey: .inLibraryCamel)
        self.playedCount = try container.decodeIfPresent(Int.self, forKey: .playedCount)
        self.playedDate = try container.decodeIfPresent(Double.self, forKey: .playedDate)
        self.dateAdded = try container.decodeIfPresent(Double.self, forKey: .dateAdded)
        self.url = try container.decodeIfPresent(String.self, forKey: .url)
        self.previewUrl = try container.decodeIfPresent(String.self, forKey: .previewUrl)
        self.index = try container.decodeIfPresent(Int.self, forKey: .index)
        self.isCurrent = try container.decodeIfPresent(Bool.self, forKey: .isCurrent)
        self.sampleRate = try container.decodeIfPresent(Int.self, forKey: .sampleRate)
        self.bitDepth = try container.decodeIfPresent(Int.self, forKey: .bitDepth)
        self.bitRate = try container.decodeIfPresent(Int.self, forKey: .bitRate)
        self.catalogId = try container.decodeIfPresent(String.self, forKey: .catalogId)
        self.persistentId = try container.decodeIfPresent(String.self, forKey: .persistentId)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encodeIfPresent(numericId, forKey: .numericId)
        try container.encode(name, forKey: .name)
        try container.encode(artist, forKey: .artist)
        try container.encode(album, forKey: .album)
        try container.encode(duration, forKey: .duration)
        try container.encode(hasArtwork, forKey: .hasArtwork)
        try container.encode(artworkUrl, forKey: .artworkUrl)
        try container.encodeIfPresent(artworkDataBase64, forKey: .artworkDataBase64)
        try container.encode(favorited, forKey: .favorited)
        try container.encodeIfPresent(isLocal, forKey: .isLocal)
        try container.encodeIfPresent(inLibrary, forKey: .inLibrary)
        try container.encodeIfPresent(playedCount, forKey: .playedCount)
        try container.encodeIfPresent(playedDate, forKey: .playedDate)
        try container.encodeIfPresent(dateAdded, forKey: .dateAdded)
        try container.encodeIfPresent(url, forKey: .url)
        try container.encodeIfPresent(previewUrl, forKey: .previewUrl)
        try container.encodeIfPresent(index, forKey: .index)
        try container.encodeIfPresent(isCurrent, forKey: .isCurrent)
        try container.encodeIfPresent(sampleRate, forKey: .sampleRate)
        try container.encodeIfPresent(bitDepth, forKey: .bitDepth)
        try container.encodeIfPresent(bitRate, forKey: .bitRate)
        try container.encodeIfPresent(catalogId, forKey: .catalogId)
        try container.encodeIfPresent(persistentId, forKey: .persistentId)
    }
}

// MARK: - Player Status

public struct PlayerStatus: Codable, Sendable, Equatable {
    public var playerState: String
    public var position: Double
    public var duration: Double
    public var volume: Int
    public var shuffle: Bool
    public var repeatMode: String
    public var playlist: String
    public var isRadio: Bool
    public var audioQuality: String
    public var isMusicAppRunning: Bool
    public var isDucked: Bool
    public var isVolumeLockedTo100: Bool
    public var track: TrackInfo?
    public var audioDeviceName: String?
    public var audioDeviceSampleRate: Double?
    public var audioDeviceBitDepth: Int?
    public var isBitPerfect: Bool?
    public var isClockSyncedDsp: Bool?
    public var isDacMutingGuardEnabled: Bool?
    public var dacMutingGuardMs: Int?
    public var spectralAnalysis: SpectralAnalysisInfo?
    public var ampVolumeControlEnabled: Bool?
    public var ampBrandName: String?
    public var ampVolume: Int?
    public var ampMaxVolume: Int?
    public var ampMuted: Bool?
    public var ampConnected: Bool?
    public var ampSoundCheckEnabled: Bool?
    public var ampLowVolSmartNormEnabled: Bool?
    public var ampSoundCheckGainDb: Double?
    public var ampSoundCheckOffset: Int?
    public var ampBaseVolume: Int?
    public var dspMode: String?
    public var dspBadge: String?
    public var dspProfile: String?
    public var dspOutputSampleRate: Int?
    public var dspDoPCarrierRate: Int?
    public var dspIsHogMode: Bool?
    public var dspIsIntegerMode: Bool?
    public var dspCpuLoadPercent: Double?
    public var dspRingBufferFillPercent: Double?
    public var isDlnaActive: Bool?
    public var roomCorrectionActive: Bool?
    public var roomProfileName: String?
    public var lateNightDrcMode: String?
    public var lateNightDrcEnabled: Bool?
    public var lateNightDrcProfile: String?
    public var lateNightDrcGainDb: Double?
    public var masteringDeclipMode: String?
    public var masteringDeclipRestoredDb: Double?
    public var masteringDeesserMode: String?
    public var masteringDeesserGainDb: Double?
    public var isBuffering: Bool?
    public var isStreamStalled: Bool?
    public var isStagingBuffer: Bool?
    public var loadingStage: String?
    public var sourceSampleRate: Int?
    public var sourceBitDepth: Int?
    public var sourceBitRate: Int?
    public var isStereoMasterEnforced: Bool?
    public var stopAfterCurrent: Bool?
    public var ampPoweredOn: Bool?
    public var ampWarmingUp: Bool?
    public var ampWarmupRemainingSec: Int?
    public var ampPowerOnDelaySec: Int?
    public var ampIdleStandbySec: Int?
    public var ampEndpoint: String?
    public var ampReconnecting: Bool?
    public var ampReconnectAttempt: Int?
    public var ampNextRetrySec: Int?
    public var ampLastError: String?
    public var dspConfiguredMode: String?
    public var hiresBridgeInstalled: Bool?
    public var dspTrellisOrder: Int?
    public var dspTrellisBranches: Int?
    public var dspConfiguredTrellisBranches: Int?
    public var dspTrellisGovernorActive: Bool?
    public var isUpnpNativeDsd: Bool?
    public var upnpDsdContainer: String?

    enum CodingKeys: String, CodingKey {
        case playerState = "player_state"
        case position
        case duration
        case volume
        case shuffle
        case repeatMode = "repeat"
        case playlist
        case isRadio = "is_radio"
        case audioQuality = "audio_quality"
        case isMusicAppRunning = "is_music_app_running"
        case isDucked = "is_ducked"
        case isVolumeLockedTo100 = "lock_volume_100"
        case track
        case audioDeviceName = "audio_device_name"
        case audioDeviceSampleRate = "audio_device_sample_rate"
        case audioDeviceBitDepth = "audio_device_bit_depth"
        case isBitPerfect = "is_bit_perfect"
        case isClockSyncedDsp = "is_clock_synced_dsp"
        case isDacMutingGuardEnabled = "dac_muting_guard_enabled"
        case dacMutingGuardMs = "dac_muting_guard_ms"
        case spectralAnalysis = "spectral_analysis"
        case ampVolumeControlEnabled = "amp_volume_control"
        case ampBrandName = "amp_brand_name"
        case ampVolume = "amp_volume"
        case ampMaxVolume = "amp_max_volume"
        case ampMuted = "amp_muted"
        case ampConnected = "amp_connected"
        case ampSoundCheckEnabled = "amp_soundcheck_enabled"
        case ampLowVolSmartNormEnabled = "amp_low_vol_smart_norm_enabled"
        case ampSoundCheckGainDb = "amp_soundcheck_gain_db"
        case ampSoundCheckOffset = "amp_soundcheck_offset"
        case ampBaseVolume = "amp_base_volume"
        case dspMode = "dsp_mode"
        case dspBadge = "dsp_badge"
        case dspProfile = "dsp_profile"
        case dspOutputSampleRate = "dsp_output_sample_rate"
        case dspDoPCarrierRate = "dsp_dop_carrier_rate"
        case dspIsHogMode = "dsp_is_hog_mode"
        case dspIsIntegerMode = "dsp_is_integer_mode"
        case dspCpuLoadPercent = "dsp_cpu_load_percent"
        case dspRingBufferFillPercent = "dsp_ring_buffer_fill_percent"
        case isDlnaActive = "is_dlna_active"
        case roomCorrectionActive = "room_correction_active"
        case roomProfileName = "room_profile_name"
        case lateNightDrcMode = "late_night_drc_mode"
        case lateNightDrcEnabled = "late_night_drc_enabled"
        case lateNightDrcProfile = "late_night_drc_profile"
        case lateNightDrcGainDb = "late_night_drc_gain_db"
        case masteringDeclipMode = "mastering_declip_mode"
        case masteringDeclipRestoredDb = "mastering_declip_restored_db"
        case masteringDeesserMode = "mastering_deesser_mode"
        case masteringDeesserGainDb = "mastering_deesser_gain_db"
        case isBuffering = "is_buffering"
        case isStreamStalled = "is_stream_stalled"
        case isStagingBuffer = "is_staging_buffer"
        case loadingStage = "loading_stage"
        case sourceSampleRate = "source_sample_rate"
        case sourceBitDepth = "source_bit_depth"
        case sourceBitRate = "source_bit_rate"
        case isStereoMasterEnforced = "stereo_master_enforced"
        case stopAfterCurrent = "stop_after_current"
        case ampPoweredOn = "amp_powered_on"
        case ampWarmingUp = "amp_warming_up"
        case ampWarmupRemainingSec = "amp_warmup_remaining_sec"
        case ampPowerOnDelaySec = "amp_power_on_delay_sec"
        case ampIdleStandbySec = "amp_idle_standby_sec"
        case ampEndpoint = "amp_endpoint"
        case ampReconnecting = "amp_reconnecting"
        case ampReconnectAttempt = "amp_reconnect_attempt"
        case ampNextRetrySec = "amp_next_retry_sec"
        case ampLastError = "amp_last_error"
        case dspConfiguredMode = "dsp_configured_mode"
        case hiresBridgeInstalled = "hires_bridge_installed"
        case dspTrellisOrder = "dsp_trellis_order"
        case dspTrellisBranches = "dsp_trellis_branches"
        case dspConfiguredTrellisBranches = "dsp_configured_trellis_branches"
        case dspTrellisGovernorActive = "dsp_trellis_governor_active"
        case isUpnpNativeDsd = "is_upnp_native_dsd"
        case upnpDsdContainer = "upnp_dsd_container"
    }

    public init(
        playerState: String = "stopped",
        position: Double = 0,
        duration: Double = 0,
        volume: Int = 25,
        shuffle: Bool = false,
        repeatMode: String = "off",
        playlist: String = "Music",
        isRadio: Bool = false,
        audioQuality: String = "Lossless (ALAC 24-bit/48kHz)",
        isMusicAppRunning: Bool = true,
        isDucked: Bool = false,
        isVolumeLockedTo100: Bool = true,
        track: TrackInfo? = nil,
        audioDeviceName: String? = nil,
        audioDeviceSampleRate: Double? = nil,
        audioDeviceBitDepth: Int? = nil,
        isBitPerfect: Bool? = nil,
        isClockSyncedDsp: Bool? = nil,
        isDacMutingGuardEnabled: Bool? = nil,
        dacMutingGuardMs: Int? = nil,
        spectralAnalysis: SpectralAnalysisInfo? = nil,
        ampVolumeControlEnabled: Bool? = nil,
        ampBrandName: String? = nil,
        ampVolume: Int? = nil,
        ampMaxVolume: Int? = nil,
        ampMuted: Bool? = nil,
        ampConnected: Bool? = nil,
        ampSoundCheckEnabled: Bool? = nil,
        ampLowVolSmartNormEnabled: Bool? = nil,
        ampSoundCheckGainDb: Double? = nil,
        ampSoundCheckOffset: Int? = nil,
        ampBaseVolume: Int? = nil,
        dspMode: String? = nil,
        dspBadge: String? = nil,
        dspProfile: String? = nil,
        dspOutputSampleRate: Int? = nil,
        dspDoPCarrierRate: Int? = nil,
        dspIsHogMode: Bool? = nil,
        dspIsIntegerMode: Bool? = nil,
        dspCpuLoadPercent: Double? = nil,
        dspRingBufferFillPercent: Double? = nil,
        isDlnaActive: Bool? = nil,
        roomCorrectionActive: Bool? = nil,
        roomProfileName: String? = nil,
        lateNightDrcMode: String? = nil,
        lateNightDrcEnabled: Bool? = nil,
        lateNightDrcProfile: String? = nil,
        lateNightDrcGainDb: Double? = nil,
        masteringDeclipMode: String? = nil,
        masteringDeclipRestoredDb: Double? = nil,
        masteringDeesserMode: String? = nil,
        masteringDeesserGainDb: Double? = nil,
        isBuffering: Bool? = nil,
        isStreamStalled: Bool? = nil,
        isStagingBuffer: Bool? = nil,
        loadingStage: String? = nil,
        sourceSampleRate: Int? = nil,
        sourceBitDepth: Int? = nil,
        sourceBitRate: Int? = nil,
        isStereoMasterEnforced: Bool? = nil,
        stopAfterCurrent: Bool? = nil,
        ampPoweredOn: Bool? = nil,
        ampWarmingUp: Bool? = nil,
        ampWarmupRemainingSec: Int? = nil,
        ampPowerOnDelaySec: Int? = nil,
        ampIdleStandbySec: Int? = nil,
        ampEndpoint: String? = nil,
        ampReconnecting: Bool? = nil,
        ampReconnectAttempt: Int? = nil,
        ampNextRetrySec: Int? = nil,
        ampLastError: String? = nil,
        dspConfiguredMode: String? = nil,
        hiresBridgeInstalled: Bool? = nil,
        dspTrellisOrder: Int? = nil,
        dspTrellisBranches: Int? = nil,
        dspConfiguredTrellisBranches: Int? = nil,
        dspTrellisGovernorActive: Bool? = nil,
        isUpnpNativeDsd: Bool? = nil,
        upnpDsdContainer: String? = nil
    ) {
        self.playerState = playerState
        self.position = position
        self.duration = duration
        self.volume = volume
        self.shuffle = shuffle
        self.repeatMode = repeatMode
        self.playlist = playlist
        self.isRadio = isRadio
        self.audioQuality = audioQuality
        self.isMusicAppRunning = isMusicAppRunning
        self.isDucked = isDucked
        self.isVolumeLockedTo100 = isVolumeLockedTo100
        self.track = track
        self.audioDeviceName = audioDeviceName
        self.audioDeviceSampleRate = audioDeviceSampleRate
        self.audioDeviceBitDepth = audioDeviceBitDepth
        self.isBitPerfect = isBitPerfect
        self.isClockSyncedDsp = isClockSyncedDsp
        self.isDacMutingGuardEnabled = isDacMutingGuardEnabled
        self.dacMutingGuardMs = dacMutingGuardMs
        self.spectralAnalysis = spectralAnalysis
        self.ampVolumeControlEnabled = ampVolumeControlEnabled
        self.ampBrandName = ampBrandName
        self.ampVolume = ampVolume
        self.ampMaxVolume = ampMaxVolume
        self.ampMuted = ampMuted
        self.ampConnected = ampConnected
        self.ampSoundCheckEnabled = ampSoundCheckEnabled
        self.ampLowVolSmartNormEnabled = ampLowVolSmartNormEnabled
        self.ampSoundCheckGainDb = ampSoundCheckGainDb
        self.ampSoundCheckOffset = ampSoundCheckOffset
        self.ampBaseVolume = ampBaseVolume
        self.dspMode = dspMode
        self.dspBadge = dspBadge
        self.dspProfile = dspProfile
        self.dspOutputSampleRate = dspOutputSampleRate
        self.dspDoPCarrierRate = dspDoPCarrierRate
        self.dspIsHogMode = dspIsHogMode
        self.dspIsIntegerMode = dspIsIntegerMode
        self.dspCpuLoadPercent = dspCpuLoadPercent
        self.dspRingBufferFillPercent = dspRingBufferFillPercent
        self.isDlnaActive = isDlnaActive
        self.roomCorrectionActive = roomCorrectionActive
        self.roomProfileName = roomProfileName
        self.lateNightDrcMode = lateNightDrcMode
        self.lateNightDrcEnabled = lateNightDrcEnabled
        self.lateNightDrcProfile = lateNightDrcProfile
        self.lateNightDrcGainDb = lateNightDrcGainDb
        self.masteringDeclipMode = masteringDeclipMode
        self.masteringDeclipRestoredDb = masteringDeclipRestoredDb
        self.masteringDeesserMode = masteringDeesserMode
        self.masteringDeesserGainDb = masteringDeesserGainDb
        self.isBuffering = isBuffering
        self.isStreamStalled = isStreamStalled
        self.isStagingBuffer = isStagingBuffer
        self.loadingStage = loadingStage
        self.sourceSampleRate = sourceSampleRate
        self.sourceBitDepth = sourceBitDepth
        self.sourceBitRate = sourceBitRate
        self.isStereoMasterEnforced = isStereoMasterEnforced
        self.stopAfterCurrent = stopAfterCurrent
        self.ampPoweredOn = ampPoweredOn
        self.ampWarmingUp = ampWarmingUp
        self.ampWarmupRemainingSec = ampWarmupRemainingSec
        self.ampPowerOnDelaySec = ampPowerOnDelaySec
        self.ampIdleStandbySec = ampIdleStandbySec
        self.ampEndpoint = ampEndpoint
        self.ampReconnecting = ampReconnecting
        self.ampReconnectAttempt = ampReconnectAttempt
        self.ampNextRetrySec = ampNextRetrySec
        self.ampLastError = ampLastError
        self.dspConfiguredMode = dspConfiguredMode
        self.hiresBridgeInstalled = hiresBridgeInstalled
        self.dspTrellisOrder = dspTrellisOrder
        self.dspTrellisBranches = dspTrellisBranches
        self.dspConfiguredTrellisBranches = dspConfiguredTrellisBranches
        self.dspTrellisGovernorActive = dspTrellisGovernorActive
        self.isUpnpNativeDsd = isUpnpNativeDsd
        self.upnpDsdContainer = upnpDsdContainer
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.playerState = try container.decodeIfPresent(String.self, forKey: .playerState) ?? "stopped"
        self.position = try container.decodeIfPresent(Double.self, forKey: .position) ?? 0
        self.duration = try container.decodeIfPresent(Double.self, forKey: .duration) ?? 0
        self.volume = container.decodeFlexibleIntIfPresent(forKey: .volume) ?? 25
        self.shuffle = try container.decodeIfPresent(Bool.self, forKey: .shuffle) ?? false
        self.repeatMode = try container.decodeIfPresent(String.self, forKey: .repeatMode) ?? "off"
        self.playlist = try container.decodeIfPresent(String.self, forKey: .playlist) ?? ""
        self.isRadio = try container.decodeIfPresent(Bool.self, forKey: .isRadio) ?? false
        self.audioQuality = try container.decodeIfPresent(String.self, forKey: .audioQuality) ?? "Lossless"
        self.isMusicAppRunning = try container.decodeIfPresent(Bool.self, forKey: .isMusicAppRunning) ?? true
        self.isDucked = try container.decodeIfPresent(Bool.self, forKey: .isDucked) ?? false
        self.isVolumeLockedTo100 = try container.decodeIfPresent(Bool.self, forKey: .isVolumeLockedTo100) ?? true
        self.track = try container.decodeIfPresent(TrackInfo.self, forKey: .track)
        self.audioDeviceName = try container.decodeIfPresent(String.self, forKey: .audioDeviceName)
        self.audioDeviceSampleRate = try container.decodeIfPresent(Double.self, forKey: .audioDeviceSampleRate)
        self.audioDeviceBitDepth = try container.decodeIfPresent(Int.self, forKey: .audioDeviceBitDepth)
        self.isBitPerfect = try container.decodeIfPresent(Bool.self, forKey: .isBitPerfect)
        self.isClockSyncedDsp = try container.decodeIfPresent(Bool.self, forKey: .isClockSyncedDsp)
        self.isDacMutingGuardEnabled = try container.decodeIfPresent(Bool.self, forKey: .isDacMutingGuardEnabled)
        self.dacMutingGuardMs = try container.decodeIfPresent(Int.self, forKey: .dacMutingGuardMs)
        self.spectralAnalysis = try container.decodeIfPresent(SpectralAnalysisInfo.self, forKey: .spectralAnalysis)
        self.ampVolumeControlEnabled = try container.decodeIfPresent(Bool.self, forKey: .ampVolumeControlEnabled)
        self.ampBrandName = try container.decodeIfPresent(String.self, forKey: .ampBrandName)
        self.ampVolume = try container.decodeIfPresent(Int.self, forKey: .ampVolume)
        self.ampMaxVolume = try container.decodeIfPresent(Int.self, forKey: .ampMaxVolume)
        self.ampMuted = try container.decodeIfPresent(Bool.self, forKey: .ampMuted)
        self.ampConnected = try container.decodeIfPresent(Bool.self, forKey: .ampConnected)
        self.ampSoundCheckEnabled = try container.decodeIfPresent(Bool.self, forKey: .ampSoundCheckEnabled)
        self.ampLowVolSmartNormEnabled = try container.decodeIfPresent(Bool.self, forKey: .ampLowVolSmartNormEnabled)
        self.ampSoundCheckGainDb = try container.decodeIfPresent(Double.self, forKey: .ampSoundCheckGainDb)
        self.ampSoundCheckOffset = try container.decodeIfPresent(Int.self, forKey: .ampSoundCheckOffset)
        self.ampBaseVolume = try container.decodeIfPresent(Int.self, forKey: .ampBaseVolume)
        self.dspMode = try container.decodeIfPresent(String.self, forKey: .dspMode)
        self.dspBadge = try container.decodeIfPresent(String.self, forKey: .dspBadge)
        self.dspProfile = try container.decodeIfPresent(String.self, forKey: .dspProfile)
        self.dspOutputSampleRate = try container.decodeIfPresent(Int.self, forKey: .dspOutputSampleRate)
        self.dspDoPCarrierRate = try container.decodeIfPresent(Int.self, forKey: .dspDoPCarrierRate)
        self.dspIsHogMode = try container.decodeIfPresent(Bool.self, forKey: .dspIsHogMode)
        self.dspIsIntegerMode = try container.decodeIfPresent(Bool.self, forKey: .dspIsIntegerMode)
        self.dspCpuLoadPercent = try container.decodeIfPresent(Double.self, forKey: .dspCpuLoadPercent)
        self.dspRingBufferFillPercent = try container.decodeIfPresent(Double.self, forKey: .dspRingBufferFillPercent)
        self.isDlnaActive = try container.decodeIfPresent(Bool.self, forKey: .isDlnaActive)
        self.roomCorrectionActive = try container.decodeIfPresent(Bool.self, forKey: .roomCorrectionActive)
        self.roomProfileName = try container.decodeIfPresent(String.self, forKey: .roomProfileName)
        self.lateNightDrcMode = try container.decodeIfPresent(String.self, forKey: .lateNightDrcMode)
        self.lateNightDrcEnabled = try container.decodeIfPresent(Bool.self, forKey: .lateNightDrcEnabled)
        self.lateNightDrcProfile = try container.decodeIfPresent(String.self, forKey: .lateNightDrcProfile)
        self.lateNightDrcGainDb = try container.decodeIfPresent(Double.self, forKey: .lateNightDrcGainDb)
        self.masteringDeclipMode = try container.decodeIfPresent(String.self, forKey: .masteringDeclipMode)
        self.masteringDeclipRestoredDb = try container.decodeIfPresent(Double.self, forKey: .masteringDeclipRestoredDb)
        self.masteringDeesserMode = try container.decodeIfPresent(String.self, forKey: .masteringDeesserMode)
        self.masteringDeesserGainDb = try container.decodeIfPresent(Double.self, forKey: .masteringDeesserGainDb)
        self.isBuffering = try container.decodeIfPresent(Bool.self, forKey: .isBuffering)
        self.isStreamStalled = try container.decodeIfPresent(Bool.self, forKey: .isStreamStalled)
        self.isStagingBuffer = try container.decodeIfPresent(Bool.self, forKey: .isStagingBuffer)
        self.loadingStage = try container.decodeIfPresent(String.self, forKey: .loadingStage)
        self.sourceSampleRate = try container.decodeIfPresent(Int.self, forKey: .sourceSampleRate)
        self.sourceBitDepth = try container.decodeIfPresent(Int.self, forKey: .sourceBitDepth)
        self.sourceBitRate = try container.decodeIfPresent(Int.self, forKey: .sourceBitRate)
        self.isStereoMasterEnforced = try container.decodeIfPresent(Bool.self, forKey: .isStereoMasterEnforced)
        self.stopAfterCurrent = try container.decodeIfPresent(Bool.self, forKey: .stopAfterCurrent)
        self.ampPoweredOn = try container.decodeIfPresent(Bool.self, forKey: .ampPoweredOn)
        self.ampWarmingUp = try container.decodeIfPresent(Bool.self, forKey: .ampWarmingUp)
        self.ampWarmupRemainingSec = try container.decodeIfPresent(Int.self, forKey: .ampWarmupRemainingSec)
        self.ampPowerOnDelaySec = try container.decodeIfPresent(Int.self, forKey: .ampPowerOnDelaySec)
        self.ampIdleStandbySec = try container.decodeIfPresent(Int.self, forKey: .ampIdleStandbySec)
        self.ampEndpoint = try container.decodeIfPresent(String.self, forKey: .ampEndpoint)
        self.ampReconnecting = try container.decodeIfPresent(Bool.self, forKey: .ampReconnecting)
        self.ampReconnectAttempt = try container.decodeIfPresent(Int.self, forKey: .ampReconnectAttempt)
        self.ampNextRetrySec = try container.decodeIfPresent(Int.self, forKey: .ampNextRetrySec)
        self.ampLastError = try container.decodeIfPresent(String.self, forKey: .ampLastError)
        self.dspConfiguredMode = try container.decodeIfPresent(String.self, forKey: .dspConfiguredMode)
        self.hiresBridgeInstalled = try container.decodeIfPresent(Bool.self, forKey: .hiresBridgeInstalled)
        self.dspTrellisOrder = try container.decodeIfPresent(Int.self, forKey: .dspTrellisOrder)
        self.dspTrellisBranches = try container.decodeIfPresent(Int.self, forKey: .dspTrellisBranches)
        self.dspConfiguredTrellisBranches = try container.decodeIfPresent(Int.self, forKey: .dspConfiguredTrellisBranches)
        self.dspTrellisGovernorActive = try container.decodeIfPresent(Bool.self, forKey: .dspTrellisGovernorActive)
        self.isUpnpNativeDsd = try container.decodeIfPresent(Bool.self, forKey: .isUpnpNativeDsd)
        self.upnpDsdContainer = try container.decodeIfPresent(String.self, forKey: .upnpDsdContainer)
    }

    public var isPlaying: Bool {
        playerState == "playing"
    }

    public var isExternalAmpActive: Bool {
        isVolumeLockedTo100 && (ampVolumeControlEnabled == true)
    }

    public var isAmpWarmingUp: Bool {
        isExternalAmpActive && (ampWarmingUp == true)
    }

    public var isExternalAmpVolumeInteractive: Bool {
        guard isExternalAmpActive else { return true }
        return (ampConnected == true) && (ampPoweredOn != false) && (ampWarmingUp != true)
    }

    public var isSpatialAtmos: Bool {
        let upper = audioQuality.uppercased()
        return upper.contains("ATMOS") || upper.contains("DOLBY") || upper.contains("SPATIAL")
    }

    /// True while AMRMac is waiting for initial HLS / CoreAudio format lock or buffering a cloud stream,
    /// even if `sourceSampleRate` still holds the previous pipeline rate.
    public var isAwaitingFormatDetection: Bool {
        let q = audioQuality.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return false }
        let pendingTokens = [
            "detecting", "определение",
            "buffering", "буферизация",
            "waiting for", "ожидание cdn",
            "loading via amr buffer", "загрузка через буфер",
            "starting cloud", "запуск из облака"
        ]
        return pendingTokens.contains { q.contains($0) }
    }

    /// True when DSD modulation is configured (`sdm_dop`) yet the actual output dropped below DSD64
    /// (PCM fallback) or is capped at DSD64 while playing a Hi-Res (> 48 kHz) source.
    public var isInsufficientDsd: Bool {
        guard dspMode == "sdm_dop" else { return false }
        if let outRate = dspOutputSampleRate, outRate > 0, outRate < 2_822_400 {
            return true
        }
        let srcHz = sourceSampleRate ?? 0
        if srcHz > 48_500, let outRate = dspOutputSampleRate, outRate > 0, outRate <= 3_072_000 {
            return true
        }
        return false
    }

    public var localizedAmpOfflineReason: String? {
        guard let raw = ampLastError?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let lower = raw.lowercased()
        if lower.contains("reset by peer") || lower.contains("errno 54") || lower.contains("code=54") {
            return AMRLocalization.string(
                "amp.err.reset",
                en: "Amplifier closed the TCP connection (another client or network module reset)",
                ru: "Усилитель сбросил TCP-соединение (возможен другой клиент или перезапуск сетевого модуля)"
            )
        }
        if lower.contains("connection refused") || lower.contains("errno 61") || lower.contains("code=61") {
            return AMRLocalization.string(
                "amp.err.refused",
                en: "Port refused connection (check amplifier Standby / Network Control setting)",
                ru: "Порт отклонил подключение (проверьте режим Standby / Network Control на усилителе)"
            )
        }
        if lower.contains("timed out") || lower.contains("timeout") {
            return AMRLocalization.string(
                "amp.err.timeout",
                en: "Connection timed out (amplifier did not respond on LAN)",
                ru: "Превышено время ожидания ответа усилителя в локальной сети"
            )
        }
        if lower.contains("unreachable") || lower.contains("no route") || lower.contains("host is down") {
            return AMRLocalization.string(
                "amp.err.unreachable",
                en: "Amplifier host unreachable on local network",
                ru: "Усилитель недоступен в локальной сети (проверьте питание и IP-адрес)"
            )
        }
        return raw
    }

    /// True whenever the user can adjust playback/amplifier volume; false when system volume is locked
    /// at 100% (Bit-Perfect) and external TCP amplifier volume control is disabled.
    public var isVolumeControlAvailable: Bool {
        !isVolumeLockedTo100 || isExternalAmpActive
    }

    public var effectiveMaxVolume: Int {
        if isExternalAmpActive {
            return max(1, min(100, ampMaxVolume ?? 80))
        }
        return 100
    }

    public var effectiveVolume: Int {
        if isExternalAmpActive, let ampVolume {
            return max(0, min(effectiveMaxVolume, ampVolume))
        }
        return max(0, min(100, volume))
    }

    public var shortQualityPill: String {
        if isStreamStalled == true {
            return AMRLocalization.string("player.badge.cdn_short", en: "CDN Wait", ru: "Ожидание CDN")
        }
        if isAwaitingFormatDetection || (isBuffering == true && (position < 0.3 || sourceSampleRate == nil)) {
            return AMRLocalization.string("player.badge.detecting_short", en: "Detecting…", ru: "Анализ…")
        }
        if isSpatialAtmos {
            return "Dolby Atmos"
        }
        let q = audioQuality
        if q.contains("192") { return "Hi-Res 24/192" }
        if q.contains("176.4") || q.contains("176") { return "Hi-Res 24/176" }
        if q.contains("96") { return "Hi-Res 24/96" }
        if q.contains("88.2") { return "Hi-Res 24/88.2" }
        if q.contains("48") { return "ALAC 24/48" }
        if q.contains("44.1") { return "ALAC 16/44.1" }
        if q.contains("AAC") { return "AAC 256" }
        if q.uppercased().contains("MP3") { return "MP3" }
        return q
    }

    public enum QualityVerificationTier: Sendable, Equatable {
        case unverified
        case verified
        case conversion
        case warning
        case degraded
    }

    /// Verification color tier matching PWA `#audio-quality-badge` (`.quality-ok`, `.quality-convert`, `.quality-warn`, `.quality-bad`).
    public var pwaQualityVerificationTier: QualityVerificationTier {
        if isStreamStalled == true {
            return .warning
        }
        if isBuffering == true || isAwaitingFormatDetection {
            return .unverified
        }

        let qUpper = audioQuality.uppercased()
        let isLossy = qUpper.contains("AAC") || qUpper.contains("MP3") || isSpatialAtmos
        let isDspActive = (dspMode != nil && dspMode != "passthrough" && !(dspMode?.isEmpty ?? true))
        let srcHz = sourceSampleRate ?? 0
        let dacHz = audioDeviceSampleRate.map { Int($0.rounded()) } ?? 0
        let dspOutHz = dspOutputSampleRate ?? 0
        let devRateHz = dspOutHz > 0 ? dspOutHz : dacHz
        let isHardwareMatched = isBitPerfect == true || isDspActive || (srcHz > 0 && dacHz > 0 && abs(srcHz - dacHz) <= 500)
        let isLossyUpsampled = isLossy && (
            isDspActive
            || devRateHz > (srcHz > 0 ? srcHz : 44_100) + 500
            || ((audioDeviceBitDepth ?? 0) > 16 && !isHardwareMatched)
        )
        let isStdRateDspConversion = isDspActive && !isLossy && (
            (dspMode == "sdm_dop" && (srcHz == 0 || srcHz <= 48_500))
            || (dspMode != "sdm_dop" && dspOutHz > max(srcHz, 48_000))
        )

        if let spec = spectralAnalysis, spec.isEnabled && spec.verdict != "analyzing" {
            let v = spec.verdict.lowercased()
            if v.contains("upsampled") || v.contains("lossy") || v.contains("fake") || spec.isAuthentic == false {
                return .degraded
            }
            if isInsufficientDsd || isLossyUpsampled {
                return .warning
            }
            if !isLossy && !isDspActive && srcHz > 0 && srcHz <= 48_000 && dacHz > 48_000 {
                return .warning
            }
            if spec.isZeroPadded || (!isLossy && !isHardwareMatched) {
                return .warning
            }
            if isStdRateDspConversion {
                return .conversion
            }
            return .verified
        }

        // Immediate verification when spectral analysis is disabled or still analyzing:
        if isSpatialAtmos || isInsufficientDsd || isLossyUpsampled {
            return .warning
        }
        if !isLossy && !isDspActive && srcHz > 0 && srcHz <= 48_000 && dacHz > 48_000 {
            return .warning
        }
        if isStdRateDspConversion {
            return .conversion
        }
        if let spec = spectralAnalysis, spec.isEnabled && spec.verdict == "analyzing" {
            return .unverified
        }
        if isBitPerfect == true || isDspActive {
            return .verified
        }
        return .unverified
    }

    /// Compares two `PlayerStatus` snapshots ignoring continuously fluctuating 1 Hz DSP/CPU/DRC floats
    /// and playback `position`, preventing app-wide `@Observable` SwiftUI invalidation storms during steady playback.
    public func isEquivalentExcludingVolatileTelemetry(to other: PlayerStatus) -> Bool {
        var lhs = self
        var rhs = other
        lhs.position = 0
        rhs.position = 0
        lhs.dspCpuLoadPercent = nil
        rhs.dspCpuLoadPercent = nil
        lhs.dspRingBufferFillPercent = nil
        rhs.dspRingBufferFillPercent = nil
        lhs.lateNightDrcGainDb = nil
        rhs.lateNightDrcGainDb = nil
        lhs.masteringDeclipRestoredDb = nil
        rhs.masteringDeclipRestoredDb = nil
        lhs.masteringDeesserGainDb = nil
        rhs.masteringDeesserGainDb = nil
        lhs.ampSoundCheckGainDb = nil
        rhs.ampSoundCheckGainDb = nil
        return lhs == rhs
    }

    /// True if Lock Screen / `MPNowPlayingInfoCenter` visible fields match, avoiding redundant 1 Hz IPC writes.
    public func isNowPlayingMetadataEquivalent(to other: PlayerStatus) -> Bool {
        playerState == other.playerState
            && isPlaying == other.isPlaying
            && isRadio == other.isRadio
            && isBuffering == other.isBuffering
            && isStagingBuffer == other.isStagingBuffer
            && abs(duration - other.duration) < 0.5
            && track?.id == other.track?.id
            && track?.name == other.track?.name
            && track?.artist == other.track?.artist
            && track?.album == other.track?.album
            && track?.artworkUrl == other.track?.artworkUrl
            && track?.favorited == other.track?.favorited
            && isVolumeControlAvailable == other.isVolumeControlAvailable
    }

    /// Exact uppercase Signal Path / DAC header pill text matching PWA `formatDacPill()` + `dspBadge`.
    public var pwaQualityBadgeText: String {
        let khzUnit = AMRLocalization.pick(en: "KHZ", ru: "КГЦ")
        let bitUnit = AMRLocalization.pick(en: "BIT", ru: "БИТ")
        let kbpsUnit = AMRLocalization.pick(en: "KBPS", ru: "КБИТ/С")

        if isStreamStalled == true {
            return AMRLocalization.string("player.badge.cdn_wait", en: "CDN TIMEOUT • 0 KBPS", ru: "ОЖИДАНИЕ CDN • 0 КБИТ/С")
        }
        if isAwaitingFormatDetection {
            let trimmed = audioQuality.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed.uppercased()
            }
            return AMRLocalization.string("player.badge.detecting_format", en: "DETECTING FORMAT…", ru: "ОПРЕДЕЛЕНИЕ ФОРМАТА…")
        }
        if isBuffering == true && (position < 0.3 || sourceSampleRate == nil) {
            return AMRLocalization.string("player.badge.starting_cloud", en: "STARTING CLOUD STREAM…", ru: "ЗАПУСК ИЗ ОБЛАКА…")
        }
        if isSpatialAtmos {
            let rateHz = sourceSampleRate ?? audioDeviceSampleRate.map { Int($0.rounded()) } ?? 48_000
            let khz = Double(rateHz) / 1000.0
            let khzStr = khz.truncatingRemainder(dividingBy: 1) == 0
                ? String(format: "%.0f %@", khz, khzUnit)
                : String(format: "%.1f %@", khz, khzUnit)
            let downmixWord = AMRLocalization.pick(en: "DOWNMIX", ru: "ДАУНМИКС")
            return "DOLBY ATMOS • \(khzStr) \(downmixWord)"
        }
        if let dspMode, dspMode != "passthrough", !dspMode.isEmpty,
           let badge = dspBadge?.trimmingCharacters(in: .whitespacesAndNewlines),
           !badge.isEmpty, badge.lowercased() != "bit-perfect" {
            if dspMode == "hq_nos_pcm", let outRate = dspOutputSampleRate, outRate > 0, !badge.lowercased().contains("khz") && !badge.lowercased().contains("кгц") {
                let khz = Double(outRate) / 1000.0
                let khzText = khz.truncatingRemainder(dividingBy: 1) == 0
                    ? String(format: "%.0f %@", khz, khzUnit)
                    : String(format: "%.1f %@", khz, khzUnit)
                return "\(badge.uppercased()) · \(khzText)"
            }
            return badge.uppercased()
        }

        let rateHz = sourceSampleRate ?? audioDeviceSampleRate.map { Int($0.rounded()) }
        let bits = sourceBitDepth ?? audioDeviceBitDepth
        let qUpper = audioQuality.uppercased()

        if qUpper.contains("AAC") {
            let kbps = sourceBitRate ?? 256
            return "AAC • \(kbps) \(kbpsUnit)"
        }

        if let rateHz, rateHz > 0 {
            let khz = Double(rateHz) / 1000.0
            let khzStr = khz.truncatingRemainder(dividingBy: 1) == 0
                ? String(format: "%.0f %@", khz, khzUnit)
                : String(format: "%.1f %@", khz, khzUnit)
            let bitStr = (bits ?? 0) > 0 ? " / \(bits!)-\(bitUnit)" : ""
            let prefix = (isBitPerfect == true) ? "BIT-PERFECT" : "LOSSLESS"
            return "\(prefix) • \(khzStr)\(bitStr)"
        }

        if isBitPerfect == true {
            return qUpper.contains("HI-RES") ? "HI-RES LOSSLESS BIT-PERFECT" : "LOSSLESS BIT-PERFECT"
        }
        let cleaned = qUpper.trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "LOSSLESS" : cleaned
    }
}
