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

    public var isDLNA: Bool {
        type == "dlna"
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
        maxDSDRate: Int? = nil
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
    }

    enum CodingKeys: String, CodingKey {
        case id
        case uid
        case name
        case icon
        case currentSampleRate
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
        case supportsDSDDoP
        case maxDSDRate
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = container.decodeFlexibleIntIfPresent(forKey: .id) ?? 0
        self.uid = try container.decodeIfPresent(String.self, forKey: .uid) ?? String(self.id)
        self.name = try container.decode(String.self, forKey: .name)
        self.icon = try container.decodeIfPresent(String.self, forKey: .icon)
        self.currentSampleRate = try container.decodeIfPresent(Double.self, forKey: .currentSampleRate)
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
        self.supportsNOS = try container.decodeIfPresent(Bool.self, forKey: .supportsNOS) ?? false
        self.supportsDSDDoP = try container.decodeIfPresent(Bool.self, forKey: .supportsDSDDoP) ?? false
        self.maxDSDRate = try container.decodeIfPresent(Int.self, forKey: .maxDSDRate)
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

/// WLED DDP reactive LED controller settings.
public struct WLEDSettings: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var ip: String
    public var udpPort: Int
    public var mode: String
    public var ledCount: Int
    public var brightness: Int
    public var defaultTVMode: String?
    public var idleAutoOffSeconds: Int
    public var idleSleeping: Bool

    public init(
        enabled: Bool = false,
        ip: String = "",
        udpPort: Int = 4048,
        mode: String = "vu",
        ledCount: Int = 60,
        brightness: Int = 180,
        defaultTVMode: String? = nil,
        idleAutoOffSeconds: Int = 300,
        idleSleeping: Bool = false
    ) {
        self.enabled = enabled
        self.ip = ip
        self.udpPort = udpPort
        self.mode = mode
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
        self.udpPort = container.decodeFlexibleIntIfPresent(forKey: .udpPort) ?? 4048
        self.mode = container.decodeFlexibleStringIfPresent(forKey: .mode) ?? "vu"
        self.ledCount = container.decodeFlexibleIntIfPresent(forKey: .ledCount) ?? 60
        self.brightness = container.decodeByteLevelIfPresent(forKey: .brightness) ?? 180
        self.defaultTVMode = container.decodeFlexibleStringIfPresent(forKey: .defaultTVMode)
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

    public init(key: String, id: String, name: String, artist: String) {
        self.key = key
        self.id = id
        self.name = name
        self.artist = artist
    }
}

/// StandBy / TV mode showcase configuration (`get_tv_library_config` / `set_tv_library_config`).
public struct TVLibraryConfiguration: Codable, Sendable, Equatable {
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
        albumsMode: String = "all",
        selectedAlbums: [TVLibraryAlbumSelection] = []
    ) {
        self.showMyStation = showMyStation
        self.showDiscoveryStation = showDiscoveryStation
        self.showFavoritesMix = showFavoritesMix
        self.showHeavyRotation = showHeavyRotation
        self.playlistsMode = playlistsMode
        self.selectedPlaylistNames = selectedPlaylistNames
        self.albumsMode = albumsMode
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
        self.albumsMode = try container.decodeIfPresent(String.self, forKey: .albumsMode) ?? "all"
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
