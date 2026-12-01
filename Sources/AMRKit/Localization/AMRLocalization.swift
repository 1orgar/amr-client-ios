import Foundation

/// Supported UI languages for AMR Client on iOS and iPadOS (English primary).
public enum AMRLanguage: String, Sendable, CaseIterable {
    case en
    case ru
}

/// Optional user language override stored in UserDefaults (`auto` follows system, defaulting to English).
public enum AMRLanguagePreference: String, Sendable, CaseIterable, Identifiable {
    case auto
    case en
    case ru

    public var id: String { rawValue }
}

/// Lightweight bilingual helper resolving localized strings with English (`en`) as the primary
/// development language and optional user override (`AMRLanguagePreference`).
public enum AMRLocalization {
    public static let overrideStorageKey = "amr.preferred_language.v1"

    public static var languagePreference: AMRLanguagePreference {
        get {
            guard let raw = UserDefaults.standard.string(forKey: overrideStorageKey)?.lowercased(),
                  let pref = AMRLanguagePreference(rawValue: raw) else {
                return .auto
            }
            return pref
        }
        set {
            if newValue == .auto {
                UserDefaults.standard.removeObject(forKey: overrideStorageKey)
            } else {
                UserDefaults.standard.set(newValue.rawValue, forKey: overrideStorageKey)
            }
        }
    }

    public static var currentLanguageCode: String {
        switch languagePreference {
        case .en:
            return "en"
        case .ru:
            return "ru"
        case .auto:
            let bundleLocs = Set(Bundle.main.localizations.map { $0.lowercased() })
            if bundleLocs.contains("ru"),
               let active = Bundle.main.preferredLocalizations.first?.lowercased() {
                if active.hasPrefix("en") { return "en" }
                if active.hasPrefix("ru") { return "ru" }
            }
            let preferred = Locale.preferredLanguages.first ?? Bundle.main.preferredLocalizations.first ?? "en"
            return preferred.lowercased().hasPrefix("ru") ? "ru" : "en"
        }
    }

    public static var currentLanguage: AMRLanguage {
        currentLanguageCode == "ru" ? .ru : .en
    }

    public static func pick(en: String, ru: String, languageCode: String = currentLanguageCode) -> String {
        languageCode == "ru" ? ru : en
    }

    public static func string(_ key: String, en: String, ru: String) -> String {
        let pref = languagePreference
        if pref == .en { return en }
        if pref == .ru { return ru }
        let fallback = pick(en: en, ru: ru)
        return Bundle.main.localizedString(forKey: key, value: fallback, table: nil)
    }

    public static func format(_ key: String, en: String, ru: String, _ args: CVarArg...) -> String {
        let template = string(key, en: en, ru: ru)
        let locale = Locale(identifier: currentLanguageCode == "ru" ? "ru_RU" : "en_US")
        return String(format: template, locale: locale, arguments: args)
    }
}
