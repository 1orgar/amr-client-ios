import AMRKit
import SwiftUI

/// Procedural vector animated plaques matching PWA `getAnimatedPlaqueHtml` (`20-trends-and-animated-plaques.js`
/// and `09-plaques-tiles-and-top-bar.css`) in a proportional `500×500` coordinate space.
public enum AMRAnimatedPlaqueVariant: Equatable, Sendable {
    case discoveryStation
    case personalStation
    case favoritesMix
    case heavyRotationMix
    case newMusicMix
    case chillMix
    case getUpMix
    case friendsMix
    case artistStation
    case genreStation(GenreTheme)

    public enum GenreTheme: Equatable, Sendable {
        case electronic
        case appleMusic1
        case hits
        case country
        case pop
        case deepHouse
        case rock
        case defaultRadio
    }
}

public struct AMRAnimatedPlaqueSpec: Equatable, Sendable {
    public let variant: AMRAnimatedPlaqueVariant
    public let primaryTitle: String
    public let categorySubtitle: String

    public static func match(
        title: String,
        subtitle: String = "",
        tag: String = "",
        id: String = "",
        url: String = "",
        artwork: String = "",
        itemType: String = ""
    ) -> AMRAnimatedPlaqueSpec? {
        let lowerItemType = itemType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lowerItemType == "album" || lowerItemType == "song" || lowerItemType == "track" {
            return nil
        }

        let lowerTitle = title.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lowerSub = subtitle.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lowerTag = tag.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lowerId = id.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lowerURL = url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let lowerArt = artwork.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let isHTTPArt = lowerArt.hasPrefix("http://") || lowerArt.hasPrefix("https://")

        // 1. Discovery Station
        let isExcludedFromDiscovery = lowerTitle.contains("country") || lowerTitle.contains("подобные") || lowerTitle.contains("similar")
        if !isExcludedFromDiscovery && (
            lowerTitle.contains("станция открытий")
            || lowerTitle.contains("discovery station")
            || (lowerTitle.contains("в моем вкусе") && lowerSub.contains("станция открытий"))
            || lowerId == "station_discovery"
            || lowerId == "st-discovery"
            || lowerId.hasPrefix("ra.q-")
            || lowerArt.contains("coverdiscovery")
            || lowerArt.contains("stations/discovery")
        ) {
            let cleanTitle = AMRLocalization.string("plaque.discovery", en: "DISCOVERY STATION", ru: "СТАНЦИЯ ОТКРЫТИЙ")
            let catSub = AMRLocalization.string("plaque.sub.discovery", en: "DISCOVERY STATION", ru: "СТАНЦИЯ ОТКРЫТИЙ")
            return AMRAnimatedPlaqueSpec(variant: .discoveryStation, primaryTitle: cleanTitle, categorySubtitle: catSub)
        }

        // 2. Personal Station
        if !lowerTitle.contains("hits") && (
            lowerTitle.contains("моя станция")
            || lowerTitle.contains("my station")
            || lowerId == "station_personal"
            || lowerId == "st-personal"
            || lowerId.hasPrefix("ra.u-")
            || lowerURL.contains("my-station")
            || lowerArt.contains("coverpersonal")
            || lowerArt.contains("stations/personal")
        ) {
            let cleanTitle = AMRLocalization.string("plaque.personal", en: "MY STATION", ru: "МОЯ СТАНЦИЯ")
            let catSub = AMRLocalization.string("plaque.sub.personal", en: "PERSONAL STATION", ru: "ПЕРСОНАЛЬНАЯ СТАНЦИЯ")
            return AMRAnimatedPlaqueSpec(variant: .personalStation, primaryTitle: cleanTitle, categorySubtitle: catSub)
        }

        // 3. Favorites Mix
        if lowerTitle.contains("в моем вкусе")
            || lowerTitle.contains("в моём вкусе")
            || lowerTitle.contains("favorites mix")
            || lowerTitle.contains("your essentials")
            || lowerTitle.contains("избранн")
            || lowerId == "favorites_mix" {
            let cleanTitle = AMRLocalization.string("plaque.favorites", en: "FAVORITES MIX", ru: "В МОЁМ ВКУСЕ")
            let catSub = AMRLocalization.string("plaque.sub.favorites", en: "FAVORITES MIX", ru: "ПЕРСОНАЛЬНЫЙ МИКС")
            return AMRAnimatedPlaqueSpec(variant: .favoritesMix, primaryTitle: cleanTitle, categorySubtitle: catSub)
        }

        // 4. Heavy Rotation Mix
        if lowerTitle.contains("на повторе")
            || lowerTitle.contains("heavy rotation")
            || lowerId == "heavy_rotation_mix"
            || lowerArt.contains("coverheavyrotation") {
            let cleanTitle = AMRLocalization.string("plaque.heavy_rotation", en: "HEAVY ROTATION", ru: "НА ПОВТОРЕ")
            let catSub = AMRLocalization.string("plaque.sub.heavy_rotation", en: "HEAVY ROTATION MIX", ru: "ЧАСТО СЛУШАЕМОЕ")
            return AMRAnimatedPlaqueSpec(variant: .heavyRotationMix, primaryTitle: cleanTitle, categorySubtitle: catSub)
        }

        // 5. New Music Mix
        if lowerTitle.contains("новинки для вас")
            || lowerTitle.contains("new music mix")
            || lowerTitle.contains("микс новинок")
            || lowerId == "new_music_mix" {
            let cleanTitle = AMRLocalization.string("plaque.new_music", en: "NEW MUSIC MIX", ru: "НОВИНКИ ДЛЯ ВАС")
            let catSub = AMRLocalization.string("plaque.sub.new_music", en: "NEW MUSIC MIX", ru: "МИКС НОВИНОК")
            return AMRAnimatedPlaqueSpec(variant: .newMusicMix, primaryTitle: cleanTitle, categorySubtitle: catSub)
        }

        // 6. Chill Mix
        if lowerTitle.contains("чилл-микс")
            || lowerTitle.contains("chill mix")
            || lowerTitle.contains("чистый релакс")
            || lowerTitle.contains("pure chill")
            || lowerId == "chill_mix"
            || lowerArt.contains("coverchill") {
            let cleanTitle = AMRLocalization.string("plaque.chill", en: "CHILL MIX", ru: "ЧИЛЛ-МИКС")
            let catSub = AMRLocalization.string("plaque.sub.chill", en: "CHILL MIX", ru: "ДЛЯ ОТДЫХА")
            return AMRAnimatedPlaqueSpec(variant: .chillMix, primaryTitle: cleanTitle, categorySubtitle: catSub)
        }

        // 7. Get Up! Mix
        if lowerTitle.contains("драйв")
            || lowerTitle.contains("энерг")
            || lowerTitle.contains("get up")
            || lowerTitle.contains("pure workout")
            || lowerId == "get_up_mix" {
            let cleanTitle = AMRLocalization.string("plaque.get_up", en: "GET UP! MIX", ru: "ДРАЙВ-МИКС")
            let catSub = AMRLocalization.string("plaque.sub.get_up", en: "GET UP! MIX", ru: "ЗАРЯД ЭНЕРГИИ")
            return AMRAnimatedPlaqueSpec(variant: .getUpMix, primaryTitle: cleanTitle, categorySubtitle: catSub)
        }

        // 8. Friends Mix
        if lowerTitle.contains("друзей")
            || lowerTitle.contains("friends mix")
            || lowerId == "friends_mix" {
            let cleanTitle = AMRLocalization.string("plaque.friends", en: "FRIENDS MIX", ru: "МИКС ДРУЗЕЙ")
            let catSub = AMRLocalization.string("plaque.sub.friends", en: "FRIENDS MIX", ru: "СЛУШАЮТ ДРУЗЬЯ")
            return AMRAnimatedPlaqueSpec(variant: .friendsMix, primaryTitle: cleanTitle, categorySubtitle: catSub)
        }

        // 9. Artist Station (only when server didn't attach an HTTP artist photo)
        let combinedMeta = "\(lowerTitle) \(lowerSub) \(lowerTag)"
        if !isHTTPArt && (
            combinedMeta.contains("подобные артисты")
            || combinedMeta.contains("similar artists")
            || combinedMeta.contains("по артисту")
            || combinedMeta.contains("artist station")
        ) {
            let cleaned = title
                .replacingOccurrences(of: " и другие подобные артисты", with: "", options: .caseInsensitive)
                .replacingOccurrences(of: " & similar artists", with: "", options: .caseInsensitive)
                .uppercased()
            let fallbackTitle = cleaned.isEmpty ? AMRLocalization.string("plaque.artist_radio", en: "RADIO", ru: "РАДИО") : cleaned
            let catSub = AMRLocalization.string("plaque.sub.artist_station", en: "ARTIST STATION", ru: "РАДИО АРТИСТА")
            return AMRAnimatedPlaqueSpec(variant: .artistStation, primaryTitle: fallbackTitle, categorySubtitle: catSub)
        }

        // 10. Genre / Live Station Fallback (when station has no remote HTTP cover)
        let isStationType = itemType.lowercased().contains("station")
            || lowerId.hasPrefix("station_")
            || lowerId.hasPrefix("st-")
            || lowerArt.contains("/assets/stations/")
        if !isHTTPArt && isStationType {
            let theme: AMRAnimatedPlaqueVariant.GenreTheme
            let catSub: String
            if lowerTitle.contains("electronic") || lowerTitle.contains("dance") || lowerTitle.contains("электрон") {
                theme = .electronic
                catSub = AMRLocalization.string("plaque.sub.electronic", en: "CLUB & FESTIVAL BANGERS", ru: "ЭЛЕКТРОНИКА И КЛУБНЫЙ РИТМ")
            } else if lowerTitle.contains("apple music 1") {
                theme = .appleMusic1
                catSub = AMRLocalization.string("plaque.sub.am1", en: "LIVE GLOBAL RADIO", ru: "ПРЯМОЙ ЭФИР")
            } else if lowerTitle.contains("hits") || lowerTitle.contains("хит") {
                theme = .hits
                catSub = AMRLocalization.string("plaque.sub.hits", en: "ESSENTIAL HITS", ru: "ГЛАВНЫЕ ХИТЫ")
            } else if lowerTitle.contains("country") || lowerTitle.contains("кантри") {
                theme = .country
                catSub = AMRLocalization.string("plaque.sub.country", en: "MODERN COUNTRY", ru: "СОВРЕМЕННОЕ КАНТРИ")
            } else if lowerTitle.contains("pop") || lowerTitle.contains("поп") {
                theme = .pop
                catSub = AMRLocalization.string("plaque.sub.pop", en: "POP ANTHEMS", ru: "ПОП-ХИТЫ")
            } else if lowerTitle.contains("house") || lowerTitle.contains("хаус") {
                theme = .deepHouse
                catSub = AMRLocalization.string("plaque.sub.house", en: "DEEP ATMOSPHERIC GROOVE", ru: "ГЛУБОКИЙ АТМОСФЕРНЫЙ ГРУВ")
            } else if lowerTitle.contains("rock") || lowerTitle.contains("рок") {
                theme = .rock
                catSub = AMRLocalization.string("plaque.sub.rock", en: "ROCK LEGENDS", ru: "ЛЕГЕНДЫ РОКА")
            } else {
                theme = .defaultRadio
                catSub = AMRLocalization.string("plaque.sub.radio", en: "APPLE MUSIC RADIO", ru: "РАДИО APPLE MUSIC")
            }
            return AMRAnimatedPlaqueSpec(variant: .genreStation(theme), primaryTitle: title.uppercased(), categorySubtitle: catSub)
        }

        return nil
    }
}

/// Renders an `AMRAnimatedPlaqueSpec` if matched, or falls back cleanly to `ArtworkImageView`.
public struct PlaqueOrArtworkView: View {
    public let spec: AMRAnimatedPlaqueSpec?
    public let artworkPath: String?
    public var trackSignature: String? = nil
    public let transport: (any AMRTransportProtocol)?
    public var cornerRadius: CGFloat = 12
    public var fallbackSymbol: String = "music.note"
    public var showTypographyOnPlaque: Bool = true

    public init(
        spec: AMRAnimatedPlaqueSpec?,
        artworkPath: String?,
        trackSignature: String? = nil,
        transport: (any AMRTransportProtocol)?,
        cornerRadius: CGFloat = 12,
        fallbackSymbol: String = "music.note",
        showTypographyOnPlaque: Bool = true
    ) {
        self.spec = spec
        self.artworkPath = artworkPath
        self.trackSignature = trackSignature
        self.transport = transport
        self.cornerRadius = cornerRadius
        self.fallbackSymbol = fallbackSymbol
        self.showTypographyOnPlaque = showTypographyOnPlaque
    }

    public var body: some View {
        if let spec {
            AnimatedPlaqueView(
                spec: spec,
                cornerRadius: cornerRadius,
                showTypography: showTypographyOnPlaque
            )
        } else {
            ArtworkImageView(
                artworkPath: artworkPath,
                transport: transport,
                cornerRadius: cornerRadius,
                fallbackSymbol: fallbackSymbol,
                trackSignature: trackSignature
            )
        }
    }
}

public struct AnimatedPlaqueView: View {
    @Environment(\.amrIsTabVisible) private var isTabVisible
    @State private var isOnScreen = false
    public let spec: AMRAnimatedPlaqueSpec
    public var cornerRadius: CGFloat = 12
    public var showTypography: Bool = true

    public init(spec: AMRAnimatedPlaqueSpec, cornerRadius: CGFloat = 12, showTypography: Bool = true) {
        self.spec = spec
        self.cornerRadius = cornerRadius
        self.showTypography = showTypography
    }

    public var body: some View {
        GeometryReader { geo in
            let side = max(60, min(geo.size.width, geo.size.height))
            let scale = side / 500.0

            ZStack {
                TimelineView(.animation(minimumInterval: 1.0 / 15.0, paused: !isTabVisible || !isOnScreen)) { context in
                    let t = context.date.timeIntervalSinceReferenceDate
                    ZStack {
                        backgroundGradient(at: t)
                        ambientOrb(side: side, at: t)
                        vectorMotif(scale: scale, at: t)
                            .offset(y: showTypography ? -15 * scale : 0)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .drawingGroup()
                }

                if showTypography {
                    VStack(spacing: 0) {
                        Text(verbatim: "APPLE MUSIC")
                            .font(.system(size: max(6.5, 10.5 * scale), weight: .bold))
                            .tracking(1.5 * scale)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14 * scale)
                            .padding(.vertical, 5 * scale)
                            .background(Color.black.opacity(0.34), in: Capsule())
                            .padding(.top, 42 * scale)

                        Spacer(minLength: 4)

                        VStack(spacing: 4 * scale) {
                            Text(spec.primaryTitle)
                                .font(.system(size: max(9.5, 25 * scale), weight: .semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                                .minimumScaleFactor(0.68)
                                .padding(.horizontal, 26 * scale)

                            Text(spec.categorySubtitle)
                                .font(.system(size: max(6.5, 11.5 * scale), weight: .semibold))
                                .tracking(2.0 * scale)
                                .foregroundStyle(subtitleAccentColor)
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                                .padding(.horizontal, 22 * scale)
                        }
                        .padding(.bottom, 34 * scale)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(Color.white.opacity(0.10), lineWidth: 1)
        )
        .onAppear { isOnScreen = true }
        .onDisappear { isOnScreen = false }
    }

    // MARK: - Palette & Gradients

    private var gradientColors: [Color] {
        switch spec.variant {
        case .discoveryStation:
            return [Color(hex: 0x10042C), Color(hex: 0x3A0CA3), Color(hex: 0x7209B7), Color(hex: 0xF72585)]
        case .personalStation:
            return [Color(hex: 0x590016), Color(hex: 0xD41442), Color(hex: 0xFF2A54), Color(hex: 0xB5179E)]
        case .favoritesMix:
            return [Color(hex: 0x2B0538), Color(hex: 0x9B0068), Color(hex: 0xFF0A6C), Color(hex: 0xFF5E7E)]
        case .heavyRotationMix:
            return [Color(hex: 0xFF5E3A), Color(hex: 0xFF2A6D), Color(hex: 0x7B0046)]
        case .newMusicMix:
            return [Color(hex: 0x051937), Color(hex: 0x004D7A), Color(hex: 0x008793), Color(hex: 0x00BF72)]
        case .chillMix:
            return [Color(hex: 0x0B132B), Color(hex: 0x1C2541), Color(hex: 0x0077B6), Color(hex: 0x00B4D8)]
        case .getUpMix:
            return [Color(hex: 0xFF4E00), Color(hex: 0xFF9500), Color(hex: 0xFF0055)]
        case .friendsMix:
            return [Color(hex: 0x240046), Color(hex: 0x5A189A), Color(hex: 0x9D4EDD), Color(hex: 0xFF758F)]
        case .artistStation:
            return [Color(hex: 0x1B1035), Color(hex: 0x3B1C71), Color(hex: 0x7B2CBF), Color(hex: 0xC77DFF)]
        case .genreStation(let theme):
            switch theme {
            case .electronic: return [Color(hex: 0x041B15), Color(hex: 0x007F5F), Color(hex: 0x00B862), Color(hex: 0x70E000)]
            case .appleMusic1: return [Color(hex: 0x141416), Color(hex: 0x2C2C30), Color(hex: 0xFA233B)]
            case .hits: return [Color(hex: 0x800F2F), Color(hex: 0xC9184A), Color(hex: 0xFF4D6D), Color(hex: 0xFF8FA3)]
            case .country: return [Color(hex: 0x582F0E), Color(hex: 0xB66D0D), Color(hex: 0xF7971E), Color(hex: 0xFFD200)]
            case .pop: return [Color(hex: 0x7209B7), Color(hex: 0xB5179E), Color(hex: 0xF72585)]
            case .deepHouse: return [Color(hex: 0x10002B), Color(hex: 0x240046), Color(hex: 0x5A189A), Color(hex: 0x7B2CBF)]
            case .rock: return [Color(hex: 0x1B1B1E), Color(hex: 0x370617), Color(hex: 0x9D0208), Color(hex: 0xDC2F02)]
            case .defaultRadio: return [Color(hex: 0x06281E), Color(hex: 0x007F5F), Color(hex: 0x2B9348), Color(hex: 0x55A630)]
            }
        }
    }

    private var orbColor: Color {
        switch spec.variant {
        case .discoveryStation: return Color(hex: 0x00E5FF).opacity(0.45)
        case .personalStation: return Color(hex: 0xFF5E3A).opacity(0.50)
        case .favoritesMix: return Color(hex: 0xFF0A6C).opacity(0.55)
        case .heavyRotationMix: return Color(hex: 0xFFB450).opacity(0.45)
        case .newMusicMix: return Color(hex: 0x00F5D4).opacity(0.45)
        case .chillMix: return Color(hex: 0x90E0EF).opacity(0.45)
        case .getUpMix: return Color(hex: 0xFFE600).opacity(0.50)
        case .friendsMix: return Color(hex: 0xFF758F).opacity(0.45)
        case .artistStation: return Color(hex: 0xC77DFF).opacity(0.45)
        case .genreStation: return subtitleAccentColor.opacity(0.42)
        }
    }

    private var subtitleAccentColor: Color {
        switch spec.variant {
        case .discoveryStation: return Color(hex: 0x4CC9F0)
        case .personalStation: return Color.white.opacity(0.88)
        case .favoritesMix: return Color(hex: 0xFFB3C6)
        case .heavyRotationMix: return Color(hex: 0xFFD6A5)
        case .newMusicMix: return Color(hex: 0x80FFDB)
        case .chillMix: return Color(hex: 0x90E0EF)
        case .getUpMix: return Color(hex: 0xFFF3B0)
        case .friendsMix: return Color(hex: 0xFFCCD5)
        case .artistStation: return Color(hex: 0xE0AAFF)
        case .genreStation(let theme):
            switch theme {
            case .electronic: return Color(hex: 0x80FFDB)
            case .appleMusic1: return Color(hex: 0xFF6B8B)
            case .hits: return Color(hex: 0xFFCCD5)
            case .country: return Color(hex: 0xFFE6A7)
            case .pop: return Color(hex: 0xFFAFCC)
            case .deepHouse: return Color(hex: 0xC77DFF)
            case .rock: return Color(hex: 0xFFBA08)
            case .defaultRadio: return Color(hex: 0x80FFDB)
            }
        }
    }

    private func backgroundGradient(at t: TimeInterval) -> some View {
        let phase = (sin(t * (2.0 * .pi / 9.0)) + 1.0) * 0.5
        return LinearGradient(
            colors: gradientColors,
            startPoint: UnitPoint(x: 0.08 + 0.25 * phase, y: 0.05),
            endPoint: UnitPoint(x: 0.92 - 0.25 * phase, y: 0.95)
        )
    }

    private func ambientOrb(side: CGFloat, at t: TimeInterval) -> some View {
        let phase = (sin(t * (2.0 * .pi / 6.5)) + 1.0) * 0.5
        let dx = (-18.0 + 40.0 * phase) * (side / 500.0)
        let dy = (-14.0 + 30.0 * phase) * (side / 500.0)
        let orbScale = 1.0 + 0.22 * phase
        return RadialGradient(
            colors: [orbColor, .clear],
            center: .center,
            startRadius: 2,
            endRadius: side * 0.36
        )
        .frame(width: side * 0.68, height: side * 0.68)
        .scaleEffect(orbScale)
        .offset(x: dx, y: dy)
        .opacity(0.55 + 0.30 * phase)
    }

    // MARK: - 10 Vector Motifs

    @ViewBuilder
    private func vectorMotif(scale: CGFloat, at t: TimeInterval) -> some View {
        let spinSlow = Angle.degrees((t.truncatingRemainder(dividingBy: 22.0) / 22.0) * 360.0)
        let spinMed = Angle.degrees((t.truncatingRemainder(dividingBy: 13.0) / 13.0) * 360.0)
        let spinRev = Angle.degrees(-(t.truncatingRemainder(dividingBy: 17.0) / 17.0) * 360.0)
        let breathe = 0.95 + 0.11 * ((sin(t * (2.0 * .pi / 3.2)) + 1.0) * 0.5)
        let waveY = 0.78 + 0.38 * ((sin(t * (2.0 * .pi / 1.8)) + 1.0) * 0.5)
        let floatY = 6.0 * sin(t * (2.0 * .pi / 3.6)) * scale
        let dashPhase = -CGFloat((t.truncatingRemainder(dividingBy: 6.0) / 6.0) * 120.0 * scale)

        switch spec.variant {
        case .discoveryStation:
            ZStack {
                Ellipse()
                    .stroke(Color(hex: 0x48BFE3).opacity(0.65), style: StrokeStyle(lineWidth: 2.5 * scale, dash: [10 * scale, 12 * scale], dashPhase: dashPhase))
                    .frame(width: 316 * scale, height: 172 * scale)
                    .rotationEffect(.degrees(-28))

                Ellipse()
                    .stroke(Color(hex: 0x4CC9F0).opacity(0.75), lineWidth: 2.2 * scale)
                    .frame(width: 304 * scale, height: 148 * scale)
                    .rotationEffect(.degrees(24))

                PlaqueFourPointStar()
                    .fill(Color.white.opacity(0.52))
                    .frame(width: 190 * scale, height: 190 * scale)
                    .rotationEffect(.degrees(45) + spinSlow)

                PlaqueFourPointStar()
                    .fill(
                        LinearGradient(
                            colors: [Color(hex: 0x80FFDB), .white, Color(hex: 0xFF85A1)],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 242 * scale, height: 242 * scale)
                    .scaleEffect(breathe)
            }

        case .personalStation:
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.45), style: StrokeStyle(lineWidth: 2.4 * scale, dash: [28 * scale, 14 * scale, 12 * scale, 14 * scale]))
                    .frame(width: 308 * scale, height: 308 * scale)
                    .rotationEffect(spinSlow)

                Circle()
                    .stroke(Color.white.opacity(0.55), style: StrokeStyle(lineWidth: 2.4 * scale, dash: [36 * scale, 16 * scale, 14 * scale, 16 * scale]))
                    .frame(width: 252 * scale, height: 252 * scale)
                    .rotationEffect(spinRev)

                Circle()
                    .stroke(Color.white.opacity(0.65), style: StrokeStyle(lineWidth: 2.4 * scale, dash: [22 * scale, 12 * scale, 8 * scale, 12 * scale]))
                    .frame(width: 196 * scale, height: 196 * scale)
                    .rotationEffect(spinMed)

                Circle()
                    .stroke(Color.white.opacity(0.70), style: StrokeStyle(lineWidth: 2.2 * scale, dash: [18 * scale, 10 * scale]))
                    .frame(width: 140 * scale, height: 140 * scale)
                    .rotationEffect(spinRev)

                Circle()
                    .stroke(Color.white.opacity(0.50), lineWidth: 2.0 * scale)
                    .frame(width: 84 * scale, height: 84 * scale)
                    .scaleEffect(breathe)

                PlaqueECGWavePath()
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 8.5 * scale, lineCap: .round, lineJoin: .round))
                    .frame(width: 216 * scale, height: 126 * scale)
                    .scaleEffect(x: 1.0, y: waveY)
            }

        case .favoritesMix:
            let beatPhase = t.truncatingRemainder(dividingBy: 2.4) / 2.4
            let heartScale: CGFloat = {
                if beatPhase < 0.18 { return 0.94 + 0.14 * CGFloat(beatPhase / 0.18) }
                if beatPhase < 0.34 { return 1.08 - 0.10 * CGFloat((beatPhase - 0.18) / 0.16) }
                if beatPhase < 0.50 { return 0.98 + 0.08 * CGFloat((beatPhase - 0.34) / 0.16) }
                return 1.06 - 0.12 * CGFloat((beatPhase - 0.50) / 0.50)
            }()
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.45), style: StrokeStyle(lineWidth: 2.4 * scale, dash: [24 * scale, 14 * scale]))
                    .frame(width: 292 * scale, height: 292 * scale)
                    .rotationEffect(spinSlow)

                Circle()
                    .stroke(Color(hex: 0xFF85A1).opacity(0.65), style: StrokeStyle(lineWidth: 2.4 * scale, dash: [18 * scale, 12 * scale]))
                    .frame(width: 228 * scale, height: 228 * scale)
                    .rotationEffect(spinRev)

                Circle()
                    .fill(Color.white.opacity(0.08))
                    .frame(width: 168 * scale, height: 168 * scale)
                    .scaleEffect(breathe)

                ZStack {
                    Image(systemName: "heart.fill")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 122 * scale, height: 112 * scale)
                        .foregroundStyle(.white)

                    PlaqueECGWavePath()
                        .stroke(Color(hex: 0xD41442), style: StrokeStyle(lineWidth: 4.5 * scale, lineCap: .round, lineJoin: .round))
                        .frame(width: 82 * scale, height: 42 * scale)
                }
                .scaleEffect(heartScale)
            }

        case .heavyRotationMix:
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.42), style: StrokeStyle(lineWidth: 2.5 * scale, dash: [26 * scale, 14 * scale]))
                    .frame(width: 284 * scale, height: 284 * scale)
                    .rotationEffect(spinSlow)

                Circle()
                    .stroke(Color.white.opacity(0.56), style: StrokeStyle(lineWidth: 2.5 * scale, dash: [20 * scale, 12 * scale]))
                    .frame(width: 208 * scale, height: 208 * scale)
                    .rotationEffect(spinRev)

                Circle()
                    .stroke(Color.white.opacity(0.68), style: StrokeStyle(lineWidth: 2.2 * scale, dash: [12 * scale, 10 * scale]))
                    .frame(width: 132 * scale, height: 132 * scale)
                    .rotationEffect(spinMed)

                Image(systemName: "arrow.trianglehead.2.clockwise.rotate.90")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 108 * scale, height: 108 * scale)
                    .foregroundStyle(.white)
                    .rotationEffect(spinMed)
            }

        case .newMusicMix:
            ZStack {
                Circle()
                    .stroke(Color(hex: 0x80FFDB).opacity(0.55), style: StrokeStyle(lineWidth: 2.5 * scale, dash: [24 * scale, 14 * scale]))
                    .frame(width: 288 * scale, height: 288 * scale)
                    .rotationEffect(spinSlow)

                Circle()
                    .stroke(Color.white.opacity(0.55), style: StrokeStyle(lineWidth: 2.4 * scale, dash: [16 * scale, 12 * scale]))
                    .frame(width: 212 * scale, height: 212 * scale)
                    .rotationEffect(spinRev)

                PlaqueFourPointStar()
                    .fill(Color.white)
                    .frame(width: 194 * scale, height: 194 * scale)
                    .scaleEffect(breathe)

                Circle()
                    .fill(Color(hex: 0x00F5D4))
                    .frame(width: 48 * scale, height: 48 * scale)
                    .scaleEffect(breathe)
            }

        case .chillMix:
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.45), style: StrokeStyle(lineWidth: 2.2 * scale, dash: [20 * scale, 14 * scale]))
                    .frame(width: 236 * scale, height: 236 * scale)
                    .rotationEffect(spinSlow)

                Circle()
                    .fill(
                        RadialGradient(
                            colors: [Color.white.opacity(0.95), Color(hex: 0x90E0EF).opacity(0.45), .clear],
                            center: .center,
                            startRadius: 4 * scale,
                            endRadius: 82 * scale
                        )
                    )
                    .frame(width: 156 * scale, height: 156 * scale)
                    .offset(y: -18 * scale)
                    .scaleEffect(breathe)

                PlaqueChillWavesPath()
                    .stroke(Color.white.opacity(0.88), style: StrokeStyle(lineWidth: 4.5 * scale, lineCap: .round))
                    .frame(width: 220 * scale, height: 76 * scale)
                    .offset(y: 44 * scale + floatY)
            }

        case .getUpMix:
            let barHeights: [CGFloat] = [80, 150, 190, 134, 70]
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.45), style: StrokeStyle(lineWidth: 2.4 * scale, dash: [24 * scale, 14 * scale]))
                    .frame(width: 284 * scale, height: 284 * scale)
                    .rotationEffect(spinSlow)

                Circle()
                    .stroke(Color(hex: 0xFFF3B0).opacity(0.62), style: StrokeStyle(lineWidth: 2.4 * scale, dash: [16 * scale, 12 * scale]))
                    .frame(width: 212 * scale, height: 212 * scale)
                    .rotationEffect(spinRev)

                HStack(alignment: .center, spacing: 14 * scale) {
                    ForEach(0..<5, id: \.self) { idx in
                        let localWave = 0.72 + 0.42 * ((sin(t * 3.6 + Double(idx) * 0.85) + 1.0) * 0.5)
                        Capsule()
                            .fill(idx == 2 ? Color(hex: 0xFFF3B0) : Color.white)
                            .frame(width: 16 * scale, height: barHeights[idx] * scale * localWave)
                    }
                }
            }

        case .friendsMix:
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.45), style: StrokeStyle(lineWidth: 2.4 * scale, dash: [20 * scale, 14 * scale]))
                    .frame(width: 272 * scale, height: 272 * scale)
                    .scaleEffect(breathe)

                ZStack {
                    Circle()
                        .stroke(Color(hex: 0xE0AAFF).opacity(0.85), lineWidth: 5 * scale)
                        .background(Circle().fill(Color(hex: 0xE0AAFF).opacity(0.18)))
                        .frame(width: 168 * scale, height: 168 * scale)
                        .offset(x: -28 * scale)

                    Circle()
                        .stroke(Color(hex: 0xFFCCD5).opacity(0.85), lineWidth: 5 * scale)
                        .background(Circle().fill(Color(hex: 0xFFCCD5).opacity(0.18)))
                        .frame(width: 168 * scale, height: 168 * scale)
                        .offset(x: 28 * scale)
                }
                .rotationEffect(spinSlow)
            }

        case .artistStation, .genreStation:
            ZStack {
                Circle()
                    .stroke(Color.white.opacity(0.45), style: StrokeStyle(lineWidth: 2.4 * scale, dash: [24 * scale, 14 * scale]))
                    .frame(width: 280 * scale, height: 280 * scale)
                    .rotationEffect(spinSlow)

                Circle()
                    .stroke(subtitleAccentColor.opacity(0.65), style: StrokeStyle(lineWidth: 2.4 * scale, dash: [16 * scale, 12 * scale]))
                    .frame(width: 204 * scale, height: 204 * scale)
                    .rotationEffect(spinRev)

                PlaqueECGWavePath()
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 7.5 * scale, lineCap: .round, lineJoin: .round))
                    .frame(width: 224 * scale, height: 120 * scale)
                    .scaleEffect(x: 1.0, y: waveY)
            }
        }
    }
}

// MARK: - Vector Shapes

private struct PlaqueFourPointStar: Shape {
    func path(in rect: CGRect) -> Path {
        let cx = rect.midX
        let cy = rect.midY
        let rx = rect.width * 0.5
        let ry = rect.height * 0.5
        let waistX = rect.width * 0.075
        let waistY = rect.height * 0.075
        var p = Path()
        p.move(to: CGPoint(x: cx, y: cy - ry))
        p.addLine(to: CGPoint(x: cx + waistX, y: cy - waistY))
        p.addLine(to: CGPoint(x: cx + rx, y: cy))
        p.addLine(to: CGPoint(x: cx + waistX, y: cy + waistY))
        p.addLine(to: CGPoint(x: cx, y: cy + ry))
        p.addLine(to: CGPoint(x: cx - waistX, y: cy + waistY))
        p.addLine(to: CGPoint(x: cx - rx, y: cy))
        p.addLine(to: CGPoint(x: cx - waistX, y: cy - waistY))
        p.closeSubpath()
        return p
    }
}

private struct PlaqueECGWavePath: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        let midY = rect.midY
        var p = Path()
        p.move(to: CGPoint(x: 0, y: midY))
        p.addLine(to: CGPoint(x: w * 0.31, y: midY))
        p.addLine(to: CGPoint(x: w * 0.39, y: midY - h * 0.50))
        p.addLine(to: CGPoint(x: w * 0.46, y: midY + h * 0.50))
        p.addLine(to: CGPoint(x: w * 0.54, y: midY - h * 0.33))
        p.addLine(to: CGPoint(x: w * 0.61, y: midY + h * 0.22))
        p.addLine(to: CGPoint(x: w * 0.68, y: midY))
        p.addLine(to: CGPoint(x: w, y: midY))
        return p
    }
}

private struct PlaqueChillWavesPath: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()
        for row in 0..<3 {
            let y = CGFloat(row) * (h * 0.38) + h * 0.12
            p.move(to: CGPoint(x: 0, y: y))
            p.addQuadCurve(
                to: CGPoint(x: w * 0.5, y: y),
                control: CGPoint(x: w * 0.25, y: y - h * 0.18)
            )
            p.addQuadCurve(
                to: CGPoint(x: w, y: y),
                control: CGPoint(x: w * 0.75, y: y + h * 0.18)
            )
        }
        return p
    }
}

private extension Color {
    init(hex: UInt32) {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
