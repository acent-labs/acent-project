import XCTest
@testable import ACENTProjectCore

final class ClaudeGitAuthTests: XCTestCase {
    func testExtraHeaderUsesGitHubBasicAccessTokenInsteadOfBearer() throws {
        let token = "gho_test_token_value"
        let header = ClaudeGitAuth.extraHeader(for: token)
        XCTAssertTrue(header.hasPrefix("AUTHORIZATION: basic "))
        XCTAssertFalse(header.lowercased().contains("bearer"))
        XCTAssertFalse(header.contains(token))

        let encoded = String(header.dropFirst("AUTHORIZATION: basic ".count))
        let decoded = try XCTUnwrap(Data(base64Encoded: encoded).flatMap { String(data: $0, encoding: .utf8) })
        XCTAssertEqual(decoded, "x-access-token:\(token)")
    }

    func testEnvironmentKeepsTokenOutOfGitArgumentsAndConfigKeys() {
        let token = "gho_secret_token_for_git"
        let arguments = ["clone", "--branch", "main", "https://github.com/acent-labs/acent-project.git", "/tmp/repo"]
        let env = ClaudeGitAuth.environment(token: token, base: [:])

        XCTAssertEqual(env["GIT_CONFIG_KEY_0"], "http.extraHeader")
        XCTAssertEqual(env["GIT_CONFIG_VALUE_0"], ClaudeGitAuth.extraHeader(for: token))
        XCTAssertFalse(arguments.joined(separator: " ").contains(token))
        XCTAssertFalse((env["GIT_CONFIG_VALUE_0"] ?? "").contains(token))
        XCTAssertNil(ClaudeGitAuth.environment(token: nil, base: [:])["GIT_CONFIG_VALUE_0"])
        XCTAssertNil(ClaudeGitAuth.environment(token: "", base: [:])["GIT_CONFIG_COUNT"])
    }

    func testGitSendsBasicHeaderAndDoesNotPutTokenOnCommandLine() throws {
        #if os(macOS)
        let token = "gho_local_header_probe_token"
        let server = try HeaderProbeServer.start()
        defer { server.stop() }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-c", "http.lowSpeedLimit=1", "-c", "http.lowSpeedTime=5", "ls-remote", "http://127.0.0.1:\(server.port)/probe.git"]
        process.environment = ClaudeGitAuth.environment(token: token, base: [
            "PATH": "/usr/bin:/bin",
            "HOME": NSTemporaryDirectory()
        ])
        let err = Pipe()
        process.standardOutput = Pipe()
        process.standardError = err
        try process.run()
        process.waitUntilExit()

        let captured = try XCTUnwrap(server.waitForAuthorization(timeout: 2))
        XCTAssertTrue(captured.lowercased().hasPrefix("basic "))
        XCTAssertFalse(captured.lowercased().contains("bearer"))
        XCTAssertFalse((process.arguments ?? []).joined(separator: " ").contains(token))

        let encoded = String(captured.dropFirst(6))
        let decoded = try XCTUnwrap(Data(base64Encoded: encoded).flatMap { String(data: $0, encoding: .utf8) })
        XCTAssertEqual(decoded, "x-access-token:\(token)")
        #endif
    }

    func testGitHubGitHTTPSAcceptsHelperHeaderAndPublicRemoteWithoutToken() throws {
        #if os(macOS)
        let publicURL = "https://github.com/octocat/Hello-World.git"
        XCTAssertEqual(try git(["ls-remote", "--heads", publicURL, "HEAD"], token: nil).code, 0)

        guard let token = liveGitHubToken() else {
            throw XCTSkip("GitHub token is not available for live Git HTTPS verification")
        }

        let accepted = try git(["ls-remote", "--heads", publicURL, "HEAD"], token: token)
        XCTAssertEqual(accepted.code, 0, accepted.err)

        var bearerEnv = ClaudeGitAuth.environment(token: nil, base: ProcessInfo.processInfo.environment)
        bearerEnv["GIT_CONFIG_COUNT"] = "1"
        bearerEnv["GIT_CONFIG_KEY_0"] = "http.extraHeader"
        bearerEnv["GIT_CONFIG_VALUE_0"] = "AUTHORIZATION: bearer \(token)"
        let rejected = try runGit(["ls-remote", "--heads", publicURL, "HEAD"], environment: bearerEnv)
        XCTAssertNotEqual(rejected.code, 0)
        XCTAssertTrue(
            rejected.err.lowercased().contains("invalid credentials")
                || rejected.err.lowercased().contains("authentication failed")
        )
        XCTAssertFalse(rejected.err.contains(token))
        XCTAssertFalse(accepted.err.contains(token))
        #endif
    }

    func testPublicRepositoryPrepareClonesAndUpdatesWithoutPersistingToken() async throws {
        #if os(macOS)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let preparer = LiveClaudeRepositoryPreparer()
        let token = liveGitHubToken()
        let first = try await preparer.prepare(
            repository: "octocat/Hello-World",
            login: "tester",
            defaultBranch: "master",
            token: token,
            root: root
        )
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.appendingPathComponent(".git").path))
        try assertRepositoryConfigHasNoCredentials(first, token: token)

        let second = try await preparer.prepare(
            repository: "octocat/Hello-World",
            login: "tester",
            defaultBranch: "master",
            token: token,
            root: root
        )
        XCTAssertEqual(second, first)
        try assertRepositoryConfigHasNoCredentials(second, token: token)
        #endif
    }

    private func liveGitHubToken() -> String? {
        let env = ProcessInfo.processInfo.environment
        if let token = env["GH_TOKEN"] ?? env["GITHUB_TOKEN"], !token.isEmpty {
            return token
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["gh", "auth", "token"]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = Pipe()
        do { try process.run() } catch { return nil }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        let token = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return token.isEmpty ? nil : token
    }

    private func git(_ arguments: [String], token: String?) throws -> (code: Int32, err: String) {
        try runGit(arguments, environment: ClaudeGitAuth.environment(token: token))
    }

    private func runGit(_ arguments: [String], environment: [String: String]) throws -> (code: Int32, err: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = arguments
        process.environment = environment
        let err = Pipe()
        process.standardOutput = Pipe()
        process.standardError = err
        try process.run()
        process.waitUntilExit()
        let stderr = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return (process.terminationStatus, stderr)
    }

    private func assertRepositoryConfigHasNoCredentials(_ repository: URL, token: String?) throws {
        let config = try String(contentsOf: repository.appendingPathComponent(".git/config"), encoding: .utf8)
        XCTAssertFalse(config.lowercased().contains("extraheader"))
        XCTAssertFalse(config.lowercased().contains("authorization"))
        if let token, !token.isEmpty {
            XCTAssertFalse(config.contains(token))
        }
        let remote = try git(["-C", repository.path, "remote", "get-url", "origin"], token: nil)
        XCTAssertEqual(remote.code, 0)
        XCTAssertFalse(remote.err.contains(token ?? "___no-token___"))
        let remoteURL = try String(contentsOf: repository.appendingPathComponent(".git/config"), encoding: .utf8)
        XCTAssertFalse(remoteURL.contains("@github.com"))
    }
}

#if os(macOS)
private final class HeaderProbeServer: @unchecked Sendable {
    let port: Int
    private let process: Process
    private let logURL: URL

    private init(port: Int, process: Process, logURL: URL) {
        self.port = port
        self.process = process
        self.logURL = logURL
    }

    static func start() throws -> HeaderProbeServer {
        let logURL = FileManager.default.temporaryDirectory.appendingPathComponent("git-auth-\(UUID().uuidString).log")
        let portURL = FileManager.default.temporaryDirectory.appendingPathComponent("git-auth-\(UUID().uuidString).port")
        FileManager.default.createFile(atPath: logURL.path, contents: Data())
        let script = """
        import http.server, socketserver, sys
        log_path, port_path = sys.argv[1], sys.argv[2]
        class Handler(http.server.BaseHTTPRequestHandler):
            def do_GET(self):
                auth = self.headers.get("Authorization", "")
                with open(log_path, "a", encoding="utf-8") as handle:
                    handle.write(auth + "\\n")
                self.send_response(401)
                self.send_header("WWW-Authenticate", "Basic realm=\\"git\\"")
                self.end_headers()
            def log_message(self, format, *args):
                return
        socketserver.TCPServer.allow_reuse_address = True
        with socketserver.TCPServer(("127.0.0.1", 0), Handler) as httpd:
            with open(port_path, "w", encoding="utf-8") as handle:
                handle.write(str(httpd.server_address[1]))
            httpd.serve_forever()
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        process.arguments = ["-c", script, logURL.path, portURL.path]
        process.standardOutput = Pipe()
        process.standardError = Pipe()
        try process.run()

        let deadline = Date().addingTimeInterval(3)
        var port: Int?
        while Date() < deadline {
            if let text = try? String(contentsOf: portURL, encoding: .utf8), let value = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)) {
                port = value
                break
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        try? FileManager.default.removeItem(at: portURL)
        guard let port else {
            process.terminate()
            throw NSError(domain: "ClaudeGitAuthTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "probe server did not start"])
        }
        return HeaderProbeServer(port: port, process: process, logURL: logURL)
    }

    func waitForAuthorization(timeout: TimeInterval) -> String? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let text = try? String(contentsOf: logURL, encoding: .utf8) {
                let line = text.split(separator: "\n").map(String.init).first { !$0.isEmpty }
                if let line { return line }
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        return nil
    }

    func stop() {
        if process.isRunning { process.terminate() }
        try? FileManager.default.removeItem(at: logURL)
    }
}
#endif
