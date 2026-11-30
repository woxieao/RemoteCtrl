import Foundation
import Observation

/// Supported app UI languages. Every explicit language displays its native endonym so users can
/// always recognize and switch back regardless of the currently active UI language.
public enum AppLanguage: String, CaseIterable, Identifiable, Sendable {
    case system = "system"
    case zhHans = "zh-Hans"
    case en = "en"
    case ja = "ja"
    case ko = "ko"

    public var id: String { rawValue }

    /// Native name of this language (always written in the language itself).
    public var nativeName: String {
        switch self {
        case .system: "跟随系统 / System"
        case .zhHans: "简体中文"
        case .en: "English"
        case .ja: "日本語"
        case .ko: "한국어"
        }
    }

    /// The word for "Language" in this language.
    public var nativeLanguageWord: String {
        switch self {
        case .system: "语言 / Language"
        case .zhHans: "语言"
        case .en: "Language"
        case .ja: "言語"
        case .ko: "언어"
        }
    }

    public var shortCode: String {
        switch self {
        case .system: "AUTO"
        case .zhHans: "中文"
        case .en: "EN"
        case .ja: "日本語"
        case .ko: "한국어"
        }
    }

    public var localeIdentifier: String? {
        switch self {
        case .system: nil
        case .zhHans: "zh-Hans"
        case .en: "en"
        case .ja: "ja"
        case .ko: "ko"
        }
    }

    /// Resolves `.system` against iOS `Locale.preferredLanguages`.
    public static func resolveSystemLanguage() -> AppLanguage {
        for raw in Locale.preferredLanguages {
            let lower = raw.lowercased()
            if lower.hasPrefix("zh") { return .zhHans }
            if lower.hasPrefix("ja") { return .ja }
            if lower.hasPrefix("ko") { return .ko }
            if lower.hasPrefix("en") { return .en }
        }
        return .en
    }
}

/// Single source of truth for app display language (defaults to following the iOS system language).
@MainActor
@Observable
public final class AppLanguageStore {
    public static let shared = AppLanguageStore()
    private static let storageKey = "decktop.app.language"

    public var selection: AppLanguage {
        didSet {
            UserDefaults.standard.set(selection.rawValue, forKey: Self.storageKey)
        }
    }

    public var effective: AppLanguage {
        selection == .system ? AppLanguage.resolveSystemLanguage() : selection
    }

    public var effectiveLocale: Locale {
        if let id = selection.localeIdentifier {
            return Locale(identifier: id)
        }
        return Locale.autoupdatingCurrent
    }

    private init() {
        if let saved = UserDefaults.standard.string(forKey: Self.storageKey),
           let parsed = AppLanguage(rawValue: saved) {
            self.selection = parsed
        } else {
            self.selection = .system
        }
    }
}

/// Lightweight live localization helper that reacts instantly to `AppLanguageStore.shared.selection`.
@MainActor
public enum L10n {
    /// Returns localized copy for the currently effective language (reads `@Observable` store so SwiftUI auto-updates).
    public static func t(
        zh: String,
        en: String,
        ja: String? = nil,
        ko: String? = nil
    ) -> String {
        switch AppLanguageStore.shared.effective {
        case .zhHans:
            return zh
        case .ja:
            return ja ?? en
        case .ko:
            return ko ?? en
        case .en, .system:
            return en
        }
    }
}
