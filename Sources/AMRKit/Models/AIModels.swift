import Foundation

/// Suggested or user-pinned AI Curator prompt chip.
public struct AIPromptItem: Codable, Sendable, Equatable, Identifiable {
    public var id: String { prompt }

    public var label: String
    public var prompt: String
    public var labelRU: String?
    public var promptRU: String?
    public var labelEN: String?
    public var promptEN: String?
    public var isPinned: Bool

    public init(
        label: String,
        prompt: String,
        labelRU: String? = nil,
        promptRU: String? = nil,
        labelEN: String? = nil,
        promptEN: String? = nil,
        isPinned: Bool = false
    ) {
        self.label = label
        self.prompt = prompt
        self.labelRU = labelRU
        self.promptRU = promptRU
        self.labelEN = labelEN
        self.promptEN = promptEN
        self.isPinned = isPinned
    }

    public func localizedLabel(languageCode: String) -> String {
        if languageCode == "ru" {
            return labelRU ?? label
        }
        return labelEN ?? label
    }

    public func localizedPrompt(languageCode: String) -> String {
        if languageCode == "ru" {
            return promptRU ?? prompt
        }
        return promptEN ?? prompt
    }

    enum CodingKeys: String, CodingKey {
        case label
        case prompt
        case labelRU = "label_ru"
        case promptRU = "prompt_ru"
        case labelEN = "label_en"
        case promptEN = "prompt_en"
        case isPinned = "pinned"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.label = try container.decodeIfPresent(String.self, forKey: .label) ?? ""
        self.prompt = try container.decodeIfPresent(String.self, forKey: .prompt) ?? self.label
        self.labelRU = try container.decodeIfPresent(String.self, forKey: .labelRU)
        self.promptRU = try container.decodeIfPresent(String.self, forKey: .promptRU)
        self.labelEN = try container.decodeIfPresent(String.self, forKey: .labelEN)
        self.promptEN = try container.decodeIfPresent(String.self, forKey: .promptEN)

        if let boolValue = try? container.decodeIfPresent(Bool.self, forKey: .isPinned) {
            self.isPinned = boolValue
        } else if let strValue = try? container.decodeIfPresent(String.self, forKey: .isPinned) {
            self.isPinned = (strValue == "true" || strValue == "1")
        } else {
            self.isPinned = false
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(label, forKey: .label)
        try container.encode(prompt, forKey: .prompt)
        try container.encodeIfPresent(labelRU, forKey: .labelRU)
        try container.encodeIfPresent(promptRU, forKey: .promptRU)
        try container.encodeIfPresent(labelEN, forKey: .labelEN)
        try container.encodeIfPresent(promptEN, forKey: .promptEN)
        try container.encode(isPinned, forKey: .isPinned)
    }
}

/// Server configuration and prompt library for AI Curator (`get_ai_curator_settings` / `toggle_ai_pin_prompt`).
public struct AICuratorSettings: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var isAppleSilicon: Bool
    public var engine: String?
    public var suggestions: [AIPromptItem]
    public var pinned: [AIPromptItem]
    public var toggledPrompt: String?
    public var isPinned: Bool?

    public init(
        enabled: Bool = false,
        isAppleSilicon: Bool = false,
        engine: String? = nil,
        suggestions: [AIPromptItem] = [],
        pinned: [AIPromptItem] = [],
        toggledPrompt: String? = nil,
        isPinned: Bool? = nil
    ) {
        self.enabled = enabled
        self.isAppleSilicon = isAppleSilicon
        self.engine = engine
        self.suggestions = suggestions
        self.pinned = pinned
        self.toggledPrompt = toggledPrompt
        self.isPinned = isPinned
    }

    enum CodingKeys: String, CodingKey {
        case enabled
        case isEnabled = "is_enabled"
        case isAppleSilicon = "is_apple_silicon"
        case engine
        case suggestions
        case pinned
        case toggledPrompt = "toggled_prompt"
        case isPinned = "is_pinned"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let enA = try container.decodeIfPresent(Bool.self, forKey: .enabled)
        let enB = try container.decodeIfPresent(Bool.self, forKey: .isEnabled)
        self.enabled = enA ?? enB ?? false
        self.isAppleSilicon = try container.decodeIfPresent(Bool.self, forKey: .isAppleSilicon) ?? false
        self.engine = try container.decodeIfPresent(String.self, forKey: .engine)
        self.suggestions = try container.decodeIfPresent([AIPromptItem].self, forKey: .suggestions) ?? []
        self.pinned = try container.decodeIfPresent([AIPromptItem].self, forKey: .pinned) ?? []
        self.toggledPrompt = try container.decodeIfPresent(String.self, forKey: .toggledPrompt)
        self.isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(enabled, forKey: .enabled)
        try container.encode(isAppleSilicon, forKey: .isAppleSilicon)
        try container.encodeIfPresent(engine, forKey: .engine)
        try container.encode(suggestions, forKey: .suggestions)
        try container.encode(pinned, forKey: .pinned)
        try container.encodeIfPresent(toggledPrompt, forKey: .toggledPrompt)
        try container.encodeIfPresent(isPinned, forKey: .isPinned)
    }
}

/// Generated mix / session from `ai_curate` or `ai_curate_from_track`.
public struct AICurateResult: Codable, Sendable, Equatable {
    public var status: String?
    public var message: String?
    public var prompt: String
    public var title: String
    public var subtitle: String
    public var tags: [String]
    public var engine: String?
    public var seedQueries: [String]
    public var confidence: Double
    public var songs: [TrackInfo]
    public var albums: [AlbumInfo]
    public var requestId: Int?
    public var autoPlay: Bool

    public init(
        status: String? = nil,
        message: String? = nil,
        prompt: String,
        title: String,
        subtitle: String = "",
        tags: [String] = [],
        engine: String? = nil,
        seedQueries: [String] = [],
        confidence: Double = 0,
        songs: [TrackInfo] = [],
        albums: [AlbumInfo] = [],
        requestId: Int? = nil,
        autoPlay: Bool = false
    ) {
        self.status = status
        self.message = message
        self.prompt = prompt
        self.title = title
        self.subtitle = subtitle
        self.tags = tags
        self.engine = engine
        self.seedQueries = seedQueries
        self.confidence = confidence
        self.songs = songs
        self.albums = albums
        self.requestId = requestId
        self.autoPlay = autoPlay
    }

    enum CodingKeys: String, CodingKey {
        case status
        case message
        case prompt
        case title
        case subtitle
        case tags
        case engine
        case seedQueries = "seed_queries"
        case confidence
        case songs
        case albums
        case requestId = "request_id"
        case autoPlay = "auto_play"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.status = try container.decodeIfPresent(String.self, forKey: .status)
        self.message = try container.decodeIfPresent(String.self, forKey: .message)
        self.prompt = try container.decodeIfPresent(String.self, forKey: .prompt) ?? ""
        self.title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        self.tags = try container.decodeIfPresent([String].self, forKey: .tags) ?? []
        self.engine = try container.decodeIfPresent(String.self, forKey: .engine)
        self.seedQueries = try container.decodeIfPresent([String].self, forKey: .seedQueries) ?? []
        self.confidence = try container.decodeIfPresent(Double.self, forKey: .confidence) ?? 0
        self.songs = try container.decodeIfPresent([TrackInfo].self, forKey: .songs) ?? []
        self.albums = try container.decodeIfPresent([AlbumInfo].self, forKey: .albums) ?? []
        self.requestId = try container.decodeIfPresent(Int.self, forKey: .requestId)
        self.autoPlay = try container.decodeIfPresent(Bool.self, forKey: .autoPlay) ?? false
    }
}

/// Generated musical transition path returned by `build_sonic_bridge`.
public struct SonicBridgeResult: Codable, Sendable, Equatable {
    public var status: String?
    public var message: String?
    public var mode: String?
    public var fromQuery: String
    public var toQuery: String
    public var fromLabel: String?
    public var toLabel: String?
    public var title: String
    public var subtitle: String
    public var tags: [String]
    public var engine: String?
    public var seedQueries: [String]
    public var stepCount: Int
    public var cosineDistance: Double
    public var songs: [TrackInfo]
    public var albums: [AlbumInfo]
    public var requestId: Int?
    public var autoPlay: Bool

    public init(
        status: String? = nil,
        message: String? = nil,
        mode: String? = nil,
        fromQuery: String,
        toQuery: String,
        fromLabel: String? = nil,
        toLabel: String? = nil,
        title: String,
        subtitle: String = "",
        tags: [String] = [],
        engine: String? = nil,
        seedQueries: [String] = [],
        stepCount: Int = 0,
        cosineDistance: Double = 0,
        songs: [TrackInfo] = [],
        albums: [AlbumInfo] = [],
        requestId: Int? = nil,
        autoPlay: Bool = false
    ) {
        self.status = status
        self.message = message
        self.mode = mode
        self.fromQuery = fromQuery
        self.toQuery = toQuery
        self.fromLabel = fromLabel
        self.toLabel = toLabel
        self.title = title
        self.subtitle = subtitle
        self.tags = tags
        self.engine = engine
        self.seedQueries = seedQueries
        self.stepCount = stepCount
        self.cosineDistance = cosineDistance
        self.songs = songs
        self.albums = albums
        self.requestId = requestId
        self.autoPlay = autoPlay
    }

    enum CodingKeys: String, CodingKey {
        case status
        case message
        case mode
        case fromQuery = "from_query"
        case toQuery = "to_query"
        case fromLabel = "from_label"
        case toLabel = "to_label"
        case title
        case subtitle
        case tags
        case engine
        case seedQueries = "seed_queries"
        case stepCount = "step_count"
        case cosineDistance = "cosine_distance"
        case songs
        case albums
        case requestId = "request_id"
        case autoPlay = "auto_play"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.status = try container.decodeIfPresent(String.self, forKey: .status)
        self.message = try container.decodeIfPresent(String.self, forKey: .message)
        self.mode = try container.decodeIfPresent(String.self, forKey: .mode)
        self.fromQuery = try container.decodeIfPresent(String.self, forKey: .fromQuery) ?? ""
        self.toQuery = try container.decodeIfPresent(String.self, forKey: .toQuery) ?? ""
        self.fromLabel = try container.decodeIfPresent(String.self, forKey: .fromLabel)
        self.toLabel = try container.decodeIfPresent(String.self, forKey: .toLabel)
        self.title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        self.subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        self.tags = try container.decodeIfPresent([String].self, forKey: .tags) ?? []
        self.engine = try container.decodeIfPresent(String.self, forKey: .engine)
        self.seedQueries = try container.decodeIfPresent([String].self, forKey: .seedQueries) ?? []
        self.stepCount = try container.decodeIfPresent(Int.self, forKey: .stepCount) ?? 0
        self.cosineDistance = try container.decodeIfPresent(Double.self, forKey: .cosineDistance) ?? 0
        self.songs = try container.decodeIfPresent([TrackInfo].self, forKey: .songs) ?? []
        self.albums = try container.decodeIfPresent([AlbumInfo].self, forKey: .albums) ?? []
        self.requestId = try container.decodeIfPresent(Int.self, forKey: .requestId)
        self.autoPlay = try container.decodeIfPresent(Bool.self, forKey: .autoPlay) ?? false
    }
}

/// RGB zones extracted by AMRMac from current track artwork (`get_artwork_palette` / `ambient_rgb`).
public struct ArtworkPalette: Codable, Sendable, Equatable {
    public var ambientRGB: [[Int]]
    public var wledZones: [[Int]]

    public init(ambientRGB: [[Int]] = [], wledZones: [[Int]] = []) {
        self.ambientRGB = ambientRGB
        self.wledZones = wledZones
    }

    enum CodingKeys: String, CodingKey {
        case ambientRGB = "ambient_rgb"
        case wledZones = "wled_zones"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.ambientRGB = try container.decodeIfPresent([[Int]].self, forKey: .ambientRGB) ?? []
        self.wledZones = try container.decodeIfPresent([[Int]].self, forKey: .wledZones) ?? []
    }
}
