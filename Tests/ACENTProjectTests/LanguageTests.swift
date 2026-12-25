import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

@MainActor
final class LanguageTests: XCTestCase {
    func testSystemKoreanResolvesToKoreanAndOtherLocalesResolveToEnglish() {
        XCTAssertEqual(AppLanguageResolver.resolve(preference: .system, preferredLanguages: ["ko-KR"]), .korean)
        XCTAssertEqual(AppLanguageResolver.resolve(preference: .system, preferredLanguages: ["ko"]), .korean)
        XCTAssertEqual(AppLanguageResolver.resolve(preference: .system, preferredLanguages: ["en-US"]), .english)
        XCTAssertEqual(AppLanguageResolver.resolve(preference: .system, preferredLanguages: ["ja-JP"]), .english)
        XCTAssertEqual(AppLanguageResolver.resolve(preference: .system, preferredLanguages: ["fr-FR", "ko-KR"]), .english)
        XCTAssertEqual(AppLanguageResolver.resolve(preference: .korean, preferredLanguages: ["en-US"]), .korean)
        XCTAssertEqual(AppLanguageResolver.resolve(preference: .english, preferredLanguages: ["ko-KR"]), .english)
    }

    func testPreferencePersistsAndRestoresFromUserDefaults() throws {
        let suite = "language-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = LanguageStore(defaults: defaults, preferredLanguages: ["en-US"])
        XCTAssertEqual(store.preference, .system)
        XCTAssertEqual(store.language, .english)

        store.apply(.korean, preferredLanguages: ["en-US"])
        XCTAssertEqual(defaults.string(forKey: AppLanguagePreference.defaultsKey), "korean")

        let restored = LanguageStore(defaults: defaults, preferredLanguages: ["ja-JP"])
        XCTAssertEqual(restored.preference, .korean)
        XCTAssertEqual(restored.language, .korean)

        restored.apply(.system, preferredLanguages: ["ja-JP"])
        XCTAssertEqual(restored.language, .english)
        XCTAssertEqual(AppLanguageResolver.loadPreference(from: defaults), .system)
    }

    func testCatalogHasNonEmptyEnglishForEveryKeyAndCoversMenuStrings() throws {
        XCTAssertFalse(L10n.catalogKeys.isEmpty)
        for key in L10n.catalogKeys {
            let english = try XCTUnwrap(L10n.english[key], key)
            XCTAssertFalse(english.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, key)
        }

        LanguageStore.shared.pin(.korean)
        XCTAssertEqual(L10n.t("설정"), "설정")
        XCTAssertEqual(L10n.t("프로젝트 홈"), "프로젝트 홈")
        LanguageStore.shared.pin(.english)
        XCTAssertEqual(L10n.t("설정"), "Settings")
        XCTAssertEqual(L10n.t("프로젝트 홈"), "Project Home")
        XCTAssertEqual(L10n.t("현황·팔로업"), "Status & Follow-up")
        XCTAssertEqual(L10n.t("연결된 PR"), "Linked Pull Requests")
        XCTAssertEqual(L10n.linkedPulls(2), "2 linked pull requests")
        XCTAssertEqual(L10n.updateTitle("0.9.132"), "Update 0.9.132")
        LanguageStore.shared.pin(.korean)
    }

    func testEveryL10nCallSiteHasACatalogEntry() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/ACENTProject")
        let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" && !$0.lastPathComponent.hasPrefix("L10n") } ?? []
        XCTAssertFalse(files.isEmpty)
        let pattern = try NSRegularExpression(pattern: #"L10n\.t\("((?:\\.|[^"\\])*)"\)"#)
        var missing: [String] = []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            for match in pattern.matches(in: text, range: range) {
                guard let keyRange = Range(match.range(at: 1), in: text) else { continue }
                let key = String(text[keyRange])
                    .replacingOccurrences(of: "\\n", with: "\n")
                    .replacingOccurrences(of: "\\\"", with: "\"")
                if L10n.english[key] == nil { missing.append("\(file.lastPathComponent): \(key)") }
            }
        }
        XCTAssertEqual(missing, [], missing.joined(separator: "\n"))
    }

    func testSupportedDisplayLanguagesAreEnglishAndKoreanOnly() {
        XCTAssertEqual(Set(AppLanguage.allCases.map(\.rawValue)), ["en", "ko"])
        XCTAssertEqual(AppLanguagePreference.allCases.map(\.rawValue), ["system", "korean", "english"])
    }
}
