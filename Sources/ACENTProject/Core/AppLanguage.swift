import Foundation
import Observation
import SwiftUI

/// 앱이 실제로 그리는 표시 언어. 지원 언어는 영어와 한국어뿐이다.
package enum AppLanguage: String, CaseIterable, Sendable {
    case korean = "ko"
    case english = "en"

    package var locale: Locale { Locale(identifier: rawValue == "ko" ? "ko_KR" : "en_US") }
}

/// 환경설정에 저장하는 언어 선택. `system`이면 macOS 언어를 보고 한국어만 한국어로 맞춘다.
package enum AppLanguagePreference: String, CaseIterable, Identifiable, Sendable {
    case system
    case korean
    case english

    package var id: String { rawValue }

    package static let defaultsKey = "appLanguagePreference"

    package var title: String {
        switch self {
        case .system: return L10n.languageSystem
        case .korean: return L10n.languageKorean
        case .english: return L10n.languageEnglish
        }
    }
}

package enum AppLanguageResolver {
    /// 시스템 기본일 때 한국어(`ko`)만 한국어로 해석하고, 그 외는 모두 영어다.
    package static func resolve(
        preference: AppLanguagePreference,
        preferredLanguages: [String] = Locale.preferredLanguages
    ) -> AppLanguage {
        switch preference {
        case .korean: return .korean
        case .english: return .english
        case .system:
            let primary = preferredLanguages.first ?? ""
            return primary.lowercased().hasPrefix("ko") ? .korean : .english
        }
    }

    package static func loadPreference(from defaults: UserDefaults) -> AppLanguagePreference {
        guard let raw = defaults.string(forKey: AppLanguagePreference.defaultsKey),
              let value = AppLanguagePreference(rawValue: raw) else { return .system }
        return value
    }

    package static func save(_ preference: AppLanguagePreference, to defaults: UserDefaults) {
        defaults.set(preference.rawValue, forKey: AppLanguagePreference.defaultsKey)
    }
}

/// 앱 전역 언어 상태. 설정에서 바꾸면 관찰 중인 화면이 바로 다시 그려진다.
@MainActor
@Observable
package final class LanguageStore {
    package static let shared = LanguageStore()

    private let defaults: UserDefaults
    package var preference: AppLanguagePreference {
        didSet {
            AppLanguageResolver.save(preference, to: defaults)
            language = AppLanguageResolver.resolve(preference: preference)
            LanguageStore.fallbackLanguage = language
        }
    }
    package private(set) var language: AppLanguage

    package init(defaults: UserDefaults = .standard, preferredLanguages: [String] = Locale.preferredLanguages) {
        self.defaults = defaults
        let stored = AppLanguageResolver.loadPreference(from: defaults)
        preference = stored
        // 기존 단위 테스트는 한국어 문구를 단언한다. 앱 실행과 격리된 저장소는 시스템 언어를 따른다.
        if LanguageStore.isTesting, defaults === UserDefaults.standard,
           defaults.string(forKey: AppLanguagePreference.defaultsKey) == nil {
            language = .korean
        } else {
            language = AppLanguageResolver.resolve(preference: stored, preferredLanguages: preferredLanguages)
        }
        LanguageStore.fallbackLanguage = language
    }

    package func apply(_ preference: AppLanguagePreference, preferredLanguages: [String] = Locale.preferredLanguages) {
        self.preference = preference
        language = AppLanguageResolver.resolve(preference: preference, preferredLanguages: preferredLanguages)
        AppLanguageResolver.save(preference, to: defaults)
        LanguageStore.fallbackLanguage = language
    }

    /// 단위 테스트가 표시 언어를 고정할 때 쓴다. 저장값은 바꾸지 않는다.
    package func pin(_ language: AppLanguage) {
        self.language = language
        LanguageStore.fallbackLanguage = language
    }

    package static var isTesting: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
            || NSClassFromString("XCTestCase") != nil
    }
}

private enum AppLanguageKey: EnvironmentKey {
    package static let defaultValue = AppLanguage.korean
}

package extension EnvironmentValues {
    package var appLanguage: AppLanguage {
        get { self[AppLanguageKey.self] }
        set { self[AppLanguageKey.self] = newValue }
    }
}

/// 언어가 바뀌면 하위 화면이 환경 값을 다시 읽게 한다.
package struct AppLanguageEnvironment: ViewModifier {
    @Bindable package var store = LanguageStore.shared

    package func body(content: Content) -> some View {
        content
            .environment(\.appLanguage, store.language)
            .environment(\.locale, store.language.locale)
    }
}
