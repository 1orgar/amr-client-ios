import Foundation

// MARK: - Studio DSP Enums

public enum DSPEngineMode: String, CaseIterable, Codable, Sendable {
    case bitPerfectPassthrough = "passthrough"
    case sdmDoP = "sdm_dop"
    case hqNOSPCM = "hq_nos_pcm"

    public var displayName: String {
        switch self {
        case .bitPerfectPassthrough: return "Bit-Perfect PCM"
        case .sdmDoP: return "HQ SDM DoP (1-Bit DSD)"
        case .hqNOSPCM: return "HQ NOS PCM (R2R)"
        }
    }
}

public enum ClockGridPolicy: String, CaseIterable, Codable, Sendable {
    case adaptiveDualGrid = "adaptiveDualGrid"
    case strictSACD44k1 = "strictSACD44k1"
    case hybrid48kPCM = "hybrid48kPCM"
}

public enum OversamplerBackendKind: String, CaseIterable, Codable, Sendable {
    case accelerateAMX = "accelerateAMX"
    case metalOverlapSave = "metalOverlapSave"
}

public enum OversamplerPhaseMode: String, CaseIterable, Codable, Sendable {
    case linearPhase = "linearPhase"
    case minimumPhase = "minimumPhase"
}

public enum NOSPCMDitherMode: String, CaseIterable, Codable, Sendable {
    case tpdf = "tpdf"
    case lns15 = "lns15"
}

public struct DSPPresetSummary: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var subtitle: String
    public var isBuiltIn: Bool
    public var mode: String
    public var dsdRate: Int
    public var profile: String
    public var updatedAt: TimeInterval

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case subtitle
        case isBuiltIn = "is_builtin"
        case mode
        case dsdRate = "dsd_rate"
        case profile
        case updatedAt = "updated_at"
    }

    public init(
        id: String,
        name: String,
        subtitle: String,
        isBuiltIn: Bool = true,
        mode: String = "passthrough",
        dsdRate: Int = 256,
        profile: String = "7EC-Balanced",
        updatedAt: TimeInterval = 0
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.isBuiltIn = isBuiltIn
        self.mode = mode
        self.dsdRate = dsdRate
        self.profile = profile
        self.updatedAt = updatedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? ""
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        self.isBuiltIn = try container.decodeIfPresent(Bool.self, forKey: .isBuiltIn) ?? false
        self.mode = try container.decodeIfPresent(String.self, forKey: .mode) ?? "passthrough"
        self.dsdRate = try container.decodeIfPresent(Int.self, forKey: .dsdRate) ?? 256
        self.profile = try container.decodeIfPresent(String.self, forKey: .profile) ?? "7EC-Balanced"
        self.updatedAt = try container.decodeIfPresent(TimeInterval.self, forKey: .updatedAt) ?? 0
    }
}

// MARK: - Late-Night DRC & Mastering Restoration

public enum LateNightDRCMode: String, CaseIterable, Codable, Sendable {
    case off = "off"
    case gentle = "gentle"
    case concert = "concert"
}

public struct OptionModeDescriptor: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var title: String
    public var shortLabel: String
    public var subtitle: String

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case shortLabel = "short_label"
        case subtitle
    }

    public init(id: String, title: String, shortLabel: String, subtitle: String) {
        self.id = id
        self.title = title
        self.shortLabel = shortLabel
        self.subtitle = subtitle
    }
}

public struct LateNightDRCState: Codable, Sendable, Equatable {
    public var mode: String
    public var enabled: Bool
    public var profile: String
    public var profileTitle: String
    public var profileShortLabel: String
    public var profileSubtitle: String
    public var title: String
    public var shortLabel: String
    public var subtitle: String
    public var currentGainDb: Double
    public var shortTermLufs: Double
    public var updatedAt: TimeInterval
    public var profiles: [OptionModeDescriptor]
    public var modes: [OptionModeDescriptor]

    enum CodingKeys: String, CodingKey {
        case mode
        case enabled
        case profile
        case profileTitle = "profile_title"
        case profileShortLabel = "profile_short_label"
        case profileSubtitle = "profile_subtitle"
        case title
        case shortLabel = "short_label"
        case subtitle
        case currentGainDb = "current_gain_db"
        case shortTermLufs = "short_term_lufs"
        case updatedAt = "updated_at"
        case profiles
        case modes
    }

    public init(
        mode: String = "off",
        enabled: Bool = false,
        profile: String = "gentle",
        profileTitle: String = "",
        profileShortLabel: String = "",
        profileSubtitle: String = "",
        title: String = "Off",
        shortLabel: String = "Off",
        subtitle: String = "",
        currentGainDb: Double = 0.0,
        shortTermLufs: Double = -24.0,
        updatedAt: TimeInterval = 0,
        profiles: [OptionModeDescriptor] = [],
        modes: [OptionModeDescriptor] = []
    ) {
        self.mode = mode
        self.enabled = enabled
        self.profile = profile
        self.profileTitle = profileTitle
        self.profileShortLabel = profileShortLabel
        self.profileSubtitle = profileSubtitle
        self.title = title
        self.shortLabel = shortLabel
        self.subtitle = subtitle
        self.currentGainDb = currentGainDb
        self.shortTermLufs = shortTermLufs
        self.updatedAt = updatedAt
        self.profiles = profiles
        self.modes = modes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.mode = try container.decodeIfPresent(String.self, forKey: .mode) ?? "off"
        self.enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? (self.mode != "off")
        self.profile = try container.decodeIfPresent(String.self, forKey: .profile) ?? "gentle"
        self.profileTitle = try container.decodeIfPresent(String.self, forKey: .profileTitle) ?? ""
        self.profileShortLabel = try container.decodeIfPresent(String.self, forKey: .profileShortLabel) ?? ""
        self.profileSubtitle = try container.decodeIfPresent(String.self, forKey: .profileSubtitle) ?? ""
        self.title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.shortLabel = try container.decodeIfPresent(String.self, forKey: .shortLabel) ?? ""
        self.subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        self.currentGainDb = try container.decodeIfPresent(Double.self, forKey: .currentGainDb) ?? 0.0
        self.shortTermLufs = try container.decodeIfPresent(Double.self, forKey: .shortTermLufs) ?? -24.0
        self.updatedAt = try container.decodeIfPresent(TimeInterval.self, forKey: .updatedAt) ?? 0
        self.profiles = try container.decodeIfPresent([OptionModeDescriptor].self, forKey: .profiles) ?? []
        self.modes = try container.decodeIfPresent([OptionModeDescriptor].self, forKey: .modes) ?? []
    }
}

public struct MasteringRestorationState: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var declipMode: String
    public var declipEnabled: Bool
    public var declipTitle: String
    public var declipShortLabel: String
    public var declipSubtitle: String
    public var restoredPeakDb: Double
    public var reconstructedClipsCount: Int
    public var autoBypassedCleanMaster: Bool
    public var deesserMode: String
    public var deesserEnabled: Bool
    public var deesserTitle: String
    public var deesserShortLabel: String
    public var deesserSubtitle: String
    public var deesserGainDb: Double
    public var updatedAt: TimeInterval
    public var declipModes: [OptionModeDescriptor]
    public var deesserModes: [OptionModeDescriptor]

    enum CodingKeys: String, CodingKey {
        case enabled
        case declipMode = "declip_mode"
        case declipEnabled = "declip_enabled"
        case declipTitle = "declip_title"
        case declipShortLabel = "declip_short_label"
        case declipSubtitle = "declip_subtitle"
        case restoredPeakDb = "restored_peak_db"
        case reconstructedClipsCount = "reconstructed_clips_count"
        case autoBypassedCleanMaster = "auto_bypassed_clean_master"
        case deesserMode = "deesser_mode"
        case deesserEnabled = "deesser_enabled"
        case deesserTitle = "deesser_title"
        case deesserShortLabel = "deesser_short_label"
        case deesserSubtitle = "deesser_subtitle"
        case deesserGainDb = "deesser_gain_db"
        case updatedAt = "updated_at"
        case declipModes = "declip_modes"
        case deesserModes = "deesser_modes"
    }

    public init(
        enabled: Bool = false,
        declipMode: String = "off",
        declipEnabled: Bool = false,
        declipTitle: String = "",
        declipShortLabel: String = "",
        declipSubtitle: String = "",
        restoredPeakDb: Double = 0.0,
        reconstructedClipsCount: Int = 0,
        autoBypassedCleanMaster: Bool = false,
        deesserMode: String = "off",
        deesserEnabled: Bool = false,
        deesserTitle: String = "",
        deesserShortLabel: String = "",
        deesserSubtitle: String = "",
        deesserGainDb: Double = 0.0,
        updatedAt: TimeInterval = 0,
        declipModes: [OptionModeDescriptor] = [],
        deesserModes: [OptionModeDescriptor] = []
    ) {
        self.enabled = enabled
        self.declipMode = declipMode
        self.declipEnabled = declipEnabled
        self.declipTitle = declipTitle
        self.declipShortLabel = declipShortLabel
        self.declipSubtitle = declipSubtitle
        self.restoredPeakDb = restoredPeakDb
        self.reconstructedClipsCount = reconstructedClipsCount
        self.autoBypassedCleanMaster = autoBypassedCleanMaster
        self.deesserMode = deesserMode
        self.deesserEnabled = deesserEnabled
        self.deesserTitle = deesserTitle
        self.deesserShortLabel = deesserShortLabel
        self.deesserSubtitle = deesserSubtitle
        self.deesserGainDb = deesserGainDb
        self.updatedAt = updatedAt
        self.declipModes = declipModes
        self.deesserModes = deesserModes
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        self.declipMode = try container.decodeIfPresent(String.self, forKey: .declipMode) ?? "off"
        self.declipEnabled = try container.decodeIfPresent(Bool.self, forKey: .declipEnabled) ?? (self.declipMode != "off")
        self.declipTitle = try container.decodeIfPresent(String.self, forKey: .declipTitle) ?? ""
        self.declipShortLabel = try container.decodeIfPresent(String.self, forKey: .declipShortLabel) ?? ""
        self.declipSubtitle = try container.decodeIfPresent(String.self, forKey: .declipSubtitle) ?? ""
        self.restoredPeakDb = try container.decodeIfPresent(Double.self, forKey: .restoredPeakDb) ?? 0.0
        self.reconstructedClipsCount = try container.decodeIfPresent(Int.self, forKey: .reconstructedClipsCount) ?? 0
        self.autoBypassedCleanMaster = try container.decodeIfPresent(Bool.self, forKey: .autoBypassedCleanMaster) ?? false
        self.deesserMode = try container.decodeIfPresent(String.self, forKey: .deesserMode) ?? "off"
        self.deesserEnabled = try container.decodeIfPresent(Bool.self, forKey: .deesserEnabled) ?? (self.deesserMode != "off")
        self.deesserTitle = try container.decodeIfPresent(String.self, forKey: .deesserTitle) ?? ""
        self.deesserShortLabel = try container.decodeIfPresent(String.self, forKey: .deesserShortLabel) ?? ""
        self.deesserSubtitle = try container.decodeIfPresent(String.self, forKey: .deesserSubtitle) ?? ""
        self.deesserGainDb = try container.decodeIfPresent(Double.self, forKey: .deesserGainDb) ?? 0.0
        self.updatedAt = try container.decodeIfPresent(TimeInterval.self, forKey: .updatedAt) ?? 0
        self.declipModes = try container.decodeIfPresent([OptionModeDescriptor].self, forKey: .declipModes) ?? []
        self.deesserModes = try container.decodeIfPresent([OptionModeDescriptor].self, forKey: .deesserModes) ?? []
    }
}

// MARK: - Complete DSP Settings State

public struct DSPSettingsState: Codable, Sendable, Equatable {
    public var activePresetId: String
    public var activePresetName: String
    public var activePresetSubtitle: String
    public var configuredPresetId: String
    public var presets: [DSPPresetSummary]
    public var mode: String
    public var configuredMode: String
    public var dsdRate: Int
    public var profile: String
    public var clockPolicy: String
    public var oversamplerBackend: String
    public var phaseMode: String
    public var trellisOrder: Int
    public var isiRegularizer: Bool
    public var headroomDb: Double
    public var ispProtection: Bool
    public var nosDitherMode: String
    public var hogMode: Bool
    public var chunkDurationMs: Int
    public var maxNosPcmRate: Int
    public var targetDeviceUid: String
    public var isRunning: Bool
    public var inputSampleRate: Int
    public var outputSampleRate: Int
    public var dopCarrierRate: Int
    public var activeClockGrid: Int
    public var isHogMode: Bool
    public var isIntegerMode: Bool
    public var maxIntegratorState: Double
    public var ispClipCount: Int
    public var underrunCount: Int
    public var ringBufferFillPercent: Double
    public var cpuLoadPercent: Double
    public var outputDeviceName: String
    public var isDlnaActive: Bool
    public var usbDacAvailable: Bool
    public var supportsNosPcm: Bool
    public var supportsDsdDop: Bool
    public var maxDsdRate: Int
    public var activeOutputTransport: String
    public var usbDacName: String
    public var roomAcoustic: RoomAcousticState?
    public var lateNightDrc: LateNightDRCState?
    public var masteringRestoration: MasteringRestorationState?

    enum CodingKeys: String, CodingKey {
        case activePresetId = "active_preset_id"
        case activePresetName = "active_preset_name"
        case activePresetSubtitle = "active_preset_subtitle"
        case configuredPresetId = "configured_preset_id"
        case presets
        case mode
        case configuredMode = "configured_mode"
        case dsdRate = "dsd_rate"
        case profile
        case clockPolicy = "clock_policy"
        case oversamplerBackend = "oversampler_backend"
        case phaseMode = "phase_mode"
        case trellisOrder = "trellis_order"
        case isiRegularizer = "isi_regularizer"
        case headroomDb = "headroom_db"
        case ispProtection = "isp_protection"
        case nosDitherMode = "nos_dither_mode"
        case hogMode = "hog_mode"
        case chunkDurationMs = "chunk_duration_ms"
        case maxNosPcmRate = "max_nos_pcm_rate"
        case targetDeviceUid = "target_device_uid"
        case isRunning = "is_running"
        case inputSampleRate = "input_sample_rate"
        case outputSampleRate = "output_sample_rate"
        case dopCarrierRate = "dop_carrier_rate"
        case activeClockGrid = "active_clock_grid"
        case isHogMode = "is_hog_mode"
        case isIntegerMode = "is_integer_mode"
        case maxIntegratorState = "max_integrator_state"
        case ispClipCount = "isp_clip_count"
        case underrunCount = "underrun_count"
        case ringBufferFillPercent = "ring_buffer_fill_percent"
        case cpuLoadPercent = "cpu_load_percent"
        case outputDeviceName = "output_device_name"
        case isDlnaActive = "is_dlna_active"
        case usbDacAvailable = "usb_dac_available"
        case supportsNosPcm = "supports_nos_pcm"
        case supportsDsdDop = "supports_dsd_dop"
        case maxDsdRate = "max_dsd_rate"
        case activeOutputTransport = "active_output_transport"
        case usbDacName = "usb_dac_name"
        case roomAcoustic = "room_acoustic"
        case lateNightDrc = "late_night_drc"
        case masteringRestoration = "mastering_restoration"
    }

    public init(
        activePresetId: String = "builtin_passthrough",
        activePresetName: String = "Bit-Perfect Passthrough",
        activePresetSubtitle: String = "Direct bit-exact PCM transfer",
        configuredPresetId: String = "builtin_passthrough",
        presets: [DSPPresetSummary] = [],
        mode: String = "passthrough",
        configuredMode: String = "passthrough",
        dsdRate: Int = 256,
        profile: String = "balanced",
        clockPolicy: String = "strictSACD44k1",
        oversamplerBackend: String = "accelerateAMX",
        phaseMode: String = "linearPhase",
        trellisOrder: Int = 8,
        isiRegularizer: Bool = true,
        headroomDb: Double = -3.5,
        ispProtection: Bool = true,
        nosDitherMode: String = "lns15",
        hogMode: Bool = true,
        chunkDurationMs: Int = 40,
        maxNosPcmRate: Int = 768_000,
        targetDeviceUid: String = "",
        isRunning: Bool = false,
        inputSampleRate: Int = 44100,
        outputSampleRate: Int = 44100,
        dopCarrierRate: Int = 44100,
        activeClockGrid: Int = 44100,
        isHogMode: Bool = false,
        isIntegerMode: Bool = false,
        maxIntegratorState: Double = 0.0,
        ispClipCount: Int = 0,
        underrunCount: Int = 0,
        ringBufferFillPercent: Double = 0.0,
        cpuLoadPercent: Double = 0.0,
        outputDeviceName: String = "",
        isDlnaActive: Bool = false,
        usbDacAvailable: Bool = false,
        supportsNosPcm: Bool = false,
        supportsDsdDop: Bool = false,
        maxDsdRate: Int = 0,
        activeOutputTransport: String = "unknown",
        usbDacName: String = "",
        roomAcoustic: RoomAcousticState? = nil,
        lateNightDrc: LateNightDRCState? = nil,
        masteringRestoration: MasteringRestorationState? = nil
    ) {
        self.activePresetId = activePresetId
        self.activePresetName = activePresetName
        self.activePresetSubtitle = activePresetSubtitle
        self.configuredPresetId = configuredPresetId
        self.presets = presets
        self.mode = mode
        self.configuredMode = configuredMode
        self.dsdRate = dsdRate
        self.profile = profile
        self.clockPolicy = clockPolicy
        self.oversamplerBackend = oversamplerBackend
        self.phaseMode = phaseMode
        self.trellisOrder = trellisOrder
        self.isiRegularizer = isiRegularizer
        self.headroomDb = headroomDb
        self.ispProtection = ispProtection
        self.nosDitherMode = nosDitherMode
        self.hogMode = hogMode
        self.chunkDurationMs = chunkDurationMs
        self.maxNosPcmRate = maxNosPcmRate
        self.targetDeviceUid = targetDeviceUid
        self.isRunning = isRunning
        self.inputSampleRate = inputSampleRate
        self.outputSampleRate = outputSampleRate
        self.dopCarrierRate = dopCarrierRate
        self.activeClockGrid = activeClockGrid
        self.isHogMode = isHogMode
        self.isIntegerMode = isIntegerMode
        self.maxIntegratorState = maxIntegratorState
        self.ispClipCount = ispClipCount
        self.underrunCount = underrunCount
        self.ringBufferFillPercent = ringBufferFillPercent
        self.cpuLoadPercent = cpuLoadPercent
        self.outputDeviceName = outputDeviceName
        self.isDlnaActive = isDlnaActive
        self.usbDacAvailable = usbDacAvailable
        self.supportsNosPcm = supportsNosPcm
        self.supportsDsdDop = supportsDsdDop
        self.maxDsdRate = maxDsdRate
        self.activeOutputTransport = activeOutputTransport
        self.usbDacName = usbDacName
        self.roomAcoustic = roomAcoustic
        self.lateNightDrc = lateNightDrc
        self.masteringRestoration = masteringRestoration
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.activePresetId = try container.decodeIfPresent(String.self, forKey: .activePresetId) ?? "builtin_passthrough"
        self.activePresetName = try container.decodeIfPresent(String.self, forKey: .activePresetName) ?? "Bit-Perfect Passthrough"
        self.activePresetSubtitle = try container.decodeIfPresent(String.self, forKey: .activePresetSubtitle) ?? ""
        self.configuredPresetId = try container.decodeIfPresent(String.self, forKey: .configuredPresetId) ?? self.activePresetId
        self.presets = try container.decodeIfPresent([DSPPresetSummary].self, forKey: .presets) ?? []
        self.mode = try container.decodeIfPresent(String.self, forKey: .mode) ?? "passthrough"
        self.configuredMode = try container.decodeIfPresent(String.self, forKey: .configuredMode) ?? self.mode
        self.dsdRate = try container.decodeIfPresent(Int.self, forKey: .dsdRate) ?? 256
        self.profile = try container.decodeIfPresent(String.self, forKey: .profile) ?? "balanced"
        self.clockPolicy = try container.decodeIfPresent(String.self, forKey: .clockPolicy) ?? "strictSACD44k1"
        self.oversamplerBackend = try container.decodeIfPresent(String.self, forKey: .oversamplerBackend) ?? "accelerateAMX"
        self.phaseMode = try container.decodeIfPresent(String.self, forKey: .phaseMode) ?? "linearPhase"
        self.trellisOrder = try container.decodeIfPresent(Int.self, forKey: .trellisOrder) ?? 8
        self.isiRegularizer = try container.decodeIfPresent(Bool.self, forKey: .isiRegularizer) ?? true
        self.headroomDb = try container.decodeIfPresent(Double.self, forKey: .headroomDb) ?? -3.5
        self.ispProtection = try container.decodeIfPresent(Bool.self, forKey: .ispProtection) ?? true
        self.nosDitherMode = try container.decodeIfPresent(String.self, forKey: .nosDitherMode) ?? "lns15"
        self.hogMode = try container.decodeIfPresent(Bool.self, forKey: .hogMode) ?? true
        self.chunkDurationMs = try container.decodeIfPresent(Int.self, forKey: .chunkDurationMs) ?? 40
        self.maxNosPcmRate = try container.decodeIfPresent(Int.self, forKey: .maxNosPcmRate) ?? 768_000
        self.targetDeviceUid = try container.decodeIfPresent(String.self, forKey: .targetDeviceUid) ?? ""
        self.isRunning = try container.decodeIfPresent(Bool.self, forKey: .isRunning) ?? false
        self.inputSampleRate = try container.decodeIfPresent(Int.self, forKey: .inputSampleRate) ?? 44100
        self.outputSampleRate = try container.decodeIfPresent(Int.self, forKey: .outputSampleRate) ?? 44100
        self.dopCarrierRate = try container.decodeIfPresent(Int.self, forKey: .dopCarrierRate) ?? 44100
        self.activeClockGrid = try container.decodeIfPresent(Int.self, forKey: .activeClockGrid) ?? 44100
        self.isHogMode = try container.decodeIfPresent(Bool.self, forKey: .isHogMode) ?? false
        self.isIntegerMode = try container.decodeIfPresent(Bool.self, forKey: .isIntegerMode) ?? false
        self.maxIntegratorState = try container.decodeIfPresent(Double.self, forKey: .maxIntegratorState) ?? 0.0
        self.ispClipCount = try container.decodeIfPresent(Int.self, forKey: .ispClipCount) ?? 0
        self.underrunCount = try container.decodeIfPresent(Int.self, forKey: .underrunCount) ?? 0
        self.ringBufferFillPercent = try container.decodeIfPresent(Double.self, forKey: .ringBufferFillPercent) ?? 0.0
        self.cpuLoadPercent = try container.decodeIfPresent(Double.self, forKey: .cpuLoadPercent) ?? 0.0
        self.outputDeviceName = try container.decodeIfPresent(String.self, forKey: .outputDeviceName) ?? ""
        self.isDlnaActive = try container.decodeIfPresent(Bool.self, forKey: .isDlnaActive) ?? false
        self.usbDacAvailable = try container.decodeIfPresent(Bool.self, forKey: .usbDacAvailable) ?? false
        self.supportsNosPcm = try container.decodeIfPresent(Bool.self, forKey: .supportsNosPcm) ?? false
        self.supportsDsdDop = try container.decodeIfPresent(Bool.self, forKey: .supportsDsdDop) ?? false
        self.maxDsdRate = try container.decodeIfPresent(Int.self, forKey: .maxDsdRate) ?? 0
        self.activeOutputTransport = try container.decodeIfPresent(String.self, forKey: .activeOutputTransport) ?? "unknown"
        self.usbDacName = try container.decodeIfPresent(String.self, forKey: .usbDacName) ?? ""
        self.roomAcoustic = try container.decodeIfPresent(RoomAcousticState.self, forKey: .roomAcoustic)
        self.lateNightDrc = try container.decodeIfPresent(LateNightDRCState.self, forKey: .lateNightDrc)
        self.masteringRestoration = try container.decodeIfPresent(MasteringRestorationState.self, forKey: .masteringRestoration)
    }
}

public struct CloudSyncStatus: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var status: String
    public var lastSyncAt: TimeInterval?
    public var message: String?

    enum CodingKeys: String, CodingKey {
        case enabled
        case status
        case lastSyncAt = "last_sync_at"
        case lastSyncTimestamp = "last_sync_timestamp"
        case isSyncing = "is_syncing"
        case iCloudSignedIn = "icloud_signed_in"
        case message
    }

    public init(enabled: Bool = false, status: String = "disabled", lastSyncAt: TimeInterval? = nil, message: String? = nil) {
        self.enabled = enabled
        self.status = status
        self.lastSyncAt = lastSyncAt
        self.message = message
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let isEnabled = container.decodeFlexibleBoolIfPresent(forKey: .enabled) ?? false
        let isSyncing = container.decodeFlexibleBoolIfPresent(forKey: .isSyncing) ?? false
        let iCloudSignedIn = container.decodeFlexibleBoolIfPresent(forKey: .iCloudSignedIn)
        self.enabled = isEnabled
        if let explicitStatus = container.decodeFlexibleStringIfPresent(forKey: .status), !explicitStatus.isEmpty {
            self.status = explicitStatus
        } else if !isEnabled {
            self.status = "disabled"
        } else if isSyncing {
            self.status = "syncing"
        } else if iCloudSignedIn == false {
            self.status = "not_signed_in"
        } else {
            self.status = "synced"
        }
        self.lastSyncAt = container.decodeFlexibleDoubleIfPresent(forKey: .lastSyncAt)
            ?? container.decodeFlexibleDoubleIfPresent(forKey: .lastSyncTimestamp)
        self.message = container.decodeFlexibleStringIfPresent(forKey: .message)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(status, forKey: .status)
        try container.encodeIfPresent(lastSyncAt, forKey: .lastSyncAt)
        try container.encodeIfPresent(message, forKey: .message)
    }
}
