import Foundation

/// Supported UI languages for AMR iOS/iPadOS client.
public enum AMRLanguage: String, Sendable, CaseIterable {
    case en
    case ru
}

/// Lightweight bilingual helper resolving localized strings from `Localizable.xcstrings`
/// with explicit English/Russian fallbacks so AMRKit tests and previews always render cleanly.
public enum AMRLocalization {
    public static var currentLanguageCode: String {
        let preferred = Locale.preferredLanguages.first ?? Bundle.main.preferredLocalizations.first ?? "en"
        return preferred.lowercased().hasPrefix("ru") ? "ru" : "en"
    }

    public static var currentLanguage: AMRLanguage {
        currentLanguageCode == "ru" ? .ru : .en
    }

    public static func pick(en: String, ru: String, languageCode: String = currentLanguageCode) -> String {
        languageCode == "ru" ? ru : en
    }

    public static func string(_ key: String, en: String, ru: String) -> String {
        let fallback = pick(en: en, ru: ru)
        return Bundle.main.localizedString(forKey: key, value: fallback, table: nil)
    }

    public static func format(_ key: String, en: String, ru: String, _ args: CVarArg...) -> String {
        let template = string(key, en: en, ru: ru)
        let locale = Locale(identifier: currentLanguageCode == "ru" ? "ru_RU" : "en_US")
        return String(format: template, locale: locale, arguments: args)
    }
}
