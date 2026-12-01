import Foundation

/// A rendered digital booklet page returned by `get_digital_booklet` or `/api/booklet/info`.
public struct BookletPageInfo: Codable, Sendable, Equatable, Identifiable {
    public var id: Int { pageNumber }

    public var pageNumber: Int
    public var title: String?
    public var imageURL: String?
    public var width: Int?
    public var height: Int?
    public var caption: String?

    public init(
        pageNumber: Int,
        title: String? = nil,
        imageURL: String? = nil,
        width: Int? = nil,
        height: Int? = nil,
        caption: String? = nil
    ) {
        self.pageNumber = pageNumber
        self.title = title
        self.imageURL = imageURL
        self.width = width
        self.height = height
        self.caption = caption
    }

    enum CodingKeys: String, CodingKey {
        case pageNumber = "page_number"
        case pageIndex = "page_index"
        case index
        case title
        case imageURL = "image_url"
        case width
        case height
        case caption
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let num = container.decodeFlexibleIntIfPresent(forKey: .pageNumber)
        let idx = container.decodeFlexibleIntIfPresent(forKey: .index)
        let pIdx = container.decodeFlexibleIntIfPresent(forKey: .pageIndex).map { $0 + 1 }
        self.pageNumber = num ?? idx ?? pIdx ?? 1
        self.title = try container.decodeIfPresent(String.self, forKey: .title)
        self.imageURL = try container.decodeIfPresent(String.self, forKey: .imageURL)
        self.width = container.decodeFlexibleIntIfPresent(forKey: .width)
        self.height = container.decodeFlexibleIntIfPresent(forKey: .height)
        self.caption = try container.decodeIfPresent(String.self, forKey: .caption)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(pageNumber, forKey: .pageNumber)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(imageURL, forKey: .imageURL)
        try container.encodeIfPresent(width, forKey: .width)
        try container.encodeIfPresent(height, forKey: .height)
        try container.encodeIfPresent(caption, forKey: .caption)
    }
}

/// Liner credit metadata for an individual track inside an album booklet.
public struct BookletTrackCreditInfo: Codable, Sendable, Equatable, Identifiable {
    public var id: String {
        "\(trackNumber ?? 0)-\(title)"
    }

    public var trackNumber: Int?
    public var title: String
    public var composers: [String]
    public var producers: [String]
    public var performers: [String]
    public var vocals: [String]
    public var instruments: [String]
    public var samples: [String]
    public var engineers: [String]
    public var studios: [String]
    public var isrc: String?
    public var audioBadge: String?
    public var durationLabel: String?
    public var note: String?

    public init(
        trackNumber: Int? = nil,
        title: String,
        composers: [String] = [],
        producers: [String] = [],
        performers: [String] = [],
        vocals: [String] = [],
        instruments: [String] = [],
        samples: [String] = [],
        engineers: [String] = [],
        studios: [String] = [],
        isrc: String? = nil,
        audioBadge: String? = nil,
        durationLabel: String? = nil,
        note: String? = nil
    ) {
        self.trackNumber = trackNumber
        self.title = title
        self.composers = composers
        self.producers = producers
        self.performers = performers
        self.vocals = vocals
        self.instruments = instruments
        self.samples = samples
        self.engineers = engineers
        self.studios = studios
        self.isrc = isrc
        self.audioBadge = audioBadge
        self.durationLabel = durationLabel
        self.note = note
    }

    enum CodingKeys: String, CodingKey {
        case trackNumber = "track_number"
        case number
        case title
        case artist
        case composers
        case composer
        case producers
        case performers
        case vocals
        case instruments
        case samples
        case engineers
        case studios
        case isrc
        case audioBadge = "audio_badge"
        case durationLabel = "duration_label"
        case durationSeconds = "duration_seconds"
        case note
        case commentary
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.trackNumber = container.decodeFlexibleIntIfPresent(forKey: .trackNumber)
            ?? container.decodeFlexibleIntIfPresent(forKey: .number)
        self.title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""

        let decodedComposers = try container.decodeIfPresent([String].self, forKey: .composers) ?? []
        if !decodedComposers.isEmpty {
            self.composers = decodedComposers
        } else if let singleComposer = try container.decodeIfPresent(String.self, forKey: .composer), !singleComposer.isEmpty {
            self.composers = [singleComposer]
        } else {
            self.composers = []
        }

        self.producers = try container.decodeIfPresent([String].self, forKey: .producers) ?? []
        let decodedVocals = try container.decodeIfPresent([String].self, forKey: .vocals) ?? []
        let decodedInstruments = try container.decodeIfPresent([String].self, forKey: .instruments) ?? []
        let decodedSamples = try container.decodeIfPresent([String].self, forKey: .samples) ?? []
        let decodedStudios = try container.decodeIfPresent([String].self, forKey: .studios) ?? []

        self.vocals = decodedVocals
        self.instruments = decodedInstruments
        self.samples = decodedSamples
        self.studios = decodedStudios

        let explicitPerformers = try container.decodeIfPresent([String].self, forKey: .performers) ?? []
        if !explicitPerformers.isEmpty {
            self.performers = explicitPerformers
        } else {
            let artist = try container.decodeIfPresent(String.self, forKey: .artist)
            let merged = ([artist].compactMap { $0 } + decodedVocals + decodedInstruments)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            self.performers = merged
        }

        let explicitEngineers = try container.decodeIfPresent([String].self, forKey: .engineers) ?? []
        self.engineers = !explicitEngineers.isEmpty ? explicitEngineers : decodedStudios

        let rawISRC = try container.decodeIfPresent(String.self, forKey: .isrc)?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.isrc = (rawISRC?.isEmpty == true) ? nil : rawISRC

        let rawBadge = try container.decodeIfPresent(String.self, forKey: .audioBadge)?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.audioBadge = (rawBadge?.isEmpty == true) ? nil : rawBadge

        if let explicitDuration = try container.decodeIfPresent(String.self, forKey: .durationLabel), !explicitDuration.isEmpty {
            self.durationLabel = explicitDuration
        } else if let seconds = container.decodeFlexibleDoubleIfPresent(forKey: .durationSeconds), seconds > 0 {
            let totalSec = Int(seconds.rounded())
            self.durationLabel = String(format: "%d:%02d", totalSec / 60, totalSec % 60)
        } else {
            self.durationLabel = nil
        }

        let rawNote = (try? container.decodeIfPresent(String.self, forKey: .note))
            ?? (try? container.decodeIfPresent(String.self, forKey: .commentary))
        self.note = (rawNote?.isEmpty == true) ? nil : rawNote
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(trackNumber, forKey: .trackNumber)
        try container.encode(title, forKey: .title)
        try container.encode(composers, forKey: .composers)
        try container.encode(producers, forKey: .producers)
        try container.encode(performers, forKey: .performers)
        try container.encode(vocals, forKey: .vocals)
        try container.encode(instruments, forKey: .instruments)
        try container.encode(samples, forKey: .samples)
        try container.encode(engineers, forKey: .engineers)
        try container.encode(studios, forKey: .studios)
        try container.encodeIfPresent(isrc, forKey: .isrc)
        try container.encodeIfPresent(audioBadge, forKey: .audioBadge)
        try container.encodeIfPresent(durationLabel, forKey: .durationLabel)
        try container.encodeIfPresent(note, forKey: .note)
    }
}

/// Editorial notes and label metadata accompanying an album booklet.
public struct BookletEditorialContent: Codable, Sendable, Equatable {
    public var headline: String?
    public var summary: String?
    public var linerNotes: String?
    public var recordLabel: String?
    public var releaseDate: String?
    public var copyright: String?
    public var genres: [String]
    public var isMasteredForItunes: Bool
    public var audioTraits: [String]
    public var creditsMarkdown: String?
    public var tracks: [BookletTrackCreditInfo]

    public init(
        headline: String? = nil,
        summary: String? = nil,
        linerNotes: String? = nil,
        recordLabel: String? = nil,
        releaseDate: String? = nil,
        copyright: String? = nil,
        genres: [String] = [],
        isMasteredForItunes: Bool = false,
        audioTraits: [String] = [],
        creditsMarkdown: String? = nil,
        tracks: [BookletTrackCreditInfo] = []
    ) {
        self.headline = headline
        self.summary = summary
        self.linerNotes = linerNotes
        self.recordLabel = recordLabel
        self.releaseDate = releaseDate
        self.copyright = copyright
        self.genres = genres
        self.isMasteredForItunes = isMasteredForItunes
        self.audioTraits = audioTraits
        self.creditsMarkdown = creditsMarkdown
        self.tracks = tracks
    }

    enum CodingKeys: String, CodingKey {
        case headline
        case summaryQuote = "summary_quote"
        case summary
        case linerNotes = "liner_notes"
        case editorialParagraphs = "editorial_paragraphs"
        case recordLabel = "record_label"
        case releaseDate = "release_date"
        case copyright
        case genres
        case genre
        case isMasteredForItunes = "is_mastered_for_itunes"
        case audioTraits = "audio_traits"
        case creditsMarkdown = "credits_markdown"
        case tracks
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawHeadline = (try? container.decodeIfPresent(String.self, forKey: .headline))
            ?? (try? container.decodeIfPresent(String.self, forKey: .summaryQuote))
        self.headline = (rawHeadline?.isEmpty == true) ? nil : rawHeadline

        let rawParagraphs = try container.decodeIfPresent([String].self, forKey: .editorialParagraphs) ?? []
        let rawSummary = try container.decodeIfPresent(String.self, forKey: .summary)
        self.summary = (rawSummary?.isEmpty == false) ? rawSummary : (rawParagraphs.isEmpty ? nil : rawParagraphs.joined(separator: "\n\n"))

        let rawLiner = try container.decodeIfPresent(String.self, forKey: .linerNotes)
        self.linerNotes = (rawLiner?.isEmpty == true) ? nil : rawLiner
        let rawLabel = try container.decodeIfPresent(String.self, forKey: .recordLabel)
        self.recordLabel = (rawLabel?.isEmpty == true) ? nil : rawLabel
        let rawDate = try container.decodeIfPresent(String.self, forKey: .releaseDate)
        self.releaseDate = (rawDate?.isEmpty == true) ? nil : rawDate
        let rawCopyright = try container.decodeIfPresent(String.self, forKey: .copyright)
        self.copyright = (rawCopyright?.isEmpty == true) ? nil : rawCopyright

        let explicitGenres = try container.decodeIfPresent([String].self, forKey: .genres) ?? []
        if !explicitGenres.isEmpty {
            self.genres = explicitGenres
        } else if let singleGenre = try container.decodeIfPresent(String.self, forKey: .genre), !singleGenre.isEmpty {
            self.genres = [singleGenre]
        } else {
            self.genres = []
        }

        self.isMasteredForItunes = container.decodeFlexibleBoolIfPresent(forKey: .isMasteredForItunes) ?? false
        self.audioTraits = try container.decodeIfPresent([String].self, forKey: .audioTraits) ?? []
        self.creditsMarkdown = try container.decodeIfPresent(String.self, forKey: .creditsMarkdown)
        self.tracks = try container.decodeIfPresent([BookletTrackCreditInfo].self, forKey: .tracks) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(headline, forKey: .headline)
        try container.encodeIfPresent(summary, forKey: .summary)
        try container.encodeIfPresent(linerNotes, forKey: .linerNotes)
        try container.encodeIfPresent(recordLabel, forKey: .recordLabel)
        try container.encodeIfPresent(releaseDate, forKey: .releaseDate)
        try container.encodeIfPresent(copyright, forKey: .copyright)
        try container.encode(genres, forKey: .genres)
        try container.encode(isMasteredForItunes, forKey: .isMasteredForItunes)
        try container.encode(audioTraits, forKey: .audioTraits)
        try container.encodeIfPresent(creditsMarkdown, forKey: .creditsMarkdown)
        try container.encode(tracks, forKey: .tracks)
    }
}

/// Complete digital booklet response returned by AMRMac.
public struct BookletInfo: Codable, Sendable, Equatable, Identifiable {
    public var id: String {
        let base = (albumId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !base.isEmpty {
            return base
        }
        let fallback = "\(albumName ?? "")|\(artistName ?? "")"
        return fallback == "|" ? "booklet" : fallback
    }

    public var albumId: String?
    public var albumName: String?
    public var artistName: String?
    public var hasBooklet: Bool
    public var isOriginalPDF: Bool
    public var source: String?
    public var pageCount: Int
    public var pages: [BookletPageInfo]
    public var pdfURL: String?
    public var editorial: BookletEditorialContent?
    public var trackCredits: [BookletTrackCreditInfo]
    public var error: String?

    public init(
        albumId: String? = nil,
        albumName: String? = nil,
        artistName: String? = nil,
        hasBooklet: Bool = false,
        isOriginalPDF: Bool = false,
        source: String? = nil,
        pageCount: Int = 0,
        pages: [BookletPageInfo] = [],
        pdfURL: String? = nil,
        editorial: BookletEditorialContent? = nil,
        trackCredits: [BookletTrackCreditInfo] = [],
        error: String? = nil
    ) {
        self.albumId = albumId
        self.albumName = albumName
        self.artistName = artistName
        self.hasBooklet = hasBooklet
        self.isOriginalPDF = isOriginalPDF
        self.source = source
        self.pageCount = pageCount
        self.pages = pages
        self.pdfURL = pdfURL
        self.editorial = editorial
        self.trackCredits = trackCredits
        self.error = error
    }

    public var hasPDFDocument: Bool {
        guard let pdfURL = pdfURL?.trimmingCharacters(in: .whitespacesAndNewlines) else { return false }
        return !pdfURL.isEmpty
    }

    public var hasEditorialContent: Bool {
        if !trackCredits.isEmpty { return true }
        guard let editorial else { return false }
        return editorial.headline != nil
            || editorial.summary != nil
            || editorial.linerNotes != nil
            || !editorial.tracks.isEmpty
    }

    public var isAvailable: Bool {
        guard hasBooklet else { return false }
        return (pageCount > 0 && !pages.isEmpty) || hasPDFDocument || hasEditorialContent
    }

    enum CodingKeys: String, CodingKey {
        case albumId = "album_id"
        case bookletId = "booklet_id"
        case albumName = "album_name"
        case album
        case artistName = "artist_name"
        case artist
        case hasBooklet = "has_booklet"
        case available
        case isOriginalPDF = "is_original_pdf"
        case source
        case pageCount = "page_count"
        case pages
        case pdfURL = "pdf_url"
        case editorial
        case trackCredits = "track_credits"
        case error
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.albumId = (try? container.decodeIfPresent(String.self, forKey: .albumId))
            ?? (try? container.decodeIfPresent(String.self, forKey: .bookletId))
        self.albumName = (try? container.decodeIfPresent(String.self, forKey: .albumName))
            ?? (try? container.decodeIfPresent(String.self, forKey: .album))
        self.artistName = (try? container.decodeIfPresent(String.self, forKey: .artistName))
            ?? (try? container.decodeIfPresent(String.self, forKey: .artist))
        let hasA = container.decodeFlexibleBoolIfPresent(forKey: .available)
        let hasB = container.decodeFlexibleBoolIfPresent(forKey: .hasBooklet)
        self.hasBooklet = hasA ?? hasB ?? false
        self.isOriginalPDF = container.decodeFlexibleBoolIfPresent(forKey: .isOriginalPDF) ?? false
        self.source = try container.decodeIfPresent(String.self, forKey: .source)
        self.pageCount = container.decodeFlexibleIntIfPresent(forKey: .pageCount) ?? 0
        self.pages = try container.decodeIfPresent([BookletPageInfo].self, forKey: .pages) ?? []
        self.pdfURL = try container.decodeIfPresent(String.self, forKey: .pdfURL)
        let decodedEditorial = try container.decodeIfPresent(BookletEditorialContent.self, forKey: .editorial)
        self.editorial = decodedEditorial
        let explicitCredits = try container.decodeIfPresent([BookletTrackCreditInfo].self, forKey: .trackCredits) ?? []
        self.trackCredits = explicitCredits.isEmpty ? (decodedEditorial?.tracks ?? []) : explicitCredits
        self.error = try container.decodeIfPresent(String.self, forKey: .error)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(albumId, forKey: .albumId)
        try container.encodeIfPresent(albumName, forKey: .albumName)
        try container.encodeIfPresent(artistName, forKey: .artistName)
        try container.encode(hasBooklet, forKey: .hasBooklet)
        try container.encode(isOriginalPDF, forKey: .isOriginalPDF)
        try container.encodeIfPresent(source, forKey: .source)
        try container.encode(pageCount, forKey: .pageCount)
        try container.encode(pages, forKey: .pages)
        try container.encodeIfPresent(pdfURL, forKey: .pdfURL)
        try container.encodeIfPresent(editorial, forKey: .editorial)
        try container.encode(trackCredits, forKey: .trackCredits)
        try container.encodeIfPresent(error, forKey: .error)
    }
}
