import Foundation

/// Filter topology for a single parametric Room EQ band.
public enum RoomEQFilterType: String, Codable, Sendable, Equatable, CaseIterable {
    case peaking
    case lowShelf = "low_shelf"
    case highShelf = "high_shelf"

    public var displayTitle: String {
        switch self {
        case .peaking: return AMRLocalization.string("room.eq.peak", en: "Peak", ru: "Пиковый")
        case .lowShelf: return AMRLocalization.string("room.eq.low_shelf", en: "Low Shelf", ru: "НЧ-полка")
        case .highShelf: return AMRLocalization.string("room.eq.high_shelf", en: "High Shelf", ru: "ВЧ-полка")
        }
    }
}

/// A single parametric EQ correction band produced by room acoustic calibration.
public struct RoomEQBand: Codable, Sendable, Equatable, Identifiable {
    public var id: String {
        "\(filterType.rawValue)-\(Int((frequencyHz * 10).rounded()))"
    }

    public var frequencyHz: Double
    public var gainDB: Double
    public var q: Double
    public var filterType: RoomEQFilterType

    public init(
        frequencyHz: Double,
        gainDB: Double,
        q: Double = 1.4,
        filterType: RoomEQFilterType = .peaking
    ) {
        self.frequencyHz = frequencyHz
        self.gainDB = gainDB
        self.q = q
        self.filterType = filterType
    }

    enum CodingKeys: String, CodingKey {
        case frequencyHz = "frequency_hz"
        case gainDB = "gain_db"
        case q
        case filterType = "filter_type"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.frequencyHz = try container.decodeIfPresent(Double.self, forKey: .frequencyHz) ?? 1000
        self.gainDB = try container.decodeIfPresent(Double.self, forKey: .gainDB) ?? 0
        self.q = try container.decodeIfPresent(Double.self, forKey: .q) ?? 1.4
        let rawType = (try? container.decodeIfPresent(String.self, forKey: .filterType)) ?? ""
        self.filterType = RoomEQFilterType(rawValue: rawType) ?? .peaking
    }
}

/// Measured and corrected 31-band acoustic profile for a room / speaker setup.
public struct RoomAcousticProfile: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var measuredOnDevice: String?
    public var createdAt: String?
    public var updatedAt: String?
    public var bandsHz: [Double]
    public var measuredResponseDB: [Double]
    public var targetCurveDB: [Double]
    public var correctedResponseDB: [Double]
    public var maxPeakDeviationDB: Double
    public var eqBands: [RoomEQBand]
    public var preampGainDB: Double

    public init(
        id: String,
        name: String,
        measuredOnDevice: String? = nil,
        createdAt: String? = nil,
        updatedAt: String? = nil,
        bandsHz: [Double] = RoomAcousticState.iso31BandsHz,
        measuredResponseDB: [Double] = [],
        targetCurveDB: [Double] = [],
        correctedResponseDB: [Double] = [],
        maxPeakDeviationDB: Double = 0,
        eqBands: [RoomEQBand] = [],
        preampGainDB: Double = 0
    ) {
        self.id = id
        self.name = name
        self.measuredOnDevice = measuredOnDevice
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.bandsHz = bandsHz
        self.measuredResponseDB = measuredResponseDB
        self.targetCurveDB = targetCurveDB
        self.correctedResponseDB = correctedResponseDB
        self.maxPeakDeviationDB = maxPeakDeviationDB
        self.eqBands = eqBands
        self.preampGainDB = preampGainDB
    }

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case measuredOnDevice = "measured_on_device"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case bandsHz = "bands_hz"
        case measuredResponseDB = "measured_response_db"
        case targetCurveDB = "target_curve_db"
        case correctedResponseDB = "corrected_response_db"
        case maxPeakDeviationDB = "max_peak_deviation_db"
        case eqBands = "eq_bands"
        case preampGainDB = "preamp_gain_db"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = container.decodeFlexibleStringIfPresent(forKey: .id) ?? UUID().uuidString.lowercased()
        self.name = try container.decodeIfPresent(String.self, forKey: .name)
            ?? AMRLocalization.string("room.profile_fallback", en: "Room Profile", ru: "Профиль комнаты")
        self.measuredOnDevice = try container.decodeIfPresent(String.self, forKey: .measuredOnDevice)
        self.createdAt = container.decodeFlexibleStringIfPresent(forKey: .createdAt)
        self.updatedAt = container.decodeFlexibleStringIfPresent(forKey: .updatedAt)
        self.bandsHz = (try? container.decodeIfPresent([Double].self, forKey: .bandsHz)) ?? RoomAcousticState.iso31BandsHz
        self.measuredResponseDB = (try? container.decodeIfPresent([Double].self, forKey: .measuredResponseDB)) ?? []
        self.targetCurveDB = (try? container.decodeIfPresent([Double].self, forKey: .targetCurveDB)) ?? []
        self.correctedResponseDB = (try? container.decodeIfPresent([Double].self, forKey: .correctedResponseDB)) ?? []
        self.maxPeakDeviationDB = container.decodeFlexibleDoubleIfPresent(forKey: .maxPeakDeviationDB) ?? 0
        self.eqBands = (try? container.decodeIfPresent([RoomEQBand].self, forKey: .eqBands)) ?? []
        self.preampGainDB = container.decodeFlexibleDoubleIfPresent(forKey: .preampGainDB) ?? 0
    }
}

/// Complete room acoustic calibration state returned by `get_room_acoustic_settings` and pushed updates.
public struct RoomAcousticState: Codable, Sendable, Equatable {
    public static let iso31BandsHz: [Double] = [
        20, 25, 31.5, 40, 50, 63, 80, 100, 125, 160,
        200, 250, 315, 400, 500, 630, 800, 1000, 1250, 1600,
        2000, 2500, 3150, 4000, 5000, 6300, 8000, 10000, 12500, 16000, 20000
    ]

    public var enabled: Bool
    public var isTestSignalPlaying: Bool
    public var activeProfileId: String?
    public var activeProfile: RoomAcousticProfile?
    public var profiles: [RoomAcousticProfile]
    public var bandsHz: [Double]

    public init(
        enabled: Bool = false,
        isTestSignalPlaying: Bool = false,
        activeProfileId: String? = nil,
        activeProfile: RoomAcousticProfile? = nil,
        profiles: [RoomAcousticProfile] = [],
        bandsHz: [Double] = RoomAcousticState.iso31BandsHz
    ) {
        self.enabled = enabled
        self.isTestSignalPlaying = isTestSignalPlaying
        self.activeProfileId = activeProfileId
        self.activeProfile = activeProfile
        self.profiles = profiles
        self.bandsHz = bandsHz
    }

    enum CodingKeys: String, CodingKey {
        case enabled
        case isTestSignalPlaying = "is_test_signal_playing"
        case activeProfileId = "active_profile_id"
        case activeProfile = "active_profile"
        case profiles
        case bandsHz = "bands_hz"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.enabled = container.decodeFlexibleBoolIfPresent(forKey: .enabled) ?? false
        self.isTestSignalPlaying = container.decodeFlexibleBoolIfPresent(forKey: .isTestSignalPlaying) ?? false
        let decodedActiveId = container.decodeFlexibleStringIfPresent(forKey: .activeProfileId)
        self.activeProfileId = decodedActiveId
        let decodedProfiles = (try? container.decodeIfPresent([RoomAcousticProfile].self, forKey: .profiles)) ?? []
        self.profiles = decodedProfiles
        if let explicitActive = try? container.decodeIfPresent(RoomAcousticProfile.self, forKey: .activeProfile) {
            self.activeProfile = explicitActive
        } else if let activeId = decodedActiveId, !activeId.isEmpty {
            self.activeProfile = decodedProfiles.first(where: { $0.id == activeId })
        } else {
            self.activeProfile = decodedProfiles.first
        }
        self.bandsHz = (try? container.decodeIfPresent([Double].self, forKey: .bandsHz)) ?? RoomAcousticState.iso31BandsHz
    }
}
