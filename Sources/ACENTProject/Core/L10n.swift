import Foundation

/// 컴파일 타임에 키가 고정되는 영어·한국어 번역 테이블.
/// 화면은 `L10n` 속성만 읽고, 언어는 `LanguageStore`가 바꾼다.
package enum L10n {
    package static var language: AppLanguage {
        if Thread.isMainThread {
            return MainActor.assumeIsolated { LanguageStore.shared.language }
        }
        return LanguageStore.fallbackLanguage
    }

    package static func pick(_ korean: String, _ english: String) -> String {
        language == .korean ? korean : english
    }

    package static func format(_ korean: String, _ english: String, _ arguments: CVarArg...) -> String {
        String(format: pick(korean, english), arguments: arguments)
    }
}

package extension LanguageStore {
    /// 메인 스레드가 아닐 때 쓰는 마지막 표시 언어.
    package nonisolated(unsafe) static var fallbackLanguage: AppLanguage = .korean
}
