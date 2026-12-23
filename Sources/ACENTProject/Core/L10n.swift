import Foundation

/// 컴파일 타임에 키가 고정되는 영어·한국어 번역 테이블.
/// 화면은 `L10n` 속성만 읽고, 언어는 `LanguageStore`가 바꾼다.
enum L10n {
    static var language: AppLanguage {
        if Thread.isMainThread {
            return MainActor.assumeIsolated { LanguageStore.shared.language }
        }
        return LanguageStore.fallbackLanguage
    }

    static func pick(_ korean: String, _ english: String) -> String {
        language == .korean ? korean : english
    }

    static func format(_ korean: String, _ english: String, _ arguments: CVarArg...) -> String {
        String(format: pick(korean, english), arguments: arguments)
    }
}

extension LanguageStore {
    /// 메인 스레드가 아닐 때 쓰는 마지막 표시 언어.
    nonisolated(unsafe) static var fallbackLanguage: AppLanguage = .korean
}
