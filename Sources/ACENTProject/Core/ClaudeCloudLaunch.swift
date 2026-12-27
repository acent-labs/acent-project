import Foundation
#if os(macOS)
import Darwin
#endif

/// macOS에서 Claude Code CLI로 클라우드 세션을 시작한다. 토큰이나 API 키는 읽지 않는다.
package enum ClaudeCloudLaunch {
    package static let timeout: TimeInterval = 90
    package static let settleAfterURL: TimeInterval = 1.2

    package static func arguments(prompt: String, baseRef: String?) -> [String] {
        var args = ["--cloud", prompt]
        if let baseRef, !baseRef.isEmpty {
            args.append(contentsOf: ["--ref", baseRef])
        }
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
        case .repository(let detail):
            return detail
        case .cli(let detail):
            return detail
        case .unconfirmed:
            return L10n.t("클라우드 세션이 시작됐는지 확인하지 못했습니다. 중복 실행을 막기 위해 자동으로 다시 시작하지 않습니다.")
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

package enum ClaudeCloudOutput {
    package static func stripANSI(_ text: String) -> String {
        let pattern = #"\u{001B}\[[0-9;?]*[ -/]*[@-~]|\u{001B}\][^\u{0007}]*\u{0007}|\u{001B}[@-Z\\-_]"#
        return text.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
            .replacingOccurrences(of: "\r", with: "\n")
    }

    package static func sessionURL(in raw: String) -> URL? {
        let text = stripANSI(raw)
        let patterns = [
            #"https://claude\.ai/code/[A-Za-z0-9._~:/?#\[\]@!$&'()*+,;=%-]+"#,
            #"https://claude\.ai/code\?[^ \n]+"#
        ]
        for pattern in patterns {
            if let range = text.range(of: pattern, options: .regularExpression) {
                let value = String(text[range]).trimmingCharacters(in: CharacterSet(charactersIn: ".,);]>\"'"))
                if let url = URL(string: value), url.host == "claude.ai" { return url }
            }
        }
        if let id = sessionID(in: text) {
            return URL(string: "https://claude.ai/code/\(id)")
        }
        return nil
    }

    package static func sessionID(in raw: String) -> String? {
        let text = stripANSI(raw)
        let patterns = [#"session_[A-Za-z0-9]+"#, #"cse_[A-Za-z0-9]+"#]
        for pattern in patterns {
            if let range = text.range(of: pattern, options: .regularExpression) {
                return String(text[range])
            }
        }
        return nil
    }

    package static func looksLikeOnboarding(_ raw: String) -> Bool {
        let text = stripANSI(raw)
        return text.contains("Let's get started")
            || text.contains("Choose the text style")
            || text.contains("Welcome to Claude Code")
    }

    package static func looksLikeTrustPrompt(_ raw: String) -> Bool {
        let text = stripANSI(raw)
        return text.contains("Is this a directory you created or one you trust?")
            || text.contains("Yes, trust this repository")
            || text.contains("Quick safety check")
            || text.contains("Yes, I trust this folder")
    }

    package static func classifyFailure(_ raw: String, exitCode: Int32?) -> ClaudeCloudLaunchFailure {
        let text = stripANSI(raw)
        let lower = text.lowercased()
        if looksLikeOnboarding(text) { return .needsSetup }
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
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let snippet = String(trimmed.suffix(400))
            return .cli(snippet)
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
        var env = ProcessInfo.processInfo.environment
        env["GIT_TERMINAL_PROMPT"] = "0"
        env["GIT_ASKPASS"] = "/usr/bin/false"
        env["GCM_INTERACTIVE"] = "never"
        if let token, !token.isEmpty {
            env["GIT_CONFIG_COUNT"] = "1"
            env["GIT_CONFIG_KEY_0"] = "http.extraHeader"
            env["GIT_CONFIG_VALUE_0"] = "AUTHORIZATION: bearer \(token)"
        }
        process.environment = env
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
    static func launch(executable: String, arguments: [String], directory: URL) -> ClaudeCloudLaunchResult {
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
        var answeredTrust = false
        let deadline = Date().addingTimeInterval(ClaudeCloudLaunch.timeout)
        var foundURL: URL?
        var foundAt: Date?

        while Date() < deadline {
            var fds = pollfd(fd: master, events: Int16(POLLIN), revents: 0)
            let ready = poll(&fds, 1, 200)
            if ready > 0 && (fds.revents & Int16(POLLIN) != 0) {
                var buffer = [UInt8](repeating: 0, count: 4096)
                let count = read(master, &buffer, buffer.count)
                if count > 0 {
                    collected.append(contentsOf: buffer.prefix(count))
                } else if count == 0 {
                    break
                }
            }
            let text = String(decoding: collected, as: UTF8.self)
            if ClaudeCloudOutput.looksLikeOnboarding(text) {
                process.terminate()
                return .failed(.needsSetup)
            }
            if !answeredTrust, ClaudeCloudOutput.looksLikeTrustPrompt(text) {
                answerTrustPrompt(master: master, output: text)
                answeredTrust = true
            }
            if foundURL == nil, let url = ClaudeCloudOutput.sessionURL(in: text) {
                foundURL = url
                foundAt = Date()
            }
            if let foundAt, Date().timeIntervalSince(foundAt) >= ClaudeCloudLaunch.settleAfterURL {
                break
            }
            if !process.isRunning { break }
        }

        let output = String(decoding: collected, as: UTF8.self)
        if process.isRunning {
            process.terminate()
            process.waitUntilExit()
        }

        if let url = foundURL ?? ClaudeCloudOutput.sessionURL(in: output) {
            return .started(ClaudeCloudLaunchSuccess(
                sessionID: ClaudeCloudOutput.sessionID(in: output),
                sessionURL: url,
                output: ClaudeCloudOutput.stripANSI(output)
            ))
        }
        if process.terminationStatus != 0 || !ClaudeCloudOutput.stripANSI(output).isEmpty {
            let failure = ClaudeCloudOutput.classifyFailure(output, exitCode: process.terminationStatus)
            if case .unconfirmed = failure, process.isRunning == false, collected.isEmpty {
                return .failed(.unconfirmed)
            }
            if case .unconfirmed = failure {
                return .failed(.unconfirmed)
            }
            return .failed(failure)
        }
        return .failed(.unconfirmed)
    }

    /// 앱이 준비한 저장소이므로 신뢰 확인만 대신 고른다. 다른 대화는 건드리지 않는다.
    private static func answerTrustPrompt(master: Int32, output: String) {
        let text = ClaudeCloudOutput.stripANSI(output)
        let highlightedYes = text.split(separator: "\n").contains { line in
            let value = String(line)
            return (value.contains("❯") || value.contains(">"))
                && (value.contains("Yes, trust") || value.contains("Yes, I trust") || value.contains("Yes, proceed"))
        }
        if !highlightedYes {
            writeAll(master, Array("\u{001B}[B".utf8))
        }
        writeAll(master, [0x0D])
    }

    private static func writeAll(_ fd: Int32, _ bytes: [UInt8]) {
        bytes.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            _ = Darwin.write(fd, base, bytes.count)
        }
    }
}
#endif
