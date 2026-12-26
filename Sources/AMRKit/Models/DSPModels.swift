import Foundation

// MARK: - Studio DSP Enums

public enum DSPEngineMode: String, CaseIterable, Codable, Sendable {
    case bitPerfectPassthrough = "passthrough"
    case sdmDoP = "sdm_dop"
    case hqNOSPCM = "hq_nos_pcm"

    public var displayName: String {
        switch self {
        case .bitPerfectPassthrough:
            return AMRLocalization.string("dsp.mode.passthrough", en: "Bit-Perfect PCM", ru: "Bit-Perfect PCM")
        case .sdmDoP:
            return AMRLocalization.string("dsp.mode.sdm_dop", en: "HQ SDM DoP (1-Bit DSD)", ru: "HQ SDM DoP (1-бит DSD)")
        case .hqNOSPCM:
            return AMRLocalization.string("dsp.mode.hq_nos", en: "HQ NOS PCM (R2R)", ru: "HQ NOS PCM (R2R)")
        }
    }
}

public enum ClockGridPolicy: String, CaseIterable, Codable, Sendable {
    case adaptiveDualGrid = "adaptiveDualGrid"
    case strictSACD44k1 = "strictSACD44k1"
    case forceDualGridDoP = "forceDualGridDoP"

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? ""
        switch raw {
        case Self.strictSACD44k1.rawValue, "strict_sacd_44k1":
            self = .strictSACD44k1
        case Self.forceDualGridDoP.rawValue, "force_dual_grid_dop":
            self = .forceDualGridDoP
        default:
            // Maps legacy `"hybrid48kPCM"` and unknown values safely to `.adaptiveDualGrid`
            self = .adaptiveDualGrid
        }
    }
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
    case lns15R2R20 = "lns15_r2r20"
    case ns9R2R20 = "ns9_r2r20"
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
    public var configuredDsdRate: Int
    public var oversamplerTaps: Int
    public var activeTrellisOrder: Int
    public var trellisBranches: Int
    public var configuredTrellisBranches: Int
    public var trellisGovernorActive: Bool
    public var trellisTracebackDepth: Int
    public var nosTargetBits: Int
    public var zohCompensation: Bool
    public var isUpnpNativeDsd: Bool
    public var upnpDsdContainer: String
    public var upnpDsdMime: String
    public var isSdmLink: Bool
    public var sdmLinkTransport: String
    public var sdmLinkWireFormat: String
    public var sdmLinkPort: Int
    public var sdmLinkBufferPermille: Int
    public var sdmLinkXrunCount: Int
    public var sdmLinkRetransmitCount: Int
    public var unselectedUsbDacName: String
    public var hiresBridgeInstalled: Bool
    public var hiresBridgeReady: Bool
    public var roomAcoustic: RoomAcousticState?
    public var lateNightDrc: LateNightDRCState?
    public var masteringRestoration: MasteringRestorationState?

    /// True whenever the active network output supports 64-bit network DSP streaming
    /// (`SDM-Link v1` Direct ALSA DMA or `UPnP / DLNA` Native DSD / HQ NOS).
    public var isNetworkDspCapableTransport: Bool {
        isUpnpNativeDsd || isSdmLink || activeOutputTransport.lowercased() == "upnp_native_dsd"
    }

    /// True only when the active network output streams true 1-bit Native DSD
    /// (`DSD_U32_BE` / `DSD_U32_LE` on `SDM-Link` or `.dff` / `.dsf` on `UPnP`),
    /// distinguishing Native DSD from `SDM-Link` DoP (`dop_s32_le`) and PCM (`s32_le`).
    public var isTrueNativeDsdTransport: Bool {
        let rawWire = (isSdmLink && !sdmLinkWireFormat.isEmpty ? sdmLinkWireFormat : upnpDsdContainer)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        guard isNetworkDspCapableTransport,
              rawWire != "dop_s32_le",
              rawWire != "s32_le",
              rawWire != "s24_3le",
              rawWire != "s16_le" else {
            return false
        }
        if isSdmLink {
            if !rawWire.isEmpty {
                return rawWire.hasPrefix("dsd_") || isUpnpNativeDsd
            }
            return isUpnpNativeDsd
        }
        return isUpnpNativeDsd || activeOutputTransport.lowercased() == "upnp_native_dsd"
    }

    public var isUpnpNativeDsdTransport: Bool {
        isNetworkDspCapableTransport
    }

    public var sdmLinkTransportLabel: String {
        sdmLinkTransport.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "tcp" ? "TCP" : "UDP-ISO"
    }

    public var effectiveSdmLinkWireLabel: String {
        let raw = (!sdmLinkWireFormat.isEmpty ? sdmLinkWireFormat : upnpDsdContainer)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (raw.isEmpty ? "dsd_u32_be" : raw).uppercased()
    }

    /// True when the active output is a PCM-only network renderer (DLNA/BluOS) that cannot accept
    /// local USB DoP or network DSD512/HQ NOS PCM streams.
    public var isBlockedNetworkDevice: Bool {
        let t = activeOutputTransport.lowercased()
        let isNet = isDlnaActive || t == "dlna" || t == "bluos" || t == "dlna_pending"
        return isNet && !isNetworkDspCapableTransport
    }

    /// True when a local USB DAC DSP mode (DSD DoP / HQ NOS PCM) is configured or active while
    /// the AMR Hi-Res Bridge CoreAudio HAL virtual driver is not installed on the Mac.
    public var needsHiResBridgeDriver: Bool {
        let effective = (configuredMode.isEmpty ? mode : configuredMode).lowercased()
        let wantsLocalDSP = (effective == "sdm_dop" || effective == "hq_nos_pcm")
        return wantsLocalDSP && !isNetworkDspCapableTransport && !hiresBridgeInstalled
    }

    public var effectiveMaxDSDRate: Int {
        if isNetworkDspCapableTransport {
            if maxDsdRate > 0 {
                return maxDsdRate
            }
            return isTrueNativeDsdTransport ? 512 : 0
        }
        return maxDsdRate
    }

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
        case configuredDsdRate = "configured_dsd_rate"
        case oversamplerTaps = "oversampler_taps"
        case activeTrellisOrder = "active_trellis_order"
        case trellisBranches = "trellis_branches"
        case configuredTrellisBranches = "configured_trellis_branches"
        case trellisGovernorActive = "trellis_governor_active"
        case trellisTracebackDepth = "trellis_traceback_depth"
        case nosTargetBits = "nos_target_bits"
        case zohCompensation = "zoh_compensation"
        case isUpnpNativeDsd = "is_upnp_native_dsd"
        case upnpDsdContainer = "upnp_dsd_container"
        case upnpDsdMime = "upnp_dsd_mime"
        case isSdmLink = "is_sdm_link"
        case sdmLinkTransport = "sdm_link_transport"
        case sdmLinkWireFormat = "sdm_link_wire_format"
        case sdmLinkPort = "sdm_link_port"
        case sdmLinkBufferPermille = "sdm_link_buffer_permille"
        case sdmLinkXrunCount = "sdm_link_xrun_count"
        case sdmLinkRetransmitCount = "sdm_link_retransmit_count"
        case unselectedUsbDacName = "unselected_usb_dac_name"
        case hiresBridgeInstalled = "hires_bridge_installed"
        case hiresBridgeReady = "hires_bridge_ready"
        case roomAcoustic = "room_acoustic"
        case lateNightDrc = "late_night_drc"
        case masteringRestoration = "mastering_restoration"
    }

    public init(
        activePresetId: String = "builtin_passthrough",
        activePresetName: String = AMRLocalization.string("dsp.preset.passthrough_name", en: "Bit-Perfect Passthrough", ru: "Bit-Perfect Passthrough (Прямой тракт)"),
        activePresetSubtitle: String = AMRLocalization.string("dsp.preset.passthrough_sub", en: "Direct bit-exact PCM transfer", ru: "Прямая побитовая передача PCM на ЦАП"),
        configuredPresetId: String = "builtin_passthrough",
        presets: [DSPPresetSummary] = [],
        mode: String = "passthrough",
        configuredMode: String = "passthrough",
        dsdRate: Int = 256,
        profile: String = "balanced",
        clockPolicy: String = "adaptiveDualGrid",
        oversamplerBackend: String = "accelerateAMX",
        phaseMode: String = "linearPhase",
        trellisOrder: Int = 8,
        isiRegularizer: Bool = true,
        headroomDb: Double = -0.5,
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
        configuredDsdRate: Int = 256,
        oversamplerTaps: Int = 65536,
        activeTrellisOrder: Int = 8,
        trellisBranches: Int = 16,
        configuredTrellisBranches: Int = 16,
        trellisGovernorActive: Bool = false,
        trellisTracebackDepth: Int = 20,
        nosTargetBits: Int = 24,
        zohCompensation: Bool = true,
        isUpnpNativeDsd: Bool = false,
        upnpDsdContainer: String = "dff",
        upnpDsdMime: String = "audio/x-dff",
        isSdmLink: Bool = false,
        sdmLinkTransport: String = "",
        sdmLinkWireFormat: String = "",
        sdmLinkPort: Int = 0,
        sdmLinkBufferPermille: Int = 0,
        sdmLinkXrunCount: Int = 0,
        sdmLinkRetransmitCount: Int = 0,
        unselectedUsbDacName: String = "",
        hiresBridgeInstalled: Bool = true,
        hiresBridgeReady: Bool = true,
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
        self.configuredDsdRate = configuredDsdRate
        self.oversamplerTaps = oversamplerTaps
        self.activeTrellisOrder = activeTrellisOrder
        self.trellisBranches = trellisBranches
        self.configuredTrellisBranches = configuredTrellisBranches
        self.trellisGovernorActive = trellisGovernorActive
        self.trellisTracebackDepth = trellisTracebackDepth
        self.nosTargetBits = nosTargetBits
        self.zohCompensation = zohCompensation
        self.isUpnpNativeDsd = isUpnpNativeDsd
        self.upnpDsdContainer = upnpDsdContainer
        self.upnpDsdMime = upnpDsdMime
        self.isSdmLink = isSdmLink
        self.sdmLinkTransport = sdmLinkTransport
        self.sdmLinkWireFormat = sdmLinkWireFormat
        self.sdmLinkPort = sdmLinkPort
        self.sdmLinkBufferPermille = sdmLinkBufferPermille
        self.sdmLinkXrunCount = sdmLinkXrunCount
        self.sdmLinkRetransmitCount = sdmLinkRetransmitCount
        self.unselectedUsbDacName = unselectedUsbDacName
        self.hiresBridgeInstalled = hiresBridgeInstalled
        self.hiresBridgeReady = hiresBridgeReady
        self.roomAcoustic = roomAcoustic
        self.lateNightDrc = lateNightDrc
        self.masteringRestoration = masteringRestoration
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.activePresetId = try container.decodeIfPresent(String.self, forKey: .activePresetId) ?? "builtin_passthrough"
        self.activePresetName = try container.decodeIfPresent(String.self, forKey: .activePresetName)
            ?? AMRLocalization.string("dsp.preset.passthrough_name", en: "Bit-Perfect Passthrough", ru: "Bit-Perfect Passthrough (Прямой тракт)")
        self.activePresetSubtitle = try container.decodeIfPresent(String.self, forKey: .activePresetSubtitle) ?? ""
        self.configuredPresetId = try container.decodeIfPresent(String.self, forKey: .configuredPresetId) ?? self.activePresetId
        self.presets = (try? container.decodeIfPresent([DSPPresetSummary].self, forKey: .presets)) ?? []
        self.mode = try container.decodeIfPresent(String.self, forKey: .mode) ?? "passthrough"
        self.configuredMode = try container.decodeIfPresent(String.self, forKey: .configuredMode) ?? self.mode
        let decodedDsdRate = try container.decodeIfPresent(Int.self, forKey: .dsdRate) ?? 256
        self.dsdRate = decodedDsdRate
        self.profile = try container.decodeIfPresent(String.self, forKey: .profile) ?? "balanced"
        self.clockPolicy = try container.decodeIfPresent(String.self, forKey: .clockPolicy) ?? "adaptiveDualGrid"
        let decodedBackend = try container.decodeIfPresent(String.self, forKey: .oversamplerBackend) ?? "accelerateAMX"
        self.oversamplerBackend = decodedBackend
        self.phaseMode = try container.decodeIfPresent(String.self, forKey: .phaseMode) ?? "linearPhase"
        let decodedTrellisOrder = try container.decodeIfPresent(Int.self, forKey: .trellisOrder) ?? 8
        self.trellisOrder = decodedTrellisOrder
        self.isiRegularizer = try container.decodeIfPresent(Bool.self, forKey: .isiRegularizer) ?? true
        self.headroomDb = container.decodeFlexibleDoubleIfPresent(forKey: .headroomDb) ?? -0.5
        self.ispProtection = try container.decodeIfPresent(Bool.self, forKey: .ispProtection) ?? true
        let decodedNosDither = try container.decodeIfPresent(String.self, forKey: .nosDitherMode) ?? "lns15"
        self.nosDitherMode = decodedNosDither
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
        let decodedTransport = try container.decodeIfPresent(String.self, forKey: .activeOutputTransport) ?? "unknown"
        self.activeOutputTransport = decodedTransport
        self.usbDacName = try container.decodeIfPresent(String.self, forKey: .usbDacName) ?? ""
        self.configuredDsdRate = try container.decodeIfPresent(Int.self, forKey: .configuredDsdRate) ?? decodedDsdRate
        self.oversamplerTaps = try container.decodeIfPresent(Int.self, forKey: .oversamplerTaps)
            ?? (decodedBackend == "metalOverlapSave" ? 262_144 : 65_536)
        let decodedActiveOrder = try container.decodeIfPresent(Int.self, forKey: .activeTrellisOrder) ?? decodedTrellisOrder
        self.activeTrellisOrder = decodedActiveOrder
        let defaultBranches: (Int) -> Int = { order in
            switch order {
            case 1: return 4
            case 4: return 8
            case 8: return 16
            case 16: return 32
            default: return max(4, order * 2)
            }
        }
        self.trellisBranches = try container.decodeIfPresent(Int.self, forKey: .trellisBranches) ?? defaultBranches(decodedActiveOrder)
        self.configuredTrellisBranches = try container.decodeIfPresent(Int.self, forKey: .configuredTrellisBranches) ?? defaultBranches(decodedTrellisOrder)
        self.trellisGovernorActive = try container.decodeIfPresent(Bool.self, forKey: .trellisGovernorActive) ?? false
        self.trellisTracebackDepth = try container.decodeIfPresent(Int.self, forKey: .trellisTracebackDepth) ?? (decodedActiveOrder == 1 ? 0 : 20)
        self.nosTargetBits = try container.decodeIfPresent(Int.self, forKey: .nosTargetBits)
            ?? (decodedNosDither.contains("r2r20") ? 20 : 24)
        self.zohCompensation = try container.decodeIfPresent(Bool.self, forKey: .zohCompensation) ?? true
        let decodedIsSdmLink = container.decodeFlexibleBoolIfPresent(forKey: .isSdmLink) ?? false
        self.isSdmLink = decodedIsSdmLink
        self.sdmLinkTransport = try container.decodeIfPresent(String.self, forKey: .sdmLinkTransport) ?? ""
        self.sdmLinkWireFormat = try container.decodeIfPresent(String.self, forKey: .sdmLinkWireFormat) ?? ""
        self.sdmLinkPort = container.decodeFlexibleIntIfPresent(forKey: .sdmLinkPort) ?? 0
        self.sdmLinkBufferPermille = container.decodeFlexibleIntIfPresent(forKey: .sdmLinkBufferPermille) ?? 0
        self.sdmLinkXrunCount = container.decodeFlexibleIntIfPresent(forKey: .sdmLinkXrunCount) ?? 0
        self.sdmLinkRetransmitCount = container.decodeFlexibleIntIfPresent(forKey: .sdmLinkRetransmitCount) ?? 0
        self.upnpDsdContainer = try container.decodeIfPresent(String.self, forKey: .upnpDsdContainer)
            ?? (decodedIsSdmLink && !self.sdmLinkWireFormat.isEmpty ? self.sdmLinkWireFormat : "dff")
        self.upnpDsdMime = try container.decodeIfPresent(String.self, forKey: .upnpDsdMime)
            ?? (decodedIsSdmLink ? "audio/x-sdmlink" : "audio/x-dff")
        let wireLower = (!self.sdmLinkWireFormat.isEmpty ? self.sdmLinkWireFormat : self.upnpDsdContainer).lowercased()
        let isNonNativeWire = wireLower == "dop_s32_le" || wireLower == "s32_le" || wireLower == "s24_3le" || wireLower == "s16_le"
        self.isUpnpNativeDsd = container.decodeFlexibleBoolIfPresent(forKey: .isUpnpNativeDsd)
            ?? (decodedTransport.lowercased() == "upnp_native_dsd" && !decodedIsSdmLink && !isNonNativeWire)
        self.unselectedUsbDacName = try container.decodeIfPresent(String.self, forKey: .unselectedUsbDacName) ?? ""
        self.hiresBridgeInstalled = try container.decodeIfPresent(Bool.self, forKey: .hiresBridgeInstalled) ?? true
        self.hiresBridgeReady = try container.decodeIfPresent(Bool.self, forKey: .hiresBridgeReady) ?? self.hiresBridgeInstalled
        self.roomAcoustic = try? container.decodeIfPresent(RoomAcousticState.self, forKey: .roomAcoustic)
        self.lateNightDrc = try? container.decodeIfPresent(LateNightDRCState.self, forKey: .lateNightDrc)
        self.masteringRestoration = try? container.decodeIfPresent(MasteringRestorationState.self, forKey: .masteringRestoration)
    }
}

public struct CloudSyncStatus: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var status: String
    public var lastSyncAt: TimeInterval?
    public var message: String?
    public var provider: String?
    public var customFolderPath: String?
    public var syncDirectory: String?
    public var syncFile: String?
    public var customPresetsCount: Int?
    public var loudnessTracksCount: Int?
    public var dynamicsTracksCount: Int?
    public var roomProfilesCount: Int?

    enum CodingKeys: String, CodingKey {
        case enabled
        case status
        case lastSyncAt = "last_sync_at"
        case lastSyncTimestamp = "last_sync_timestamp"
        case isSyncing = "is_syncing"
        case iCloudSignedIn = "icloud_signed_in"
        case message
        case lastError = "last_error"
        case provider
        case customFolderPath = "custom_folder_path"
        case syncDirectory = "sync_directory"
        case syncFile = "sync_file"
        case customPresetsCount = "custom_presets_count"
        case loudnessTracksCount = "loudness_tracks_count"
        case dynamicsTracksCount = "dynamics_tracks_count"
        case roomProfilesCount = "room_profiles_count"
    }

    public init(
        enabled: Bool = false,
        status: String = "disabled",
        lastSyncAt: TimeInterval? = nil,
        message: String? = nil,
        provider: String? = nil,
        customFolderPath: String? = nil,
        syncDirectory: String? = nil,
        syncFile: String? = nil,
        customPresetsCount: Int? = nil,
        loudnessTracksCount: Int? = nil,
        dynamicsTracksCount: Int? = nil,
        roomProfilesCount: Int? = nil
    ) {
        self.enabled = enabled
        self.status = status
        self.lastSyncAt = lastSyncAt
        self.message = message
        self.provider = provider
        self.customFolderPath = customFolderPath
        self.syncDirectory = syncDirectory
        self.syncFile = syncFile
        self.customPresetsCount = customPresetsCount
        self.loudnessTracksCount = loudnessTracksCount
        self.dynamicsTracksCount = dynamicsTracksCount
        self.roomProfilesCount = roomProfilesCount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let isEnabled = container.decodeFlexibleBoolIfPresent(forKey: .enabled) ?? false
        let isSyncing = container.decodeFlexibleBoolIfPresent(forKey: .isSyncing) ?? false
        let iCloudSignedIn = container.decodeFlexibleBoolIfPresent(forKey: .iCloudSignedIn)
        self.enabled = isEnabled
        let lastErr = container.decodeFlexibleStringIfPresent(forKey: .lastError)
        let explicitMsg = container.decodeFlexibleStringIfPresent(forKey: .message)
        self.message = (explicitMsg?.isEmpty == false ? explicitMsg : nil) ?? (lastErr?.isEmpty == false ? lastErr : nil)
        if let explicitStatus = container.decodeFlexibleStringIfPresent(forKey: .status), !explicitStatus.isEmpty {
            self.status = explicitStatus
        } else if !isEnabled {
            self.status = "disabled"
        } else if isSyncing {
            self.status = "syncing"
        } else if self.message != nil {
            self.status = "error"
        } else if iCloudSignedIn == false {
            self.status = "not_signed_in"
        } else {
            self.status = "synced"
        }
        self.lastSyncAt = container.decodeFlexibleDoubleIfPresent(forKey: .lastSyncAt)
            ?? container.decodeFlexibleDoubleIfPresent(forKey: .lastSyncTimestamp)
        self.provider = container.decodeFlexibleStringIfPresent(forKey: .provider)
        self.customFolderPath = container.decodeFlexibleStringIfPresent(forKey: .customFolderPath)
        self.syncDirectory = container.decodeFlexibleStringIfPresent(forKey: .syncDirectory)
        self.syncFile = container.decodeFlexibleStringIfPresent(forKey: .syncFile)
        self.customPresetsCount = container.decodeFlexibleIntIfPresent(forKey: .customPresetsCount)
        self.loudnessTracksCount = container.decodeFlexibleIntIfPresent(forKey: .loudnessTracksCount)
        self.dynamicsTracksCount = container.decodeFlexibleIntIfPresent(forKey: .dynamicsTracksCount)
        self.roomProfilesCount = container.decodeFlexibleIntIfPresent(forKey: .roomProfilesCount)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(status, forKey: .status)
        try container.encodeIfPresent(lastSyncAt, forKey: .lastSyncAt)
        try container.encodeIfPresent(message, forKey: .message)
        try container.encodeIfPresent(provider, forKey: .provider)
        try container.encodeIfPresent(customFolderPath, forKey: .customFolderPath)
        try container.encodeIfPresent(syncDirectory, forKey: .syncDirectory)
        try container.encodeIfPresent(syncFile, forKey: .syncFile)
        try container.encodeIfPresent(customPresetsCount, forKey: .customPresetsCount)
        try container.encodeIfPresent(loudnessTracksCount, forKey: .loudnessTracksCount)
        try container.encodeIfPresent(dynamicsTracksCount, forKey: .dynamicsTracksCount)
        try container.encodeIfPresent(roomProfilesCount, forKey: .roomProfilesCount)
    }
}
