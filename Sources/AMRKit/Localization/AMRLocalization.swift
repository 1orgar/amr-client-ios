import Foundation

/// Supported UI languages for AMR Client on iOS and iPadOS (`ru` when system language is Russian, `en` for all others).
public enum AMRLanguage: String, Sendable, CaseIterable {
    case en
    case ru
}

/// Lightweight bilingual helper that automatically selects Russian (`ru`) when the device's
/// primary preferred language is Russian, and English (`en`) for every other language.
public enum AMRLocalization {
    /// Test-only hook mirroring `AMRMac` for deterministic unit assertions. Always `nil` in production.
    public nonisolated(unsafe) static var overrideLanguageForTesting: AMRLanguage? = nil

    /// Resolves `"ru"` if and only if the primary BCP-47 subtag of the first preferred language is `"ru"`,
    /// and `"en"` for all other languages (even if Russian appears later as a secondary fallback).
    public static func resolveLanguageCode(preferredLanguages: [String]) -> String {
        guard let first = preferredLanguages.first?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !first.isEmpty else {
            return "en"
        }
        let primarySubtag = first.split(whereSeparator: { $0 == "-" || $0 == "_" }).first.map(String.init) ?? first
        return primarySubtag == "ru" ? "ru" : "en"
    }

    public static func resolveLanguage(preferredLanguages: [String]) -> AMRLanguage {
        resolveLanguageCode(preferredLanguages: preferredLanguages) == "ru" ? .ru : .en
    }

    public static var currentLanguageCode: String {
        if let override = overrideLanguageForTesting {
            return override.rawValue
        }
        #if DEBUG
        if let env = ProcessInfo.processInfo.environment["AMR_UI_LANG"]?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            if env == "ru" { return "ru" }
            if env == "en" { return "en" }
        }
        #endif
        return resolveLanguageCode(preferredLanguages: Locale.preferredLanguages)
    }

    public static var currentLanguage: AMRLanguage {
        currentLanguageCode == "ru" ? .ru : .en
    }

    public static var isRussian: Bool {
        currentLanguage == .ru
    }

    public static var currentLocale: Locale {
        Locale(identifier: currentLanguage == .ru ? "ru_RU" : "en_US")
    }

    public static func pick(en: String, ru: String, languageCode: String = currentLanguageCode) -> String {
        languageCode == "ru" ? ru : en
    }

    public static func string(_ key: String, en: String, ru: String) -> String {
        pick(en: en, ru: ru)
    }

    public static func format(_ key: String, en: String, ru: String, _ args: CVarArg...) -> String {
        let template = string(key, en: en, ru: ru)
        return String(format: template, locale: currentLocale, arguments: args)
    }

    /// Grammatically accurate English (`one`/`other`) and Russian (`one`/`few`/`many`) pluralizer.
    public static func plural(
        _ count: Int,
        enOne: String,
        enOther: String,
        ruOne: String,
        ruFew: String,
        ruMany: String
    ) -> String {
        let n = abs(count)
        if currentLanguage == .ru {
            let mod10 = n % 10
            let mod100 = n % 100
            let template: String
            if mod10 == 1 && mod100 != 11 {
                template = ruOne
            } else if (2...4).contains(mod10) && !(12...14).contains(mod100) {
                template = ruFew
            } else {
                template = ruMany
            }
            return String(format: template, locale: currentLocale, count)
        }
        let template = (n == 1) ? enOne : enOther
        return String(format: template, locale: currentLocale, count)
    }

    public static func tracksCount(_ count: Int) -> String {
        plural(
            count,
            enOne: "%d track",
            enOther: "%d tracks",
            ruOne: "%d трек",
            ruFew: "%d трека",
            ruMany: "%d треков"
        )
    }

    public static func albumsCount(_ count: Int) -> String {
        plural(
            count,
            enOne: "%d album",
            enOther: "%d albums",
            ruOne: "%d альбом",
            ruFew: "%d альбома",
            ruMany: "%d альбомов"
        )
    }

    public static func playlistsCount(_ count: Int) -> String {
        plural(
            count,
            enOne: "%d playlist",
            enOther: "%d playlists",
            ruOne: "%d плейлист",
            ruFew: "%d плейлиста",
            ruMany: "%d плейлистов"
        )
    }

    public static func releasesCount(_ count: Int) -> String {
        plural(
            count,
            enOne: "%d release",
            enOther: "%d releases",
            ruOne: "%d релиз",
            ruFew: "%d релиза",
            ruMany: "%d релизов"
        )
    }

    public static func topSongsCount(_ count: Int) -> String {
        plural(
            count,
            enOne: "%d top song",
            enOther: "%d top songs",
            ruOne: "%d топ-трек",
            ruFew: "%d топ-трека",
            ruMany: "%d топ-треков"
        )
    }

    public static func branchesCount(_ count: Int) -> String {
        plural(
            count,
            enOne: "%d branch",
            enOther: "%d branches",
            ruOne: "%d ветвь",
            ruFew: "%d ветви",
            ruMany: "%d ветвей"
        )
    }

    /// Genitive plural helper for Russian `"из N трека / треков"` and English `"X of N track(s)"`.
    public static func ruGenitiveTracksWord(forTotal total: Int) -> String {
        let n = abs(total)
        return (n % 10 == 1 && n % 100 != 11) ? "трека" : "треков"
    }
}
