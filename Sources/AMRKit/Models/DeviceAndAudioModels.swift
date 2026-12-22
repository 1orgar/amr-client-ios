import Foundation

/// CoreAudio or DLNA/UPnP audio output device managed by AMRMac.
public struct AudioOutputDevice: Codable, Sendable, Equatable, Identifiable {
    public var id: Int
    public var uid: String
    public var name: String
    public var icon: String?
    public var currentSampleRate: Double?
    public var availableSampleRates: [Double]
    public var isDefault: Bool
    public var type: String?
    public var transportProtocol: String?
    public var manufacturer: String?
    public var model: String?
    public var location: String?
    public var controlUrl: String?
    public var transportType: String?
    public var isUSB: Bool
    public var maxBitDepth: Int?
    public var supportsNOS: Bool
    public var supportsDSDDoP: Bool
    public var maxDSDRate: Int?
    public var maxSampleRate: Double?
    public var supportsNativeDSD: Bool
    public var preferredDSDContainer: String?
    public var preferredDSDMimeType: String?
    public var isSDMLink: Bool
    public var hasSDMLinkCapability: Bool
    public var sdmLinkEnabled: Bool
    public var sdmLinkTransport: String?
    public var sdmLinkPort: Int?
    public var isNetwork: Bool

    public var isDLNA: Bool {
        let proto = (transportProtocol ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return type?.lowercased() == "dlna"
            || isNetwork
            || uid.hasPrefix("dlna:")
            || proto == "dlna"
            || proto == "bluos"
            || proto == "upnp_native_dsd"
    }

    public var localizedCapabilitySubtitle: String {
        if isSDMLink {
            let maxDsdText = maxDSDRate.map { "DSD\($0)" } ?? "DSD512"
            let maxPcmKhz = maxSampleRate.map { Int(($0 / 1000.0).rounded()) } ?? 768
            if isTrueNativeDSD {
                let container = (preferredDSDContainer ?? "DSD_U32_BE").uppercased()
                return "SDM-Link v1 \(sdmLinkTransportLabel) · Native \(maxDsdText) (\(container)) & PCM \(maxPcmKhz) kHz"
            }
            return "SDM-Link v1 \(sdmLinkTransportLabel) · PCM \(maxPcmKhz) kHz"
        }
        if isTrueNativeDSD {
            let maxDsdText = maxDSDRate.map { "DSD\($0)" } ?? "DSD512"
            return "UPnP / DLNA · Native \(maxDsdText)"
        }
        if isDLNA {
            if let maxRate = maxSampleRate, maxRate > 0 {
                let khz = Int((maxRate / 1000.0).rounded())
                return "DLNA / UPnP · PCM \(khz) kHz"
            }
            return "DLNA / UPnP"
        }
        var parts: [String] = []
        if let cur = currentSampleRate, cur > 0 {
            let khz = cur / 1000.0
            let formatted = khz.truncatingRemainder(dividingBy: 1) == 0
                ? String(format: "%.0f kHz", khz)
                : String(format: "%.1f kHz", khz)
            parts.append(formatted)
        }
        if !availableSampleRates.isEmpty {
            parts.append(AMRLocalization.format(
                "devices.bitperfect_rates",
                en: "Bit-Perfect (%d rates)",
                ru: "Bit-Perfect (%d частот)",
                availableSampleRates.count
            ))
        }
        return parts.joined(separator: " · ")
    }

    /// True when this device can accept 64-bit network DSP output (`SDM-Link v1` or `UPnP Native DSD / HQ NOS`).
    public var isNetworkDSPCapable: Bool {
        isSDMLink
            || supportsNativeDSD
            || transportProtocol?.lowercased() == "upnp_native_dsd"
            || (isDLNA && (supportsNOS || supportsDSDDoP))
    }

    /// True only when this network endpoint accepts native 1-bit DSD (`DSD_U32_BE`/`DSD_U32_LE` or `.dff`/`.dsf`),
    /// distinguishing Native DSD from `SDM-Link` DoP (`dop_s32_le`) and PCM-only (`s32_le`) endpoints.
    public var isTrueNativeDSD: Bool {
        let cont = (preferredDSDContainer ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if cont == "dop_s32_le" || cont == "s32_le" || cont == "s24_3le" || cont == "s16_le" {
            return false
        }
        if isSDMLink {
            return supportsNativeDSD || cont.hasPrefix("dsd_")
        }
        return supportsNativeDSD || transportProtocol?.lowercased() == "upnp_native_dsd"
    }

    public var isUPnPNativeDSD: Bool {
        isTrueNativeDSD
    }

    public var sdmLinkTransportLabel: String {
        (sdmLinkTransport?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "tcp") ? "TCP" : "UDP-ISO"
    }

    public var localizedPickerDisplayTitle: String {
        if isSDMLink && isTrueNativeDSD {
            return "\(name) · SDM-LINK · NATIVE DSD"
        }
        if isSDMLink {
            return "\(name) · SDM-LINK"
        }
        if isTrueNativeDSD {
            return "\(name) · NATIVE DSD"
        }
        if isDLNA {
            return "\(name) · DLNA"
        }
        return name
    }

    public init(
        id: Int,
        uid: String,
        name: String,
        icon: String? = nil,
        currentSampleRate: Double? = nil,
        availableSampleRates: [Double] = [],
        isDefault: Bool = false,
        type: String? = nil,
        transportProtocol: String? = nil,
        manufacturer: String? = nil,
        model: String? = nil,
        location: String? = nil,
        controlUrl: String? = nil,
        transportType: String? = nil,
        isUSB: Bool = false,
        maxBitDepth: Int? = nil,
        supportsNOS: Bool = false,
        supportsDSDDoP: Bool = false,
        maxDSDRate: Int? = nil,
        maxSampleRate: Double? = nil,
        supportsNativeDSD: Bool = false,
        preferredDSDContainer: String? = nil,
        preferredDSDMimeType: String? = nil,
        isSDMLink: Bool = false,
        hasSDMLinkCapability: Bool = false,
        sdmLinkEnabled: Bool = true,
        sdmLinkTransport: String? = nil,
        sdmLinkPort: Int? = nil,
        isNetwork: Bool = false
    ) {
        self.id = id
        self.uid = uid
        self.name = name
        self.icon = icon
        self.currentSampleRate = currentSampleRate
        self.availableSampleRates = availableSampleRates
        self.isDefault = isDefault
        self.type = type
        self.transportProtocol = transportProtocol
        self.manufacturer = manufacturer
        self.model = model
        self.location = location
        self.controlUrl = controlUrl
        self.transportType = transportType
        self.isUSB = isUSB
        self.maxBitDepth = maxBitDepth
        self.supportsNOS = supportsNOS
        self.supportsDSDDoP = supportsDSDDoP
        self.maxDSDRate = maxDSDRate
        self.maxSampleRate = maxSampleRate
        self.supportsNativeDSD = supportsNativeDSD
        self.preferredDSDContainer = preferredDSDContainer
        self.preferredDSDMimeType = preferredDSDMimeType
        self.isSDMLink = isSDMLink
        self.hasSDMLinkCapability = hasSDMLinkCapability
        self.sdmLinkEnabled = sdmLinkEnabled
        self.sdmLinkTransport = sdmLinkTransport
        self.sdmLinkPort = sdmLinkPort
        self.isNetwork = isNetwork
    }

    enum CodingKeys: String, CodingKey {
        case id
        case uid
        case name
        case icon
        case currentSampleRate
        case currentSampleRateSnake = "current_sample_rate"
        case sampleRate
        case sampleRateSnake = "sample_rate"
        case availableSampleRates
        case isDefault
        case type
        case transportProtocol = "protocol"
        case manufacturer
        case model
        case location
        case controlUrl
        case transportType
        case isUSB
        case maxBitDepth
        case supportsNOS
        case supportsNOSSnake = "supports_nos"
        case supportsDSDDoP
        case supportsDSDDoPSnake = "supports_dsd_dop"
        case maxDSDRate
        case maxDSDRateSnake = "max_dsd_rate"
        case maxSampleRate
        case maxSampleRateSnake = "max_sample_rate"
        case supportsNativeDSD
        case supportsNativeDSDSnake = "supports_native_dsd"
        case preferredDSDContainer
        case preferredDSDContainerSnake = "preferred_dsd_container"
        case preferredDSDMimeType
        case preferredDSDMimeTypeSnake = "preferred_dsd_mime_type"
        case isSDMLink
        case isSDMLinkSnake = "is_sdm_link"
        case hasSDMLinkCapability
        case hasSDMLinkCapabilitySnake = "has_sdm_link_capability"
        case sdmLinkEnabled
        case sdmLinkEnabledSnake = "sdm_link_enabled"
        case sdmLinkTransport
        case sdmLinkTransportSnake = "sdm_link_transport"
        case sdmLinkPort
        case sdmLinkPortSnake = "sdm_link_port"
        case isNetwork
        case isNetworkSnake = "is_network"
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(uid, forKey: .uid)
        try container.encode(name, forKey: .name)
        try container.encodeIfPresent(icon, forKey: .icon)
        try container.encodeIfPresent(currentSampleRate, forKey: .currentSampleRate)
        try container.encode(availableSampleRates, forKey: .availableSampleRates)
        try container.encode(isDefault, forKey: .isDefault)
        try container.encodeIfPresent(type, forKey: .type)
        try container.encodeIfPresent(transportProtocol, forKey: .transportProtocol)
        try container.encodeIfPresent(manufacturer, forKey: .manufacturer)
        try container.encodeIfPresent(model, forKey: .model)
        try container.encodeIfPresent(location, forKey: .location)
        try container.encodeIfPresent(controlUrl, forKey: .controlUrl)
        try container.encodeIfPresent(transportType, forKey: .transportType)
        try container.encode(isUSB, forKey: .isUSB)
        try container.encodeIfPresent(maxBitDepth, forKey: .maxBitDepth)
        try container.encode(supportsNOS, forKey: .supportsNOS)
        try container.encode(supportsDSDDoP, forKey: .supportsDSDDoP)
        try container.encodeIfPresent(maxDSDRate, forKey: .maxDSDRate)
        try container.encodeIfPresent(maxSampleRate, forKey: .maxSampleRate)
        try container.encode(supportsNativeDSD, forKey: .supportsNativeDSD)
        try container.encodeIfPresent(preferredDSDContainer, forKey: .preferredDSDContainer)
        try container.encodeIfPresent(preferredDSDMimeType, forKey: .preferredDSDMimeType)
        try container.encode(isSDMLink, forKey: .isSDMLink)
        try container.encode(hasSDMLinkCapability, forKey: .hasSDMLinkCapability)
        try container.encode(sdmLinkEnabled, forKey: .sdmLinkEnabled)
        try container.encodeIfPresent(sdmLinkTransport, forKey: .sdmLinkTransport)
        try container.encodeIfPresent(sdmLinkPort, forKey: .sdmLinkPort)
        try container.encode(isNetwork, forKey: .isNetwork)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = container.decodeFlexibleIntIfPresent(forKey: .id) ?? 0
        self.uid = try container.decodeIfPresent(String.self, forKey: .uid) ?? String(self.id)
        self.name = try container.decode(String.self, forKey: .name)
        self.icon = try container.decodeIfPresent(String.self, forKey: .icon)
        self.currentSampleRate = container.decodeFlexibleDoubleIfPresent(forKey: .sampleRate)
            ?? container.decodeFlexibleDoubleIfPresent(forKey: .sampleRateSnake)
            ?? container.decodeFlexibleDoubleIfPresent(forKey: .currentSampleRate)
            ?? container.decodeFlexibleDoubleIfPresent(forKey: .currentSampleRateSnake)
        self.availableSampleRates = try container.decodeIfPresent([Double].self, forKey: .availableSampleRates) ?? []
        self.isDefault = try container.decodeIfPresent(Bool.self, forKey: .isDefault) ?? false
        self.type = try container.decodeIfPresent(String.self, forKey: .type)
        self.transportProtocol = try container.decodeIfPresent(String.self, forKey: .transportProtocol)
        self.manufacturer = try container.decodeIfPresent(String.self, forKey: .manufacturer)
        self.model = try container.decodeIfPresent(String.self, forKey: .model)
        self.location = try container.decodeIfPresent(String.self, forKey: .location)
        self.controlUrl = try container.decodeIfPresent(String.self, forKey: .controlUrl)
        self.transportType = try container.decodeIfPresent(String.self, forKey: .transportType)
        self.isUSB = try container.decodeIfPresent(Bool.self, forKey: .isUSB) ?? false
        self.maxBitDepth = try container.decodeIfPresent(Int.self, forKey: .maxBitDepth)
        self.supportsNOS = container.decodeFlexibleBoolIfPresent(forKey: .supportsNOS)
            ?? container.decodeFlexibleBoolIfPresent(forKey: .supportsNOSSnake)
            ?? false
        self.supportsDSDDoP = container.decodeFlexibleBoolIfPresent(forKey: .supportsDSDDoP)
            ?? container.decodeFlexibleBoolIfPresent(forKey: .supportsDSDDoPSnake)
            ?? false
        self.maxDSDRate = container.decodeFlexibleIntIfPresent(forKey: .maxDSDRate)
            ?? container.decodeFlexibleIntIfPresent(forKey: .maxDSDRateSnake)
        self.maxSampleRate = container.decodeFlexibleDoubleIfPresent(forKey: .maxSampleRate)
            ?? container.decodeFlexibleDoubleIfPresent(forKey: .maxSampleRateSnake)
        let decodedIsSDMLink = container.decodeFlexibleBoolIfPresent(forKey: .isSDMLink)
            ?? container.decodeFlexibleBoolIfPresent(forKey: .isSDMLinkSnake)
            ?? false
        self.isSDMLink = decodedIsSDMLink
        self.hasSDMLinkCapability = container.decodeFlexibleBoolIfPresent(forKey: .hasSDMLinkCapability)
            ?? container.decodeFlexibleBoolIfPresent(forKey: .hasSDMLinkCapabilitySnake)
            ?? decodedIsSDMLink
        self.sdmLinkEnabled = container.decodeFlexibleBoolIfPresent(forKey: .sdmLinkEnabled)
            ?? container.decodeFlexibleBoolIfPresent(forKey: .sdmLinkEnabledSnake)
            ?? true
        self.sdmLinkTransport = (try? container.decodeIfPresent(String.self, forKey: .sdmLinkTransport))
            ?? (try? container.decodeIfPresent(String.self, forKey: .sdmLinkTransportSnake))
        self.sdmLinkPort = container.decodeFlexibleIntIfPresent(forKey: .sdmLinkPort)
            ?? container.decodeFlexibleIntIfPresent(forKey: .sdmLinkPortSnake)
        self.isNetwork = container.decodeFlexibleBoolIfPresent(forKey: .isNetwork)
            ?? container.decodeFlexibleBoolIfPresent(forKey: .isNetworkSnake)
            ?? false
        self.preferredDSDContainer = try container.decodeIfPresent(String.self, forKey: .preferredDSDContainer)
            ?? container.decodeIfPresent(String.self, forKey: .preferredDSDContainerSnake)
        self.preferredDSDMimeType = try container.decodeIfPresent(String.self, forKey: .preferredDSDMimeType)
            ?? container.decodeIfPresent(String.self, forKey: .preferredDSDMimeTypeSnake)
        let rawContainerLower = (self.preferredDSDContainer ?? "").lowercased()
        let isNonNativeWire = rawContainerLower == "dop_s32_le" || rawContainerLower == "s32_le" || rawContainerLower == "s24_3le" || rawContainerLower == "s16_le"
        self.supportsNativeDSD = container.decodeFlexibleBoolIfPresent(forKey: .supportsNativeDSD)
            ?? container.decodeFlexibleBoolIfPresent(forKey: .supportsNativeDSDSnake)
            ?? (self.transportProtocol?.lowercased() == "upnp_native_dsd" && !decodedIsSDMLink && !isNonNativeWire)
    }
}

/// Response payload for `get_audio_devices` and `set_audio_device`.
public struct AudioDevicesResponse: Codable, Sendable, Equatable {
    public var devices: [AudioOutputDevice]
    public var currentDevice: AudioOutputDevice?

    public init(devices: [AudioOutputDevice] = [], currentDevice: AudioOutputDevice? = nil) {
        self.devices = devices
        self.currentDevice = currentDevice
    }

    enum CodingKeys: String, CodingKey {
        case devices
        case currentDevice = "current_device"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.devices = try container.decodeIfPresent([AudioOutputDevice].self, forKey: .devices) ?? []
        self.currentDevice = try container.decodeIfPresent(AudioOutputDevice.self, forKey: .currentDevice)
    }
}

/// Allowed client device classes accepted by AMRMac `register_device`.
public enum AMRClientDeviceType: String, Codable, Sendable, Equatable, CaseIterable {
    case mobile
    case tablet
    case tv
    case desktop
}

/// Client authorization record returned by `register_device`, `get_device_status`, and `device_auth_status`.
public struct ClientDeviceAuth: Codable, Sendable, Equatable, Identifiable {
    public var id: String { deviceId }

    public var deviceId: String
    public var shortId: String
    public var deviceName: String
    public var deviceType: AMRClientDeviceType
    public var authorized: Bool
    public var removed: Bool
    public var lockScreenControls: Bool
    public var allowDACSelection: Bool
    public var allowDSPPresetSelection: Bool
    public var allowRoomMeasurement: Bool
    public var allowLateNightMode: Bool
    public var allowLibraryModification: Bool
    public var firstSeenAt: String?
    public var lastSeenAt: String?
    public var lastIP: String?
    public var gitCommit: String?
    public var gitCommitDate: String?
    public var deviceSecret: String?

    public init(
        deviceId: String,
        shortId: String,
        deviceName: String,
        deviceType: AMRClientDeviceType = .mobile,
        authorized: Bool = false,
        removed: Bool = false,
        lockScreenControls: Bool = false,
        allowDACSelection: Bool = false,
        allowDSPPresetSelection: Bool = false,
        allowRoomMeasurement: Bool = false,
        allowLateNightMode: Bool = false,
        allowLibraryModification: Bool = false,
        firstSeenAt: String? = nil,
        lastSeenAt: String? = nil,
        lastIP: String? = nil,
        gitCommit: String? = nil,
        gitCommitDate: String? = nil,
        deviceSecret: String? = nil
    ) {
        self.deviceId = deviceId
        self.shortId = shortId
        self.deviceName = deviceName
        self.deviceType = deviceType
        self.authorized = authorized
        self.removed = removed
        self.lockScreenControls = lockScreenControls
        self.allowDACSelection = allowDACSelection
        self.allowDSPPresetSelection = allowDSPPresetSelection
        self.allowRoomMeasurement = allowRoomMeasurement
        self.allowLateNightMode = allowLateNightMode
        self.allowLibraryModification = allowLibraryModification
        self.firstSeenAt = firstSeenAt
        self.lastSeenAt = lastSeenAt
        self.lastIP = lastIP
        self.gitCommit = gitCommit
        self.gitCommitDate = gitCommitDate
        self.deviceSecret = deviceSecret
    }

    enum CodingKeys: String, CodingKey {
        case deviceId = "device_id"
        case shortId = "short_id"
        case deviceName = "device_name"
        case deviceType = "device_type"
        case authorized
        case isAuthorized = "is_authorized"
        case removed
        case lockScreenControls = "lock_screen_controls"
        case allowDACSelection = "allow_dac_selection"
        case allowDSPPresetSelection = "allow_dsp_preset_selection"
        case allowRoomMeasurement = "allow_room_measurement"
        case allowLateNightMode = "allow_late_night_mode"
        case allowLibraryModification = "allow_library_modification"
        case firstSeenAt = "first_seen_at"
        case lastSeenAt = "last_seen_at"
        case lastIP = "last_ip"
        case gitCommit = "git_commit"
        case gitCommitDate = "git_commit_date"
        case deviceSecret = "device_secret"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.deviceId = try container.decode(String.self, forKey: .deviceId)
        self.shortId = container.decodeFlexibleStringIfPresent(forKey: .shortId) ?? String(deviceId.prefix(6)).uppercased()
        self.deviceName = container.decodeFlexibleStringIfPresent(forKey: .deviceName) ?? "iPhone"
        self.deviceType = (try? container.decodeIfPresent(AMRClientDeviceType.self, forKey: .deviceType)) ?? .mobile
        let authA = container.decodeFlexibleBoolIfPresent(forKey: .authorized)
        let authB = container.decodeFlexibleBoolIfPresent(forKey: .isAuthorized)
        self.authorized = authA ?? authB ?? false
        self.removed = container.decodeFlexibleBoolIfPresent(forKey: .removed) ?? false
        self.lockScreenControls = container.decodeFlexibleBoolIfPresent(forKey: .lockScreenControls) ?? false
        self.allowDACSelection = container.decodeFlexibleBoolIfPresent(forKey: .allowDACSelection) ?? false
        self.allowDSPPresetSelection = container.decodeFlexibleBoolIfPresent(forKey: .allowDSPPresetSelection) ?? false
        self.allowRoomMeasurement = container.decodeFlexibleBoolIfPresent(forKey: .allowRoomMeasurement) ?? false
        self.allowLateNightMode = container.decodeFlexibleBoolIfPresent(forKey: .allowLateNightMode) ?? false
        self.allowLibraryModification = container.decodeFlexibleBoolIfPresent(forKey: .allowLibraryModification) ?? false
        self.firstSeenAt = container.decodeFlexibleStringIfPresent(forKey: .firstSeenAt)
        self.lastSeenAt = container.decodeFlexibleStringIfPresent(forKey: .lastSeenAt)
        self.lastIP = container.decodeFlexibleStringIfPresent(forKey: .lastIP)
        self.gitCommit = container.decodeFlexibleStringIfPresent(forKey: .gitCommit)
        self.gitCommitDate = container.decodeFlexibleStringIfPresent(forKey: .gitCommitDate)
        self.deviceSecret = container.decodeFlexibleStringIfPresent(forKey: .deviceSecret)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(deviceId, forKey: .deviceId)
        try container.encode(shortId, forKey: .shortId)
        try container.encode(deviceName, forKey: .deviceName)
        try container.encode(deviceType, forKey: .deviceType)
        try container.encode(authorized, forKey: .authorized)
        try container.encode(removed, forKey: .removed)
        try container.encode(lockScreenControls, forKey: .lockScreenControls)
        try container.encode(allowDACSelection, forKey: .allowDACSelection)
        try container.encode(allowDSPPresetSelection, forKey: .allowDSPPresetSelection)
        try container.encode(allowRoomMeasurement, forKey: .allowRoomMeasurement)
        try container.encode(allowLateNightMode, forKey: .allowLateNightMode)
        try container.encode(allowLibraryModification, forKey: .allowLibraryModification)
        try container.encodeIfPresent(firstSeenAt, forKey: .firstSeenAt)
        try container.encodeIfPresent(lastSeenAt, forKey: .lastSeenAt)
        try container.encodeIfPresent(lastIP, forKey: .lastIP)
        try container.encodeIfPresent(gitCommit, forKey: .gitCommit)
        try container.encodeIfPresent(gitCommitDate, forKey: .gitCommitDate)
        try container.encodeIfPresent(deviceSecret, forKey: .deviceSecret)
    }
}

/// Guest invite QR payload returned by `get_share_access_qr`.
public struct ShareAccessQRPayload: Codable, Sendable, Equatable {
    public var shareURL: String
    public var baseURL: String?
    public var inviteToken: String?
    public var qrDataURL: String?
    public var lanIP: String?
    public var port: Int?

    public init(
        shareURL: String,
        baseURL: String? = nil,
        inviteToken: String? = nil,
        qrDataURL: String? = nil,
        lanIP: String? = nil,
        port: Int? = nil
    ) {
        self.shareURL = shareURL
        self.baseURL = baseURL
        self.inviteToken = inviteToken
        self.qrDataURL = qrDataURL
        self.lanIP = lanIP
        self.port = port
    }

    enum CodingKeys: String, CodingKey {
        case shareURL = "share_url"
        case baseURL = "base_url"
        case inviteToken = "invite_token"
        case qrDataURL = "qr_data_url"
        case lanIP = "lan_ip"
        case port
    }
}

/// Canonical WLED effect modes matching `AMRMac.WLEDDDPController.supportedModes` and PWA `#wled-mode-select`.
public enum WLEDMode: String, Codable, Sendable, CaseIterable, Identifiable {
    case off
    case vuCenter = "vu_center"
    case shockwave
    case harmonic
    case supernova
    case prismCenter = "prism_center"
    case duetWings = "duet_wings"
    case spectrum
    case breathing
    case ambilight
    case `static` = "static"

    public var id: String { rawValue }

    /// Active effect modes excluding `off`, for quick-enable menus.
    public static var activeEffectModes: [WLEDMode] {
        allCases.filter { $0 != .off }
    }

    public static func normalize(_ raw: String) -> String {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch clean {
        case "aurora": return WLEDMode.spectrum.rawValue
        case "sunset", "vu", "ambient_vu": return WLEDMode.vuCenter.rawValue
        case "prism": return WLEDMode.prismCenter.rawValue
        case "pulse": return WLEDMode.breathing.rawValue
        case "solid": return WLEDMode.static.rawValue
        default:
            return WLEDMode(rawValue: clean)?.rawValue ?? WLEDMode.vuCenter.rawValue
        }
    }

    public var localizedTitle: String {
        switch self {
        case .off:
            return AMRLocalization.string("wled.mode.off", en: "Off", ru: "Без подсветки")
        case .vuCenter:
            return AMRLocalization.string("wled.mode.vu_center", en: "Symmetric Pulse (Center-Out VU)", ru: "Симметричный пульс (раскрытие от центра)")
        case .shockwave:
            return AMRLocalization.string("wled.mode.shockwave", en: "Shockwave (Beat Rings from Center)", ru: "Ударная волна (кольца бита от центра)")
        case .harmonic:
            return AMRLocalization.string("wled.mode.harmonic", en: "Harmonic Resonance (Center Color Waves)", ru: "Гармонический резонанс (волны цвета от центра)")
        case .supernova:
            return AMRLocalization.string("wled.mode.supernova", en: "Supernova (Core Flash & Corona)", ru: "Сверхновая (ядро бита и корона от центра)")
        case .prismCenter:
            return AMRLocalization.string("wled.mode.prism_center", en: "Center Prism (Flowing Cover Hues)", ru: "Призма от центра (перелив оттенков обложки)")
        case .duetWings:
            return AMRLocalization.string("wled.mode.duet_wings", en: "Counter-Pulse (Center Bass · Edge Highs)", ru: "Встречный импульс (бас в центре · верх с краёв)")
        case .spectrum:
            return AMRLocalization.string("wled.mode.spectrum", en: "Spectral Equalizer (Bass · Mids · Highs)", ru: "Спектральный эквалайзер (Бас · Вокал · Верх)")
        case .breathing:
            return AMRLocalization.string("wled.mode.breathing", en: "Rhythm Sine Wave (Center Contrast)", ru: "Синусоида ритма (контрастная волна от центра)")
        case .ambilight:
            return AMRLocalization.string("wled.mode.ambilight", en: "Live Ambilight (16 Zones + Audio Pulse)", ru: "Живой Ambilight (16 зон + пульс музыки)")
        case .static:
            return AMRLocalization.string("wled.mode.static", en: "Static Artwork Palette", ru: "Статичная палитра обложки")
        }
    }

    public var shortLabel: String {
        switch self {
        case .off:
            return AMRLocalization.string("wled.short.off", en: "Off", ru: "Выкл")
        case .vuCenter:
            return AMRLocalization.string("wled.short.vu_center", en: "Symmetric Pulse", ru: "Пульс от центра")
        case .shockwave:
            return AMRLocalization.string("wled.short.shockwave", en: "Shockwave", ru: "Ударная волна")
        case .harmonic:
            return AMRLocalization.string("wled.short.harmonic", en: "Harmonic", ru: "Резонанс")
        case .supernova:
            return AMRLocalization.string("wled.short.supernova", en: "Supernova", ru: "Сверхновая")
        case .prismCenter:
            return AMRLocalization.string("wled.short.prism_center", en: "Center Prism", ru: "Призма")
        case .duetWings:
            return AMRLocalization.string("wled.short.duet_wings", en: "Counter-Pulse", ru: "Встречный импульс")
        case .spectrum:
            return AMRLocalization.string("wled.short.spectrum", en: "Spectrum EQ", ru: "Спектр")
        case .breathing:
            return AMRLocalization.string("wled.short.breathing", en: "Sine Wave", ru: "Синусоида")
        case .ambilight:
            return "Ambilight"
        case .static:
            return AMRLocalization.string("wled.short.static", en: "Static Palette", ru: "Палитра")
        }
    }

    public static func localizedTitle(for raw: String) -> String {
        WLEDMode(rawValue: normalize(raw))?.localizedTitle ?? raw
    }

    public static func shortLabel(for raw: String) -> String {
        WLEDMode(rawValue: normalize(raw))?.shortLabel ?? raw.uppercased()
    }
}

/// Canonical WLED auto-off intervals matching `AMRMac.WLEDDDPController.presetIdleAutoOffIntervals`.
public enum WLEDIdleTimeout {
    public static let presetSeconds: [Int] = [0, 15, 30, 60, 120, 300, 600, 900, 1800]

    public static func menuTitle(for seconds: Int) -> String {
        switch seconds {
        case ..<1:
            return AMRLocalization.string("wled.idle.0", en: "Never (Keep Dimmed Glow)", ru: "Никогда (оставлять приглушённый фон)")
        case 15:
            return AMRLocalization.string("wled.idle.15", en: "After 15 seconds", ru: "Через 15 секунд")
        case 30:
            return AMRLocalization.string("wled.idle.30", en: "After 30 seconds", ru: "Через 30 секунд")
        case 60:
            return AMRLocalization.string("wled.idle.60", en: "After 1 minute", ru: "Через 1 минуту")
        case 120:
            return AMRLocalization.string("wled.idle.120", en: "After 2 minutes", ru: "Через 2 минуты")
        case 300:
            return AMRLocalization.string("wled.idle.300", en: "After 5 minutes", ru: "Через 5 минут")
        case 600:
            return AMRLocalization.string("wled.idle.600", en: "After 10 minutes", ru: "Через 10 минут")
        case 900:
            return AMRLocalization.string("wled.idle.900", en: "After 15 minutes", ru: "Через 15 минут")
        case 1800:
            return AMRLocalization.string("wled.idle.1800", en: "After 30 minutes", ru: "Через 30 минут")
        default:
            if seconds < 60 {
                return AMRLocalization.plural(
                    seconds,
                    enOne: "After %d second",
                    enOther: "After %d seconds",
                    ruOne: "Через %d секунду",
                    ruFew: "Через %d секунды",
                    ruMany: "Через %d секунд"
                )
            }
            return AMRLocalization.format("wled.idle.min_custom", en: "After %d min", ru: "Через %d мин", seconds / 60)
        }
    }

    public static func shortStatus(for seconds: Int) -> String {
        if seconds <= 0 {
            return AMRLocalization.string("wled.sleep.off", en: "Auto-Off: Off", ru: "Автовыкл: Выкл")
        }
        if seconds < 60 {
            return AMRLocalization.format("wled.sleep.sec", en: "Auto-Off: %ds", ru: "Автовыкл: %d с", seconds)
        }
        return AMRLocalization.format("wled.sleep.min", en: "Auto-Off: %dm", ru: "Автовыкл: %d м", seconds / 60)
    }
}

/// WLED DDP reactive LED controller settings.
public struct WLEDSettings: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var ip: String
    public var udpPort: Int
    public var mode: String
    public var ledCount: Int
    public var brightness: Int
    public var defaultTVMode: Bool
    public var idleAutoOffSeconds: Int
    public var idleSleeping: Bool

    public var normalizedMode: String {
        WLEDMode.normalize(mode)
    }

    public init(
        enabled: Bool = false,
        ip: String = "",
        udpPort: Int = 21324,
        mode: String = "vu_center",
        ledCount: Int = 120,
        brightness: Int = 204,
        defaultTVMode: Bool = false,
        idleAutoOffSeconds: Int = 300,
        idleSleeping: Bool = false
    ) {
        self.enabled = enabled
        self.ip = ip
        self.udpPort = udpPort
        self.mode = WLEDMode.normalize(mode)
        self.ledCount = ledCount
        self.brightness = brightness
        self.defaultTVMode = defaultTVMode
        self.idleAutoOffSeconds = idleAutoOffSeconds
        self.idleSleeping = idleSleeping
    }

    enum CodingKeys: String, CodingKey {
        case enabled
        case ip
        case udpPort = "udp_port"
        case mode
        case ledCount = "led_count"
        case brightness
        case defaultTVMode = "default_tv_mode"
        case idleAutoOffSeconds = "idle_auto_off_seconds"
        case idleSleeping = "idle_sleeping"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.enabled = container.decodeFlexibleBoolIfPresent(forKey: .enabled) ?? false
        self.ip = container.decodeFlexibleStringIfPresent(forKey: .ip) ?? ""
        self.udpPort = container.decodeFlexibleIntIfPresent(forKey: .udpPort) ?? 21324
        let rawMode = container.decodeFlexibleStringIfPresent(forKey: .mode) ?? "vu_center"
        self.mode = WLEDMode.normalize(rawMode)
        self.ledCount = container.decodeFlexibleIntIfPresent(forKey: .ledCount) ?? 120
        self.brightness = container.decodeByteLevelIfPresent(forKey: .brightness) ?? 204
        self.defaultTVMode = container.decodeFlexibleBoolIfPresent(forKey: .defaultTVMode) ?? false
        self.idleAutoOffSeconds = container.decodeFlexibleIntIfPresent(forKey: .idleAutoOffSeconds) ?? 300
        self.idleSleeping = container.decodeFlexibleBoolIfPresent(forKey: .idleSleeping) ?? false
    }
}

/// Album pinned in TV / StandBy showcase library configuration.
public struct TVLibraryAlbumSelection: Codable, Sendable, Equatable, Identifiable {
    public var key: String
    public var id: String
    public var name: String
    public var artist: String

    public static func makeSelectionKey(name: String, artist: String) -> String {
        let fold: (String) -> String = { raw in
            raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
        }
        return "\(fold(name))|\(fold(artist))"
    }

    public init(key: String? = nil, id: String = "", name: String, artist: String) {
        self.name = name
        self.artist = artist
        self.id = id
        self.key = (key?.isEmpty == false) ? key! : Self.makeSelectionKey(name: name, artist: artist)
    }

    enum CodingKeys: String, CodingKey {
        case key
        case id
        case name
        case artist
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedName = container.decodeFlexibleStringIfPresent(forKey: .name) ?? ""
        let decodedArtist = container.decodeFlexibleStringIfPresent(forKey: .artist) ?? ""
        self.name = decodedName
        self.artist = decodedArtist
        self.id = container.decodeFlexibleStringIfPresent(forKey: .id) ?? ""
        let decodedKey = container.decodeFlexibleStringIfPresent(forKey: .key) ?? ""
        self.key = decodedKey.isEmpty ? Self.makeSelectionKey(name: decodedName, artist: decodedArtist) : decodedKey
    }
}

/// StandBy / TV mode showcase configuration (`get_tv_library_config` / `set_tv_library_config`).
public struct TVLibraryConfiguration: Codable, Sendable, Equatable {
    public static let validAlbumsModes: Set<String> = ["recent", "selected", "none"]

    public var showMyStation: Bool
    public var showDiscoveryStation: Bool
    public var showFavoritesMix: Bool
    public var showHeavyRotation: Bool
    public var playlistsMode: String
    public var selectedPlaylistNames: [String]
    public var albumsMode: String
    public var selectedAlbums: [TVLibraryAlbumSelection]

    public init(
        showMyStation: Bool = true,
        showDiscoveryStation: Bool = true,
        showFavoritesMix: Bool = true,
        showHeavyRotation: Bool = true,
        playlistsMode: String = "all",
        selectedPlaylistNames: [String] = [],
        albumsMode: String = "recent",
        selectedAlbums: [TVLibraryAlbumSelection] = []
    ) {
        self.showMyStation = showMyStation
        self.showDiscoveryStation = showDiscoveryStation
        self.showFavoritesMix = showFavoritesMix
        self.showHeavyRotation = showHeavyRotation
        self.playlistsMode = playlistsMode
        self.selectedPlaylistNames = selectedPlaylistNames
        self.albumsMode = Self.validAlbumsModes.contains(albumsMode) ? albumsMode : "recent"
        self.selectedAlbums = selectedAlbums
    }

    enum CodingKeys: String, CodingKey {
        case showMyStation = "show_my_station"
        case showDiscoveryStation = "show_discovery_station"
        case showFavoritesMix = "show_favorites_mix"
        case showHeavyRotation = "show_heavy_rotation"
        case playlistsMode = "playlists_mode"
        case selectedPlaylistNames = "selected_playlist_names"
        case albumsMode = "albums_mode"
        case selectedAlbums = "selected_albums"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.showMyStation = try container.decodeIfPresent(Bool.self, forKey: .showMyStation) ?? true
        self.showDiscoveryStation = try container.decodeIfPresent(Bool.self, forKey: .showDiscoveryStation) ?? true
        self.showFavoritesMix = try container.decodeIfPresent(Bool.self, forKey: .showFavoritesMix) ?? true
        self.showHeavyRotation = try container.decodeIfPresent(Bool.self, forKey: .showHeavyRotation) ?? true
        self.playlistsMode = try container.decodeIfPresent(String.self, forKey: .playlistsMode) ?? "all"
        self.selectedPlaylistNames = try container.decodeIfPresent([String].self, forKey: .selectedPlaylistNames) ?? []
        let rawAlbumsMode = try container.decodeIfPresent(String.self, forKey: .albumsMode) ?? "recent"
        self.albumsMode = Self.validAlbumsModes.contains(rawAlbumsMode) ? rawAlbumsMode : "recent"
        self.selectedAlbums = try container.decodeIfPresent([TVLibraryAlbumSelection].self, forKey: .selectedAlbums) ?? []
    }
}

/// DLNA / UPnP discovery state returned by `get_dlna_discovery_status`.
public struct DLNADiscoveryStatus: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var discoveredCount: Int

    public init(enabled: Bool = false, discoveredCount: Int = 0) {
        self.enabled = enabled
        self.discoveredCount = discoveredCount
    }

    enum CodingKeys: String, CodingKey {
        case enabled
        case discoveredCount = "discovered_count"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.enabled = container.decodeFlexibleBoolIfPresent(forKey: .enabled) ?? false
        self.discoveredCount = container.decodeFlexibleIntIfPresent(forKey: .discoveredCount) ?? 0
    }
}

/// Local UPnP Digital Media Renderer status returned by `get_local_dmr_status`.
public struct LocalDMRStatus: Codable, Sendable, Equatable {
    public var enabled: Bool

    public init(enabled: Bool = false) {
        self.enabled = enabled
    }

    enum CodingKeys: String, CodingKey {
        case enabled
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.enabled = container.decodeFlexibleBoolIfPresent(forKey: .enabled) ?? false
    }
}

/// Animated Apple Music motion artwork lookup response returned by `get_motion_artwork`.
public struct MotionArtworkResponse: Codable, Sendable, Equatable {
    public var motionURL: String
    public var track: String
    public var artist: String
    public var album: String

    public init(motionURL: String = "", track: String = "", artist: String = "", album: String = "") {
        self.motionURL = motionURL
        self.track = track
        self.artist = artist
        self.album = album
    }

    enum CodingKeys: String, CodingKey {
        case motionURL = "motion_url"
        case track
        case artist
        case album
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.motionURL = try container.decodeIfPresent(String.self, forKey: .motionURL) ?? ""
        self.track = try container.decodeIfPresent(String.self, forKey: .track) ?? ""
        self.artist = try container.decodeIfPresent(String.self, forKey: .artist) ?? ""
        self.album = try container.decodeIfPresent(String.self, forKey: .album) ?? ""
    }
}

// MARK: - Visual Hardware Signal Path Topology

/// Placement slot for a custom physical stage inside the Signal Path visualizer.
public enum SignalPathStagePlacement: String, Codable, Sendable, CaseIterable, Identifiable {
    case beforeDac = "before_dac"
    case afterDac = "after_dac"
    case afterAmp = "after_amp"

    public var id: String { rawValue }

    public var localizedTitle: String {
        switch self {
        case .beforeDac:
            return AMRLocalization.string("topo.placement.before_dac", en: "Before DAC (Digital)", ru: "До ЦАП (Цифра)")
        case .afterDac:
            return AMRLocalization.string("topo.placement.after_dac", en: "After DAC (Analog)", ru: "После ЦАП (Аналог)")
        case .afterAmp:
            return AMRLocalization.string("topo.placement.after_amp", en: "End of Chain (After Amp)", ru: "В конце тракта (После усилителя)")
        }
    }
}

/// Hardware role for a custom Signal Path stage (`SignalPathTopologyStore.swift`).
public enum SignalPathStageRole: String, Codable, Sendable, CaseIterable, Identifiable {
    case ddc = "ddc"
    case reclocker = "reclocker"
    case streamer = "streamer"
    case dac = "dac"
    case preamp = "preamp"
    case powerAmp = "power_amp"
    case integratedAmp = "integrated_amp"
    case headphoneAmp = "headphone_amp"
    case speakers = "speakers"
    case custom = "custom"

    public var id: String { rawValue }

    public var defaultPlacement: SignalPathStagePlacement {
        switch self {
        case .ddc, .reclocker, .streamer: return .beforeDac
        case .dac, .preamp, .integratedAmp, .headphoneAmp, .custom: return .afterDac
        case .powerAmp, .speakers: return .afterAmp
        }
    }

    public var defaultConnection: String {
        switch self {
        case .ddc: return "USB → I²S"
        case .reclocker: return "USB 2.0 • OCXO"
        case .streamer: return "Ethernet → USB"
        case .dac: return "I²S LVDS"
        case .preamp: return AMRLocalization.string("topo.conn.xlr", en: "XLR Balanced", ru: "XLR Балансный")
        case .powerAmp: return AMRLocalization.string("topo.conn.xlr", en: "XLR Balanced", ru: "XLR Балансный")
        case .integratedAmp: return "XLR / RCA"
        case .headphoneAmp: return AMRLocalization.string("topo.conn.xlr", en: "XLR Balanced", ru: "XLR Балансный")
        case .speakers: return AMRLocalization.string("topo.conn.speaker_cable", en: "Speaker Cable", ru: "Акустический кабель")
        case .custom: return "XLR / RCA"
        }
    }

    public var localizedTitle: String {
        switch self {
        case .ddc: return AMRLocalization.string("topo.role.ddc", en: "DDC / Digital Interface", ru: "DDC / Цифровой конвертер")
        case .reclocker: return AMRLocalization.string("topo.role.reclocker", en: "USB Reclocker / Isolator", ru: "USB Реклокер / Изолятор")
        case .streamer: return AMRLocalization.string("topo.role.streamer", en: "Network Streamer / Bridge", ru: "Сетевой стример / Мост")
        case .dac: return AMRLocalization.string("topo.role.dac", en: "External DAC", ru: "Внешний ЦАП")
        case .preamp: return AMRLocalization.string("topo.role.preamp", en: "Preamplifier", ru: "Предусилитель")
        case .powerAmp: return AMRLocalization.string("topo.role.power_amp", en: "Power Amplifier", ru: "Усилитель мощности")
        case .integratedAmp: return AMRLocalization.string("topo.role.integrated_amp", en: "Integrated Amplifier", ru: "Интегральный усилитель")
        case .headphoneAmp: return AMRLocalization.string("topo.role.headphone_amp", en: "Headphone Amplifier", ru: "Усилитель для наушников")
        case .speakers: return AMRLocalization.string("topo.role.speakers", en: "Speakers / Headphones", ru: "Акустика / Наушники")
        case .custom: return AMRLocalization.string("topo.role.custom", en: "Custom Component", ru: "Свой компонент")
        }
    }

    public var badgeLabel: String {
        switch self {
        case .ddc: return "DDC"
        case .reclocker: return AMRLocalization.string("topo.badge.reclocker", en: "RECLOCKER", ru: "РЕКЛОКЕР")
        case .streamer: return AMRLocalization.string("topo.badge.streamer", en: "BRIDGE", ru: "СТРИМЕР")
        case .dac: return AMRLocalization.string("topo.badge.dac", en: "DAC", ru: "ЦАП")
        case .preamp: return AMRLocalization.string("topo.badge.preamp", en: "PREAMP", ru: "ПРЕДУСИЛИТЕЛЬ")
        case .powerAmp: return AMRLocalization.string("topo.badge.power_amp", en: "POWER AMP", ru: "МОЩНИК")
        case .integratedAmp: return AMRLocalization.string("topo.badge.amp", en: "AMP", ru: "УСИЛИТЕЛЬ")
        case .headphoneAmp: return AMRLocalization.string("topo.badge.head_amp", en: "HEAD-AMP", ru: "УСИЛ. НАУШНИКОВ")
        case .speakers: return AMRLocalization.string("topo.badge.speakers", en: "SPEAKERS", ru: "АКУСТИКА")
        case .custom: return AMRLocalization.string("topo.badge.custom", en: "STAGE", ru: "КАСКАД")
        }
    }
}

public struct SignalPathCustomNode: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var role: SignalPathStageRole
    public var name: String
    public var connection: String
    public var details: String
    public var placement: SignalPathStagePlacement
    public var isEnabled: Bool

    public init(
        id: String = UUID().uuidString.lowercased(),
        role: SignalPathStageRole = .ddc,
        name: String,
        connection: String? = nil,
        details: String = "",
        placement: SignalPathStagePlacement? = nil,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.role = role
        self.name = name
        self.connection = connection ?? role.defaultConnection
        self.details = details
        self.placement = placement ?? role.defaultPlacement
        self.isEnabled = isEnabled
    }

    enum CodingKeys: String, CodingKey {
        case id
        case role
        case name
        case connection
        case details
        case placement
        case enabled
        case isEnabled = "is_enabled"
        case isEnabledCamel = "isEnabled"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = container.decodeFlexibleStringIfPresent(forKey: .id) ?? UUID().uuidString.lowercased()
        let rawRole = (try? container.decodeIfPresent(String.self, forKey: .role)) ?? "custom"
        let resolvedRole = SignalPathStageRole(rawValue: rawRole) ?? .custom
        self.role = resolvedRole
        self.name = (try? container.decodeIfPresent(String.self, forKey: .name)) ?? ""
        self.connection = (try? container.decodeIfPresent(String.self, forKey: .connection)) ?? resolvedRole.defaultConnection
        self.details = (try? container.decodeIfPresent(String.self, forKey: .details)) ?? ""
        let rawPlace = (try? container.decodeIfPresent(String.self, forKey: .placement)) ?? resolvedRole.defaultPlacement.rawValue
        self.placement = SignalPathStagePlacement(rawValue: rawPlace) ?? resolvedRole.defaultPlacement
        self.isEnabled = container.decodeFlexibleBoolIfPresent(forKey: .enabled)
            ?? container.decodeFlexibleBoolIfPresent(forKey: .isEnabled)
            ?? container.decodeFlexibleBoolIfPresent(forKey: .isEnabledCamel)
            ?? true
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(role.rawValue, forKey: .role)
        try container.encode(name, forKey: .name)
        try container.encode(connection, forKey: .connection)
        try container.encode(details, forKey: .details)
        try container.encode(placement.rawValue, forKey: .placement)
        try container.encode(isEnabled, forKey: .enabled)
    }

    public func toAnyCodable() -> AnyCodable {
        .dictionary([
            "id": .string(id),
            "role": .string(role.rawValue),
            "name": .string(name),
            "connection": .string(connection),
            "details": .string(details),
            "placement": .string(placement.rawValue),
            "enabled": .bool(isEnabled)
        ])
    }
}

/// Role of the external TCP-controlled hardware attenuator (`SignalPathTopologyStore.SignalPathControlledAmpRole`).
public enum SignalPathControlledAmpRole: String, Codable, Sendable, CaseIterable, Identifiable {
    case integratedAmp = "integrated_amp"
    case preamp = "preamp"
    case avProcessor = "av_processor"
    case headphoneAmp = "headphone_amp"
    case powerAmp = "power_amp"

    public var id: String { rawValue }

    public var badgeLabel: String {
        switch self {
        case .preamp:
            return AMRLocalization.string("signal.amp_role.preamp", en: "PREAMPLIFIER", ru: "ПРЕДУСИЛИТЕЛЬ")
        case .avProcessor:
            return AMRLocalization.string("signal.amp_role.av_processor", en: "AV PROCESSOR", ru: "AV-ПРОЦЕССОР")
        case .headphoneAmp:
            return AMRLocalization.string("signal.amp_role.headphone_amp", en: "HEADPHONE AMPLIFIER", ru: "УСИЛИТЕЛЬ НАУШНИКОВ")
        case .powerAmp:
            return AMRLocalization.string("signal.amp_role.power_amp", en: "POWER AMPLIFIER", ru: "УСИЛИТЕЛЬ МОЩНОСТИ")
        case .integratedAmp:
            return AMRLocalization.string("signal.node.amp", en: "AMPLIFIER", ru: "УСИЛИТЕЛЬ")
        }
    }

    public var localizedTitle: String {
        switch self {
        case .integratedAmp:
            return AMRLocalization.string("topo.role.integrated_amp", en: "Integrated Amplifier", ru: "Интегральный усилитель")
        case .preamp:
            return AMRLocalization.string("topo.role.preamp", en: "Preamplifier", ru: "Предусилитель")
        case .avProcessor:
            return AMRLocalization.string("topo.role.av_processor", en: "AV Processor", ru: "AV-процессор")
        case .headphoneAmp:
            return AMRLocalization.string("topo.role.headphone_amp", en: "Headphone Amplifier", ru: "Усилитель для наушников")
        case .powerAmp:
            return AMRLocalization.string("topo.role.power_amp", en: "Power Amplifier", ru: "Усилитель мощности")
        }
    }
}

public struct SignalPathTopologyConfig: Codable, Sendable, Equatable {
    public static let maxCustomNodes = 16

    public var deviceUid: String
    public var deviceName: String
    public var nodes: [SignalPathCustomNode]
    public var dacNameOverride: String
    public var dacConnectionLabel: String
    public var ampRole: SignalPathControlledAmpRole
    public var ampNameOverride: String
    public var ampConnectionLabel: String
    public var updatedAt: TimeInterval

    public init(
        deviceUid: String = "",
        deviceName: String = "",
        nodes: [SignalPathCustomNode] = [],
        dacNameOverride: String = "",
        dacConnectionLabel: String = "",
        ampRole: SignalPathControlledAmpRole = .integratedAmp,
        ampNameOverride: String = "",
        ampConnectionLabel: String = "",
        updatedAt: TimeInterval = 0
    ) {
        self.deviceUid = deviceUid
        self.deviceName = deviceName
        self.nodes = Array(nodes.prefix(Self.maxCustomNodes))
        self.dacNameOverride = dacNameOverride
        self.dacConnectionLabel = dacConnectionLabel
        self.ampRole = ampRole
        self.ampNameOverride = ampNameOverride
        self.ampConnectionLabel = ampConnectionLabel
        self.updatedAt = updatedAt
    }

    enum CodingKeys: String, CodingKey {
        case deviceUid = "device_uid"
        case deviceUidCamel = "deviceUid"
        case deviceName = "device_name"
        case deviceNameCamel = "deviceName"
        case nodes
        case dacNameOverride = "dac_name_override"
        case dacNameOverrideCamel = "dacNameOverride"
        case dacConnectionLabel = "dac_connection_label"
        case dacConnectionLabelCamel = "dacConnectionLabel"
        case ampRole = "amp_role"
        case ampRoleCamel = "ampRole"
        case ampNameOverride = "amp_name_override"
        case ampNameOverrideCamel = "ampNameOverride"
        case ampConnectionLabel = "amp_connection_label"
        case ampConnectionLabelCamel = "ampConnectionLabel"
        case updatedAt = "updated_at"
        case updatedAtCamel = "updatedAt"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.deviceUid = (try? container.decodeIfPresent(String.self, forKey: .deviceUid))
            ?? (try? container.decodeIfPresent(String.self, forKey: .deviceUidCamel))
            ?? ""
        self.deviceName = (try? container.decodeIfPresent(String.self, forKey: .deviceName))
            ?? (try? container.decodeIfPresent(String.self, forKey: .deviceNameCamel))
            ?? ""
        let decodedNodes = (try? container.decodeIfPresent([SignalPathCustomNode].self, forKey: .nodes)) ?? []
        self.nodes = Array(decodedNodes.prefix(Self.maxCustomNodes))
        self.dacNameOverride = (try? container.decodeIfPresent(String.self, forKey: .dacNameOverride))
            ?? (try? container.decodeIfPresent(String.self, forKey: .dacNameOverrideCamel))
            ?? ""
        self.dacConnectionLabel = (try? container.decodeIfPresent(String.self, forKey: .dacConnectionLabel))
            ?? (try? container.decodeIfPresent(String.self, forKey: .dacConnectionLabelCamel))
            ?? ""
        let rawAmpRole = ((try? container.decodeIfPresent(String.self, forKey: .ampRole))
            ?? (try? container.decodeIfPresent(String.self, forKey: .ampRoleCamel))
            ?? "integrated_amp")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        self.ampRole = SignalPathControlledAmpRole(rawValue: rawAmpRole) ?? .integratedAmp
        self.ampNameOverride = (try? container.decodeIfPresent(String.self, forKey: .ampNameOverride))
            ?? (try? container.decodeIfPresent(String.self, forKey: .ampNameOverrideCamel))
            ?? ""
        self.ampConnectionLabel = (try? container.decodeIfPresent(String.self, forKey: .ampConnectionLabel))
            ?? (try? container.decodeIfPresent(String.self, forKey: .ampConnectionLabelCamel))
            ?? ""
        self.updatedAt = container.decodeFlexibleDoubleIfPresent(forKey: .updatedAt)
            ?? container.decodeFlexibleDoubleIfPresent(forKey: .updatedAtCamel)
            ?? 0
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if !deviceUid.isEmpty {
            try container.encode(deviceUid, forKey: .deviceUid)
        }
        if !deviceName.isEmpty {
            try container.encode(deviceName, forKey: .deviceName)
        }
        try container.encode(nodes, forKey: .nodes)
        try container.encode(dacNameOverride, forKey: .dacNameOverride)
        try container.encode(dacConnectionLabel, forKey: .dacConnectionLabel)
        try container.encode(ampRole.rawValue, forKey: .ampRole)
        try container.encode(ampNameOverride, forKey: .ampNameOverride)
        try container.encode(ampConnectionLabel, forKey: .ampConnectionLabel)
        try container.encode(updatedAt, forKey: .updatedAt)
    }

    public func enabledNodes(for placement: SignalPathStagePlacement) -> [SignalPathCustomNode] {
        nodes.filter { $0.isEnabled && $0.placement == placement }
    }

    public func toParamsDictionary() -> [String: AnyCodable] {
        [
            "nodes": .array(nodes.prefix(Self.maxCustomNodes).map { $0.toAnyCodable() }),
            "dac_name_override": .string(dacNameOverride),
            "dac_connection_label": .string(dacConnectionLabel),
            "amp_role": .string(ampRole.rawValue),
            "amp_name_override": .string(ampNameOverride),
            "amp_connection_label": .string(ampConnectionLabel)
        ]
    }
}
