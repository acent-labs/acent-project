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
    private let listener: Int32
    private let condition = NSCondition()
    private var authorization: String?

    private init(listener: Int32, port: Int) {
        self.listener = listener
        self.port = port
    }

    static func start() throws -> HeaderProbeServer {
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        address.sin_len = UInt8(length)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let listening = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listener, $0, length) == 0
                    && listen(listener, 8) == 0
                    && getsockname(listener, $0, &length) == 0
            }
        }
        guard listening else {
            let code = POSIXErrorCode(rawValue: errno) ?? .EIO
            close(listener)
            throw POSIXError(code)
        }
        let server = HeaderProbeServer(listener: listener, port: Int(UInt16(bigEndian: address.sin_port)))
        Thread.detachNewThread { server.serve() }
        return server
    }

    func waitForAuthorization(timeout: TimeInterval) -> String? {
        let deadline = Date().addingTimeInterval(timeout)
        condition.lock()
        defer { condition.unlock() }
        while authorization == nil, condition.wait(until: deadline) {}
        return authorization
    }

    func stop() {
        shutdown(listener, SHUT_RDWR)
        close(listener)
    }

    private func serve() {
        while true {
            let connection = accept(listener, nil, nil)
            guard connection >= 0 else { return }
            var enabled: Int32 = 1
            setsockopt(connection, SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size))
            record(readRequest(connection))
            let response = Array("HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Basic realm=\"git\"\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
            _ = write(connection, response, response.count)
            close(connection)
        }
    }

    private func readRequest(_ connection: Int32) -> String {
        var request = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while request.range(of: Data("\r\n\r\n".utf8)) == nil {
            let count = read(connection, &buffer, buffer.count)
            guard count > 0 else { break }
            request.append(contentsOf: buffer.prefix(count))
        }
        return String(decoding: request, as: UTF8.self)
    }

    private func record(_ request: String) {
        let header = "authorization:"
        guard let line = request.components(separatedBy: "\r\n").first(where: { $0.lowercased().hasPrefix(header) }) else { return }
        condition.lock()
        if authorization == nil {
            authorization = line.dropFirst(header.count).trimmingCharacters(in: .whitespaces)
        }
        condition.broadcast()
        condition.unlock()
    }
}
#endif
