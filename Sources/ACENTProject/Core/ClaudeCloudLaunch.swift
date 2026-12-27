import Foundation
#if os(macOS)
import Darwin
#endif

/// macOS에서 Claude Code CLI로 클라우드 세션을 시작한다. 토큰이나 API 키는 읽지 않는다.
package enum ClaudeCloudLaunch {
    package static let timeout: TimeInterval = 90
    package static let settleAfterURL: TimeInterval = 1.2
    package static let unknownPromptGrace: TimeInterval = 4

    package static func arguments(prompt: String, baseRef: String?, forwardHomeSettings: Bool) -> [String] {
        var args = ["--cloud", prompt]
        if let baseRef, !baseRef.isEmpty {
            args.append(contentsOf: ["--ref", baseRef])
        }
        args.append(contentsOf: ["--forward-home-settings", forwardHomeSettings ? "true" : "false"])
        args.append(contentsOf: ["--setting-sources", "user"])
        return args
    }
}

package struct ClaudeCLIAuthStatus: Equatable, Sendable {
    package var loggedIn: Bool
    package var authMethod: String

    package init(loggedIn: Bool, authMethod: String = "") {
        self.loggedIn = loggedIn
        self.authMethod = authMethod
    }
}

package enum ClaudeCloudLaunchFailure: Equatable, Sendable {
    case missingCLI
    case notSignedIn
    case needsSetup
    case needsSettingsChoice
    case unknownPrompt(String)
    case repository(String)
    case cli(String)
    case unconfirmed

    package var message: String {
        switch self {
        case .missingCLI:
            return L10n.t("Claude Code가 설치되어 있지 않습니다. 터미널에서 Claude Code를 설치한 뒤 다시 시도하세요.")
        case .notSignedIn:
            return L10n.t("Claude Code에 로그인되어 있지 않습니다. 터미널에서 claude auth login 으로 로그인한 뒤 다시 시도하세요.")
        case .needsSetup:
            return L10n.t("Claude Code 첫 설정이 끝나지 않았습니다. 터미널에서 claude 를 한 번 실행해 설정을 마친 뒤 다시 시도하세요.")
        case .needsSettingsChoice:
            return L10n.t("클라우드 세션에 이 Mac의 Claude 설정을 보낼지 선택하세요.")
        case .unknownPrompt(let detail):
            return detail
        case .repository(let detail):
            return detail
        case .cli(let detail):
            return detail
        case .unconfirmed:
            return L10n.t("클라우드 세션이 시작됐는지 확인하지 못했습니다. 중복 실행을 막기 위해 자동으로 다시 시작하지 않습니다.")
        }
    }

    package var isDefinitePreSessionFailure: Bool {
        switch self {
        case .unconfirmed: return false
        default: return true
        }
    }
}

package struct ClaudeCloudLaunchSuccess: Equatable, Sendable {
    package var sessionID: String?
    package var sessionURL: URL?
    package var output: String

    package init(sessionID: String?, sessionURL: URL?, output: String) {
        self.sessionID = sessionID
        self.sessionURL = sessionURL
        self.output = output
    }
}

package enum ClaudeCloudLaunchResult: Equatable, Sendable {
    case started(ClaudeCloudLaunchSuccess)
    case failed(ClaudeCloudLaunchFailure)
}

package protocol ClaudeCloudLaunching: Sendable {
    func locateExecutable() -> String?
    func authStatus(executable: String) async -> ClaudeCLIAuthStatus?
    func launch(executable: String, arguments: [String], directory: URL) async -> ClaudeCloudLaunchResult
}

package protocol ClaudeRepositoryPreparing: Sendable {
    func prepare(repository: String, login: String, defaultBranch: String?, token: String?, root: URL) async throws -> URL
}

package enum ClaudeCLILocator {
    /// Finder에서 연 앱은 PATH가 짧아서 알려진 설치 위치를 먼저 본다.
    package static var searchDirectories: [String] {
        let home = NSHomeDirectory()
        return [
            home + "/.local/bin",
            home + "/.claude/local",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            home + "/bin",
            home + "/.npm-global/bin",
            "/usr/bin"
        ]
    }

    package static func executable(
        fileManager: FileManager = .default,
        pathEnvironment: String? = ProcessInfo.processInfo.environment["PATH"]
    ) -> String? {
        var directories = searchDirectories
        if let pathEnvironment {
            directories.append(contentsOf: pathEnvironment.split(separator: ":").map(String.init))
        }
        var seen = Set<String>()
        for directory in directories where seen.insert(directory).inserted {
            let candidate = (directory as NSString).appendingPathComponent("claude")
            if fileManager.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }
}

/// PTY 출력을 화면 글자로 되돌린다. 커서 이동을 지우기만 하면 단어가 붙는다.
package struct ClaudeTerminalScreen: Sendable {
    package var rows: Int
    package var cols: Int
    private var grid: [[Character]]
    private var row = 0
    private var col = 0
    private var pending = Data()
    package private(set) var hyperlinks: [String] = []

    package init(rows: Int = 40, cols: Int = 240) {
        self.rows = rows
        self.cols = cols
        self.grid = Array(repeating: Array(repeating: " ", count: cols), count: rows)
    }

    package mutating func feed(_ data: Data) {
        pending.append(data)
        consume()
    }

    package func text() -> String {
        grid.map { String($0).replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression) }
            .joined(separator: "\n")
    }

    package func selectedLine() -> String? {
        text().split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
            .first { $0.contains("❯") }
    }

    private mutating func consume() {
        var index = pending.startIndex
        while index < pending.endIndex {
            let byte = pending[index]
            if byte == 0x1B {
                guard let next = pending.index(index, offsetBy: 1, limitedBy: pending.endIndex),
                      next < pending.endIndex else { break }
                let kind = pending[next]
                if kind == 0x5B { // CSI
                    guard let end = csiEnd(from: next) else { break }
                    applyCSI(pending[pending.index(after: next)...end])
                    index = pending.index(after: end)
                    continue
                }
                if kind == 0x5D { // OSC
                    guard let end = oscEnd(from: next) else { break }
                    applyOSC(pending[pending.index(after: next)..<end])
                    index = oscAdvance(end)
                    continue
                }
                index = pending.index(after: next)
                continue
            }
            if byte == 0x0D {
                col = 0
            } else if byte == 0x0A {
                row = min(rows - 1, row + 1)
            } else if byte == 0x08 {
                col = max(0, col - 1)
            } else if byte >= 0x20 {
                let slice = pending[index...]
                if let scalarEnd = utf8End(slice) {
                    let chars = String(decoding: pending[index..<scalarEnd], as: UTF8.self)
                    for ch in chars { put(ch) }
                    index = scalarEnd
                    continue
                } else {
                    break
                }
            }
            index = pending.index(after: index)
        }
        pending.removeSubrange(pending.startIndex..<index)
    }

    private func csiEnd(from next: Data.Index) -> Data.Index? {
        var i = pending.index(after: next)
        while i < pending.endIndex {
            let b = pending[i]
            if (0x40...0x7E).contains(b) { return i }
            i = pending.index(after: i)
        }
        return nil
    }

    private func oscEnd(from next: Data.Index) -> Data.Index? {
        var i = pending.index(after: next)
        while i < pending.endIndex {
            if pending[i] == 0x07 { return i }
            if pending[i] == 0x1B,
               pending.index(after: i) < pending.endIndex,
               pending[pending.index(after: i)] == 0x5C {
                return i
            }
            i = pending.index(after: i)
        }
        return nil
    }

    private func oscAdvance(_ end: Data.Index) -> Data.Index {
        if pending[end] == 0x07 { return pending.index(after: end) }
        return pending.index(end, offsetBy: 2, limitedBy: pending.endIndex) ?? pending.endIndex
    }

    private func utf8End(_ slice: Data.SubSequence) -> Data.Index? {
        guard let first = slice.first else { return slice.startIndex }
        let length: Int
        if first < 0x80 { length = 1 }
        else if first & 0xE0 == 0xC0 { length = 2 }
        else if first & 0xF0 == 0xE0 { length = 3 }
        else if first & 0xF8 == 0xF0 { length = 4 }
        else { return slice.index(after: slice.startIndex) }
        guard slice.count >= length else { return nil }
        return slice.index(slice.startIndex, offsetBy: length)
    }

    private mutating func applyCSI(_ body: Data.SubSequence) {
        guard let last = body.last else { return }
        let params = String(decoding: body.dropLast(), as: UTF8.self)
            .split(separator: ";", omittingEmptySubsequences: false)
            .map { Int($0) ?? 0 }
        func n(_ i: Int, _ fallback: Int) -> Int {
            guard i < params.count, params[i] != 0 else { return fallback }
            return params[i]
        }
        switch last {
        case 0x41: row = max(0, row - n(0, 1)) // A
        case 0x42: row = min(rows - 1, row + n(0, 1)) // B
        case 0x43: col = min(cols - 1, col + n(0, 1)) // C
        case 0x44: col = max(0, col - n(0, 1)) // D
        case 0x47: col = min(cols - 1, max(0, n(0, 1) - 1)) // G
        case 0x48, 0x66: // H f
            row = min(rows - 1, max(0, n(0, 1) - 1))
            col = min(cols - 1, max(0, n(1, 1) - 1))
        case 0x4A: // J
            if n(0, 0) == 2 {
                grid = Array(repeating: Array(repeating: " ", count: cols), count: rows)
                row = 0
                col = 0
            }
        case 0x4B: // K
            if col < cols {
                for c in col..<cols { grid[row][c] = " " }
            }
        default:
            break
        }
    }

    private mutating func applyOSC(_ body: Data.SubSequence) {
        let text = String(decoding: body, as: UTF8.self)
        if text.hasPrefix("8;") {
            let parts = text.split(separator: ";", maxSplits: 2, omittingEmptySubsequences: false)
            if parts.count == 3 {
                let url = String(parts[2])
                if !url.isEmpty { hyperlinks.append(url) }
            }
        }
    }

    private mutating func put(_ ch: Character) {
        guard row >= 0, row < rows, col >= 0, col < cols else { return }
        grid[row][col] = ch
        col += 1
        if col >= cols {
            col = 0
            row = min(rows - 1, row + 1)
        }
    }
}

package struct ClaudeTrustPrompt: Sendable {
    package enum Step: Equatable, Sendable {
        case absent
        case wait
        case press([UInt8])
        case stuck
    }

    package static let readDelay: TimeInterval = 0.6
    package static let moveDelay: TimeInterval = 0.3
    package static let confirmDelay: TimeInterval = 1
    package static let limit: TimeInterval = 5

    private static let approvals: Set<String> = [
        "Yes, I trust this folder",
        "Yes, trust this folder",
        "Yes, I trust this repository",
        "Yes, trust this repository",
        "Yes, proceed"
    ]

    private var giveUpAt: Date?
    private var holdUntil = Date.distantPast

    package init() {}

    package mutating func step(screen: ClaudeTerminalScreen, now: Date) -> Step {
        let visible = screen.text()
        guard ClaudeCloudOutput.looksLikeTrustPrompt(visible) else {
            giveUpAt = nil
            return .absent
        }
        guard let giveUpAt else {
            giveUpAt = now.addingTimeInterval(Self.limit)
            holdUntil = now.addingTimeInterval(Self.readDelay)
            return .wait
        }
        if now >= giveUpAt { return .stuck }
        if now < holdUntil { return .wait }
        let lines = visible.components(separatedBy: "\n")
        guard let selected = lines.firstIndex(where: { $0.contains("❯") }),
              let approval = lines.firstIndex(where: Self.isApproval) else { return .wait }
        if selected == approval {
            holdUntil = now.addingTimeInterval(Self.confirmDelay)
            return .press([0x0D])
        }
        holdUntil = now.addingTimeInterval(Self.moveDelay)
        return .press(Array((approval > selected ? "\u{001B}[B" : "\u{001B}[A").utf8))
    }

    private static func isApproval(_ line: String) -> Bool {
        approvals.contains(line.trimmingCharacters(in: CharacterSet(charactersIn: " ❯.0123456789")))
    }
}

package enum ClaudeCloudOutput {
    package static func stripANSI(_ text: String) -> String {
        guard text.utf8.contains(0x1B) || text.utf8.contains(0x0D) else { return text }
        var screen = ClaudeTerminalScreen()
        screen.feed(Data(text.utf8))
        let rendered = screen.text()
        if rendered.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let pattern = #"\u{001B}\[[0-9;?]*[ -/]*[@-~]|\u{001B}\][^\u{0007}\u{001B}]*(?:\u{0007}|\u{001B}\\)|\u{001B}[@-Z\\-_]"#
            return text.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
                .replacingOccurrences(of: "\r", with: "\n")
        }
        return rendered
    }

    package static func sessionURL(in raw: String, hyperlinks: [String] = []) -> URL? {
        for link in hyperlinks {
            if let url = acceptedSessionURL(link) { return url }
        }
        let text = stripANSI(raw) + "\n" + raw
        let patterns = [
            #"https://claude\.ai/code/(?:session_|cse_)[A-Za-z0-9]+[A-Za-z0-9._~:/?#\[\]@!$&'()*+,;=%-]*"#,
            #"https://claude\.ai/code/[A-Za-z0-9._~:/?#\[\]@!$&'()*+,;=%-]+"#
        ]
        for pattern in patterns {
            let regex = try? NSRegularExpression(pattern: pattern)
            let range = NSRange(text.startIndex..<text.endIndex, in: text)
            let matches = regex?.matches(in: text, range: range) ?? []
            for match in matches {
                guard let swiftRange = Range(match.range, in: text) else { continue }
                let value = String(text[swiftRange]).trimmingCharacters(in: CharacterSet(charactersIn: ".,);]>\"'"))
                if let url = acceptedSessionURL(value) { return url }
            }
        }
        if let id = sessionID(in: raw) {
            return URL(string: "https://claude.ai/code/\(id)")
        }
        return nil
    }

    package static func sessionID(in raw: String) -> String? {
        let text = stripANSI(raw) + "\n" + raw
        let patterns = [#"session_[A-Za-z0-9]+"#, #"cse_[A-Za-z0-9]+"#]
        for pattern in patterns {
            if let range = text.range(of: pattern, options: .regularExpression) {
                return String(text[range])
            }
        }
        return nil
    }

    package static func acceptedSessionURL(_ value: String) -> URL? {
        guard let url = URL(string: value), url.host == "claude.ai" else { return nil }
        let path = url.path.lowercased()
        if path.contains("/onboarding") || path.contains("/artifact") || path.contains("/routines") {
            return nil
        }
        if path == "/code" || path == "/code/" { return nil }
        return url
    }

    package static func looksLikeOnboarding(_ raw: String) -> Bool {
        let text = stripANSI(raw)
        return text.contains("Let's get started")
            || text.contains("Choose the text style")
            || text.contains("Welcome to Claude Code")
    }

    package static func looksLikeTrustPrompt(_ raw: String) -> Bool {
        let text = stripANSI(raw)
        return text.contains("Quick safety check")
            || text.contains("Trust this folder?")
            || text.contains("Trust this repository?")
            || text.contains("Yes, I trust this repository")
            || text.contains("Yes, trust this repository")
            || text.contains("No, continue without trusting the repository")
    }

    package static func looksLikeSettingsPrompt(_ raw: String) -> Bool {
        let text = stripANSI(raw)
        return text.contains("Yes, send my settings")
            || text.contains("cloud sessions keep their own default settings")
    }

    package static func looksLikeInteractivePrompt(_ raw: String) -> Bool {
        let text = stripANSI(raw)
        return text.contains("❯")
            && (text.contains("Enter") || text.contains("enter to") || text.contains("to navigate")
                || text.contains("Yes,") || text.contains("No,"))
    }

    package static func looksLikeSessionCreate(_ raw: String) -> Bool {
        let text = stripANSI(raw)
        return text.contains("Creating cloud session")
            || text.contains("Type your message while the session is set up")
            || sessionURL(in: raw) != nil
    }

    package static func classifyFailure(_ raw: String, exitCode: Int32?) -> ClaudeCloudLaunchFailure {
        let text = stripANSI(raw)
        let lower = text.lowercased()
        if looksLikeOnboarding(text) { return .needsSetup }
        if looksLikeSettingsPrompt(text) { return .needsSettingsChoice }
        if lower.contains("not logged in")
            || lower.contains("claude auth login")
            || lower.contains("cloud sessions need a claude.ai")
            || lower.contains("please run /login")
            || lower.contains("unable to get organization uuid") {
            return .notSignedIn
        }
        if text.contains("interactive terminal") {
            return .cli(L10n.t("Claude Code 클라우드 세션을 시작하려면 터미널이 필요합니다. 앱이 CLI를 다시 실행하지 못했습니다."))
        }
        if text.contains("Couldn't create cloud session") || text.contains("Unable to create cloud session") {
            return .cli(L10n.t("Claude Code가 클라우드 세션을 시작하지 못했습니다."))
        }
        if looksLikeSessionCreate(raw) {
            return .unconfirmed
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return .cli(String(trimmed.suffix(400)))
        }
        if let exitCode, exitCode != 0 {
            return .cli(L10n.t("Claude Code가 클라우드 세션을 시작하지 못했습니다."))
        }
        return .unconfirmed
    }
}

package enum ClaudeManagedRepository {
    package static func directory(root: URL, login: String, repository: String) -> URL {
        let account = WorkspaceCacheStore.sanitizedLogin(login)
        let parts = repository.split(separator: "/").map(String.init)
        let owner = sanitize(parts.first ?? "repo")
        let name = sanitize(parts.dropFirst().first ?? "repo")
        return root
            .appendingPathComponent("claude-repos", isDirectory: true)
            .appendingPathComponent(account, isDirectory: true)
            .appendingPathComponent(owner, isDirectory: true)
            .appendingPathComponent(name, isDirectory: true)
    }

    package static func cloneURL(repository: String) -> String {
        "https://github.com/\(repository).git"
    }

    package static func remotesMatch(_ remote: String, repository: String) -> Bool {
        let trimmed = remote.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: ".git", with: "")
            .lowercased()
        let expected = repository.lowercased()
        return trimmed.hasSuffix("/" + expected) || trimmed.hasSuffix(":" + expected) || trimmed == expected
    }

    private static func sanitize(_ value: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_."))
        let mapped = String(value.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" })
        return mapped.isEmpty ? "repo" : mapped
    }
}

/// GitHub Git HTTPS는 REST API와 달리 Bearer를 받지 않는다. 토큰은 프로세스 환경에만 둔다.
package enum ClaudeGitAuth {
    package static func extraHeader(for token: String) -> String {
        let encoded = Data("x-access-token:\(token)".utf8).base64EncodedString()
        return "AUTHORIZATION: basic \(encoded)"
    }

    package static func apply(token: String?, to environment: inout [String: String]) {
        environment["GIT_TERMINAL_PROMPT"] = "0"
        environment["GIT_ASKPASS"] = "/usr/bin/false"
        environment["GCM_INTERACTIVE"] = "never"
        environment.removeValue(forKey: "GIT_CONFIG_COUNT")
        environment.removeValue(forKey: "GIT_CONFIG_KEY_0")
        environment.removeValue(forKey: "GIT_CONFIG_VALUE_0")
        guard let token, !token.isEmpty else { return }
        environment["GIT_CONFIG_COUNT"] = "1"
        environment["GIT_CONFIG_KEY_0"] = "http.extraHeader"
        environment["GIT_CONFIG_VALUE_0"] = extraHeader(for: token)
    }

    package static func environment(
        token: String?,
        base: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: String] {
        var env = base
        apply(token: token, to: &env)
        return env
    }
}

package struct LiveClaudeRepositoryPreparer: ClaudeRepositoryPreparing {
    package init() {}

    package func prepare(repository: String, login: String, defaultBranch: String?, token: String?, root: URL) async throws -> URL {
        #if os(macOS)
        let destination = ClaudeManagedRepository.directory(root: root, login: login, repository: repository)
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let branch = (defaultBranch?.isEmpty == false) ? defaultBranch! : "main"
        if FileManager.default.fileExists(atPath: destination.appendingPathComponent(".git").path) {
            let remote = try git(["remote", "get-url", "origin"], directory: destination, token: nil)
            guard ClaudeManagedRepository.remotesMatch(remote.out, repository: repository) else {
                throw ClaudeRepositoryError.failed(L10n.t("준비된 저장소의 원격 주소가 이슈 저장소와 다릅니다."))
            }
            let fetch = try git(["fetch", "origin", branch], directory: destination, token: token)
            guard fetch.code == 0 else {
                throw ClaudeRepositoryError.failed(fetchError(fetch, repository: repository))
            }
            _ = try git(["checkout", "-B", branch, "origin/\(branch)"], directory: destination, token: nil)
            let reset = try git(["reset", "--hard", "origin/\(branch)"], directory: destination, token: nil)
            guard reset.code == 0 else {
                throw ClaudeRepositoryError.failed(fetchError(reset, repository: repository))
            }
            return destination
        }
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        let clone = try git(
            ["clone", "--branch", branch, "--single-branch", ClaudeManagedRepository.cloneURL(repository: repository), destination.path],
            directory: destination.deletingLastPathComponent(),
            token: token
        )
        guard clone.code == 0 else {
            throw ClaudeRepositoryError.failed(fetchError(clone, repository: repository))
        }
        return destination
        #else
        throw ClaudeRepositoryError.failed(L10n.t("macOS에서만 저장소를 준비할 수 있습니다."))
        #endif
    }

    #if os(macOS)
    private func git(_ arguments: [String], directory: URL, token: String?) throws -> (code: Int32, out: String, err: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = ClaudeGitAuth.environment(token: token)
        let out = Pipe(), err = Pipe()
        process.standardOutput = out
        process.standardError = err
        try process.run()
        process.waitUntilExit()
        let stdout = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let stderr = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return (process.terminationStatus, stdout, stderr)
    }

    private func fetchError(_ result: (code: Int32, out: String, err: String), repository: String) -> String {
        let detail = (result.err.isEmpty ? result.out : result.err)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if detail.lowercased().contains("authentication") || detail.lowercased().contains("403")
            || detail.lowercased().contains("401") || detail.lowercased().contains("not found") {
            return L10n.pick(
                "저장소 \(repository) 를 준비하지 못했습니다. 비공개 저장소이면 GitHub 권한을 확인하세요.",
                "Couldn’t prepare repository \(repository). If it is private, check GitHub access."
            )
        }
        if detail.isEmpty {
            return L10n.pick("저장소 \(repository) 를 준비하지 못했습니다.", "Couldn’t prepare repository \(repository).")
        }
        return L10n.pick(
            "저장소 \(repository) 를 준비하지 못했습니다. \(detail)",
            "Couldn’t prepare repository \(repository). \(detail)"
        )
    }
    #endif
}

package enum ClaudeRepositoryError: LocalizedError {
    case failed(String)
    package var errorDescription: String? {
        switch self {
        case .failed(let message): return message
        }
    }
}

package struct LiveClaudeCloudLauncher: ClaudeCloudLaunching {
    package init() {}

    package func locateExecutable() -> String? {
        ClaudeCLILocator.executable()
    }

    package func authStatus(executable: String) async -> ClaudeCLIAuthStatus? {
        #if os(macOS)
        await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = ["auth", "status", "--json"]
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = (ClaudeCLILocator.searchDirectories + [env["PATH"] ?? ""]).joined(separator: ":")
            process.environment = env
            let out = Pipe(), err = Pipe()
            process.standardOutput = out
            process.standardError = err
            do { try process.run() } catch { return nil }
            process.waitUntilExit()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            struct Payload: Decodable {
                var loggedIn: Bool?
                var authMethod: String?
            }
            guard let payload = try? JSONDecoder().decode(Payload.self, from: data) else { return nil }
            return ClaudeCLIAuthStatus(loggedIn: payload.loggedIn == true, authMethod: payload.authMethod ?? "")
        }.value
        #else
        return nil
        #endif
    }

    package func launch(executable: String, arguments: [String], directory: URL) async -> ClaudeCloudLaunchResult {
        #if os(macOS)
        await Task.detached {
            ClaudePTYLauncher.launch(executable: executable, arguments: arguments, directory: directory)
        }.value
        #else
        return .failed(.cli(L10n.t("macOS에서만 Claude Code CLI를 실행할 수 있습니다.")))
        #endif
    }
}

#if os(macOS)
enum ClaudePTYLauncher {
    static func launch(
        executable: String, arguments: [String], directory: URL,
        timeout: TimeInterval = ClaudeCloudLaunch.timeout
    ) -> ClaudeCloudLaunchResult {
        var master: Int32 = 0
        var slave: Int32 = 0
        var size = winsize(ws_row: 40, ws_col: 240, ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&master, &slave, nil, nil, &size) == 0 else {
            return .failed(.cli(L10n.t("Claude Code를 실행할 터미널을 만들지 못했습니다.")))
        }
        defer { close(master) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.currentDirectoryURL = directory
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = (ClaudeCLILocator.searchDirectories + [env["PATH"] ?? ""]).joined(separator: ":")
        env["TERM"] = "xterm-256color"
        process.environment = env
        let slaveHandle = FileHandle(fileDescriptor: slave, closeOnDealloc: false)
        process.standardInput = slaveHandle
        process.standardOutput = slaveHandle
        process.standardError = slaveHandle

        do {
            try process.run()
        } catch {
            close(slave)
            return .failed(.cli(error.localizedDescription))
        }
        close(slave)

        var collected = Data()
        var screen = ClaudeTerminalScreen()
        var trust = ClaudeTrustPrompt()
        var trustWasVisible = false
        let startedAt = Date()
        let deadline = startedAt.addingTimeInterval(timeout)
        var foundURL: URL?
        var foundAt: Date?
        var promptSeenAt: Date?

        while Date() < deadline {
            var fds = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
            let ready = poll(&fds, 1, 200)
            let previousCount = collected.count
            if ready > 0 && (fds.revents & Int16(POLLIN) != 0) {
                var buffer = [UInt8](repeating: 0, count: 4096)
                let count = read(master, &buffer, buffer.count)
                if count > 0 {
                    let chunk = Data(buffer.prefix(count))
                    collected.append(chunk)
                    screen.feed(chunk)
                } else if count == 0 {
                    break
                }
            }
            let trustStep = trust.step(screen: screen, now: Date())
            switch trustStep {
            case .press(let keys):
                writeAll(master, keys)
            case .stuck:
                stop(process)
                return .failed(unhandledPrompt)
            case .absent where trustWasVisible:
                collected.removeFirst(previousCount)
            case .absent, .wait:
                break
            }
            trustWasVisible = trustStep != .absent
            let raw = String(decoding: collected, as: UTF8.self)
            let visible = screen.text()
            if ClaudeCloudOutput.looksLikeOnboarding(visible) || ClaudeCloudOutput.looksLikeOnboarding(raw) {
                stop(process)
                return .failed(.needsSetup)
            }
            if ClaudeCloudOutput.looksLikeSettingsPrompt(visible) || ClaudeCloudOutput.looksLikeSettingsPrompt(raw) {
                stop(process)
                return .failed(.needsSettingsChoice)
            }
            if foundURL == nil, !trustWasVisible, let url = ClaudeCloudOutput.sessionURL(in: raw, hyperlinks: screen.hyperlinks)
                ?? ClaudeCloudOutput.sessionURL(in: visible, hyperlinks: screen.hyperlinks) {
                foundURL = url
                foundAt = Date()
            }
            if let foundAt, Date().timeIntervalSince(foundAt) >= ClaudeCloudLaunch.settleAfterURL {
                break
            }
            let waitingPrompt = foundURL == nil
                && !trustWasVisible
                && (ClaudeCloudOutput.looksLikeInteractivePrompt(visible) || ClaudeCloudOutput.looksLikeInteractivePrompt(raw))
                && !ClaudeCloudOutput.looksLikeSessionCreate(visible)
            if waitingPrompt {
                if promptSeenAt == nil { promptSeenAt = Date() }
                if let promptSeenAt, Date().timeIntervalSince(promptSeenAt) >= ClaudeCloudLaunch.unknownPromptGrace {
                    stop(process)
                    return .failed(unhandledPrompt)
                }
            } else {
                promptSeenAt = nil
            }
            if !process.isRunning { break }
        }

        let output = String(decoding: collected, as: UTF8.self)
        let exitedOnItsOwn = !process.isRunning
        stop(process)

        if let url = foundURL
            ?? ClaudeCloudOutput.sessionURL(in: output, hyperlinks: screen.hyperlinks)
            ?? ClaudeCloudOutput.sessionURL(in: screen.text(), hyperlinks: screen.hyperlinks) {
            return .started(ClaudeCloudLaunchSuccess(
                sessionID: ClaudeCloudOutput.sessionID(in: output) ?? ClaudeCloudOutput.sessionID(in: screen.text()),
                sessionURL: url,
                output: screen.text()
            ))
        }
        if ClaudeCloudOutput.looksLikeSessionCreate(screen.text()) || ClaudeCloudOutput.looksLikeSessionCreate(output) {
            return .failed(.unconfirmed)
        }
        return .failed(ClaudeCloudOutput.classifyFailure(
            screen.text(), exitCode: exitedOnItsOwn ? process.terminationStatus : nil))
    }

    private static var unhandledPrompt: ClaudeCloudLaunchFailure {
        .unknownPrompt(L10n.t("Claude Code가 앱에서 처리할 수 없는 확인을 요청했습니다. 터미널에서 claude 를 한 번 실행해 필요한 설정을 마친 뒤 다시 시도하세요."))
    }

    private static func stop(_ process: Process) {
        guard process.isRunning else { return }
        process.terminate()
        let deadline = Date().addingTimeInterval(2)
        while process.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if process.isRunning {
            kill(process.processIdentifier, SIGKILL)
        }
        process.waitUntilExit()
    }

    private static func writeAll(_ fd: Int32, _ bytes: [UInt8]) {
        bytes.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            _ = Darwin.write(fd, base, bytes.count)
        }
    }
}
#endif
