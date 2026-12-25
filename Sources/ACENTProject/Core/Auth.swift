import Foundation
import Security

package enum AuthSource: String, CaseIterable, Identifiable {
    case github, auto, gh, pat
    package var id: String { rawValue }

    package var label: String {
        switch self {
        case .github: return "GitHub"
        case .auto: return L10n.t("자동 (gh 로그인 우선, 없으면 저장한 토큰)")
        case .gh: return L10n.t("gh CLI 로그인만")
        case .pat: return L10n.t("저장한 개인 토큰만")
        }
    }

    package static func initial(defaults: UserDefaults, hasSnapshot: Bool) -> Self {
        if let value = defaults.string(forKey: "authSource") { return Self(rawValue: value) ?? .github }
        let legacy = hasSnapshot || ["favorites", "spanPrefs", "groupPrefs"].contains { defaults.object(forKey: $0) != nil }
        return legacy ? .auto : .github
    }
}

package struct ResolvedToken: Sendable {

    package init(token: String, label: String) {
        self.token = token

        self.label = label

    }

    package let token: String
    package let label: String
}

/// 토큰 찾기: gh CLI(`gh auth token`) 또는 키체인에 저장한 개인 토큰.
/// iOS에는 `gh` CLI가 없으므로 Device Flow와 키체인만 쓴다.
package enum Auth {
    package static let service = "app.git-desk.mac"
    package static let account = "github-token"

    #if os(macOS)
    private static let searchPath = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin",
                                     NSHomeDirectory() + "/.local/bin", NSHomeDirectory() + "/bin"]

    package static func ghExecutable() -> String? {
        searchPath.map { $0 + "/gh" }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    package static func ghToken() -> String? {
        guard let gh = ghExecutable() else { return nil }
        let r = run(gh, ["auth", "token", "--hostname", "github.com"])
        let t = r.out.trimmingCharacters(in: .whitespacesAndNewlines)
        return r.code == 0 && !t.isEmpty ? t : nil
    }

    package static func run(_ exe: String, _ args: [String]) -> (code: Int32, out: String, err: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = (searchPath + [env["PATH"] ?? ""]).joined(separator: ":")
        p.environment = env
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        do { try p.run() } catch { return (-1, "", error.localizedDescription) }
        let o = out.fileHandleForReading.readDataToEndOfFile()
        let e = err.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus, String(decoding: o, as: UTF8.self), String(decoding: e, as: UTF8.self))
    }
    #else
    package static func ghExecutable() -> String? { nil }

    package static func ghToken() -> String? { nil }
    #endif

    // MARK: 키체인

    private static var baseQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    package static func readPAT() -> String? {
        var q = baseQuery
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        let s = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }

    @discardableResult
    package static func savePAT(_ token: String) -> Bool {
        let changes = [kSecValueData as String: Data(token.utf8)]
        let result = SecItemUpdate(baseQuery as CFDictionary, changes as CFDictionary)
        guard result == errSecItemNotFound else { return result == errSecSuccess }
        var q = baseQuery
        q[kSecValueData as String] = Data(token.utf8)
        q[kSecAttrLabel as String] = "\(AppIdentity.name) GitHub 토큰"
        return SecItemAdd(q as CFDictionary, nil) == errSecSuccess
    }

    package static func deletePAT() {
        SecItemDelete(baseQuery as CFDictionary)
    }

    package static func resolve(_ source: AuthSource) -> ResolvedToken? {
        switch source {
        case .github:
            return nil
        case .gh:
            return ghToken().map { ResolvedToken(token: $0, label: "gh 로그인") }
        case .pat:
            return readPAT().map { ResolvedToken(token: $0, label: "저장한 토큰") }
        case .auto:
            if let t = ghToken() { return ResolvedToken(token: t, label: "gh 로그인") }
            return readPAT().map { ResolvedToken(token: $0, label: "저장한 토큰") }
        }
    }
}
