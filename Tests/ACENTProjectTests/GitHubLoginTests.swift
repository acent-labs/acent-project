import AppKit
import XCTest
@testable import ACENTProject

private final class TestVault: @unchecked Sendable {
    private let lock = NSLock()
    private var saved: GitHubCredential?
    private var reads = 0
    private var writes = 0
    private var deletes = 0
    private var waits: [Int] = []
    private let reject: Bool

    init(_ value: GitHubCredential? = nil, reject: Bool = false) {
        saved = value
        self.reject = reject
    }

    var storage: GitHubLoginStorage {
        GitHubLoginStorage(read: {
            self.lock.withLock {
                self.reads += 1
                return self.saved
            }
        }, write: { value in
            try self.lock.withLock {
                if self.reject { throw GitHubLoginError.keychain }
                self.writes += 1
                self.saved = value
            }
        }, delete: {
            self.lock.withLock {
                self.deletes += 1
                self.saved = nil
            }
        })
    }

    var counts: [Int] { lock.withLock { [reads, writes] } }
    var deleteCount: Int { lock.withLock { deletes } }
    var savedCredential: GitHubCredential? { lock.withLock { saved } }
    var delays: [Int] { lock.withLock { waits } }
    var date: Date { Date(timeIntervalSince1970: 1_000_000 + Double(delays.reduce(0, +))) }
    func advance(_ seconds: Int) { lock.withLock { waits.append(seconds) } }
}

private actor LoginServer {
    static let device = #"{"device_code":"opaque+device&value","user_code":"ABCD-1234","verification_uri":"https://github.com/login/device","expires_in":900,"interval":5}"#
    static let success = #"{"access_token":"sample","token_type":"bearer","scope":"project,read:org,repo"}"#
    static let successExpiring = #"{"access_token":"fresh","token_type":"bearer","scope":"project,read:org,repo","expires_in":28800,"refresh_token":"ghr-1","refresh_token_expires_in":15897600}"#
    static let refreshSuccess = #"{"access_token":"renewed","token_type":"bearer","scope":"project,read:org,repo","expires_in":28800,"refresh_token":"ghr-2","refresh_token_expires_in":15897600}"#
    private var replies: [String]
    private var userStatus: Int
    private var firstUserStatus: Int?
    private(set) var requests: [URLRequest] = []

    init(_ replies: [String], userStatus: Int = 200, firstUserStatus: Int? = nil) {
        self.replies = replies
        self.userStatus = userStatus
        self.firstUserStatus = firstUserStatus
    }

    func recover() { userStatus = 200 }

    func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        requests.append(request)
        let url = try XCTUnwrap(request.url)
        var status = 200
        let result: String
        if url.host == "github.com" {
            guard !replies.isEmpty else { throw URLError(.badServerResponse) }
            result = replies.removeFirst()
        } else if url.host == "api.github.com", url.path == "/repos/fixture/test/actions/runs/1/rerun-failed-jobs" {
            status = userStatus
            result = "{}"
        } else if url.host == "api.github.com", url.path == "/user" {
            status = firstUserStatus ?? userStatus
            firstUserStatus = nil
            result = #"{"login":"fixture-user","name":"Fixture User","avatar_url":"https://avatars.githubusercontent.com/u/1?v=4"}"#
        } else if url.host == "api.github.com", url.path == "/user/repos" {
            result = "[]"
        } else if url.host == "api.github.com", url.path == "/graphql" {
            let payload = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any]
            switch payload?["query"] as? String {
            case Q.viewer: result = #"{"data":{"viewer":{"id":"id","login":"fixture-user","organizations":{"nodes":[]}}}}"#
            case Q.viewerRepos: result = #"{"data":{"viewer":{"repositories":{"nodes":[]}}}}"#
            case Q.projects: result = #"{"data":{"viewer":{"organizations":{"nodes":[]},"projectsV2":{"nodes":[]}}}}"#
            case Q.dashboard: result = #"{"data":{"review":{"issueCount":0},"mine":{"issueCount":0},"assigned":{"issueCount":0}}}"#
            default: throw URLError(.badURL)
            }
        } else { throw URLError(.badURL) }
        let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                                     headerFields: ["X-OAuth-Scopes": "project, read:org, repo"]))
        return (Data(result.utf8), response)
    }

    nonisolated func flow(_ vault: TestVault) -> GitHubDeviceFlow {
        GitHubDeviceFlow(clientID: "fixture-id", transport: { try await self.send($0) },
                         now: { vault.date }, sleep: { vault.advance($0) })
    }
}

@MainActor
final class GitHubLoginTests: XCTestCase {
    private func preferences() throws -> UserDefaults {
        let key = "test.acent-project.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: key))
        addTeardownBlock { defaults.removePersistentDomain(forName: key) }
        return defaults
    }

    private func store(_ login: GitHubLogin?, defaults: UserDefaults, clipboard: DeviceCodeClipboard? = nil) -> AppStore {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: path) }
        return AppStore(snapshotURL: path, authDefaults: defaults, githubLogin: login, deviceClipboard: clipboard)
    }

    private func until(_ condition: () -> Bool) async throws {
        for _ in 0..<200 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTFail("로그인 상태가 변경되지 않았습니다.")
    }

    func testFreshAndLegacySelections() async throws {
        let defaults = try preferences()
        XCTAssertEqual(AuthSource.initial(defaults: defaults, hasSnapshot: false), .github)
        XCTAssertEqual(AuthSource.initial(defaults: defaults, hasSnapshot: true), .auto)
        let fresh = store(nil, defaults: defaults)
        await fresh.connectOnLaunch()
        XCTAssertEqual(fresh.auth, .missing(""))
        XCTAssertFalse(fresh.canSignInWithGitHub)
        fresh.startGitHubLogin()
        XCTAssertEqual(fresh.signIn, .failed(GitHubLoginError.notConfigured.localizedDescription))
        XCTAssertNil(defaults.string(forKey: "authSource"))
        for old in [AuthSource.auto, .pat, .gh] {
            defaults.set(old.rawValue, forKey: "authSource")
            XCTAssertEqual(store(nil, defaults: defaults).authSource, old)
        }
        for bad in ["", " ", "https://example.org", "x&name=x", "test\n"] {
            XCTAssertNil(GitHubDeviceFlow.configured(bad))
        }
        XCTAssertNotNil(GitHubDeviceFlow.configured("Iv1.example"))
    }

    func testPendingAndSlowDownUseGitHubEndpointsAndOnlyPublicCode() async throws {
        let vault = TestVault()
        let server = LoginServer([LoginServer.device, #"{"error":"authorization_pending"}"#,
                                  #"{"error":"slow_down"}"#, LoginServer.success])
        var shown: [String] = []
        let credential = try await server.flow(vault).authorize { shown.append($0.code) }
        XCTAssertEqual(shown, ["ABCD-1234"])
        XCTAssertEqual(vault.delays, [5, 5, 10])
        XCTAssertEqual(credential.access, "sample")
        let requests = await server.requests
        XCTAssertEqual(requests.count, 4)
        for (index, request) in requests.enumerated() {
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.absoluteString, index == 0 ? "https://github.com/login/device/code" : "https://github.com/login/oauth/access_token")
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            let body = String(decoding: try XCTUnwrap(request.httpBody), as: UTF8.self)
            let items = URLComponents(string: "?\(body)")?.queryItems ?? []
            let fields = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
            XCTAssertEqual(fields["client_id"], "fixture-id")
            if index == 0 {
                XCTAssertEqual(fields, ["client_id": "fixture-id", "scope": "repo read:org project"])
            } else {
                XCTAssertEqual(fields["grant_type"], "urn:ietf:params:oauth:grant-type:device_code")
                XCTAssertEqual(fields["device_code"], "opaque+device&value")
                XCTAssertEqual(fields.count, 3)
            }
        }
    }

    func testDenialExpiryDisabledAndUnexpectedResponsesStop() async throws {
        for (reply, expected): (String, GitHubLoginError) in [
            (#"{"error":"access_denied"}"#, .denied), (#"{"error":"expired_token"}"#, .expired),
            (#"{"error":"device_flow_disabled"}"#, .disabled),
            (#"{"error":"unexpected","error_description":"private-test-data"}"#, .invalidResponse),
            (#"{"access_token":"incomplete"}"#, .invalidResponse)
        ] {
            let server = LoginServer([LoginServer.device, reply])
            do {
                _ = try await server.flow(TestVault()).authorize { _ in }
                XCTFail()
            } catch {
                XCTAssertEqual(error as? GitHubLoginError, expected)
                XCTAssertFalse(error.localizedDescription.contains("private-test-data"))
            }
        }
    }

    func testNoPollingAfterDeadlineOrUntrustedVerificationURL() async throws {
        for (device, expected): (String, GitHubLoginError) in [
            (LoginServer.device.replacingOccurrences(of: "github.com", with: "github.com.example.org"), .invalidResponse),
            (LoginServer.device.replacingOccurrences(of: "900", with: "2"), .expired)
        ] {
            let server = LoginServer([device])
            do {
                _ = try await server.flow(TestVault()).authorize { _ in
                    if expected == .invalidResponse { XCTFail() }
                }
                XCTFail()
            } catch { XCTAssertEqual(error as? GitHubLoginError, expected) }
            let count = await server.requests.count
            XCTAssertEqual(count, 1)
        }
    }

    func testLoginStoresOnceAndRestoresWithoutNewDeviceRequest() async throws {
        let defaults = try preferences()
        let vault = TestVault()
        let server = LoginServer([LoginServer.device, LoginServer.success])
        let git = GitHubLogin(flow: server.flow(vault), storage: vault.storage)
        let app = store(git, defaults: defaults)
        await app.connectOnLaunch()
        XCTAssertEqual(vault.counts, [0, 0])
        app.startGitHubLogin()
        app.startGitHubLogin()
        try await until { !app.signIn.busy && !app.isRefreshing }
        XCTAssertEqual(app.auth, .ready)
        XCTAssertEqual(app.login, "fixture-user")
        XCTAssertEqual(app.authLabel, "GitHub")
        XCTAssertEqual(app.scopes, ["project", "read:org", "repo"])
        XCTAssertTrue(app.hasProjectScope)
        XCTAssertEqual(app.projects?.count, 0)
        XCTAssertEqual(vault.counts, [0, 1])
        XCTAssertEqual(defaults.string(forKey: "authSource"), "github")
        let next = store(GitHubLogin(flow: server.flow(vault), storage: vault.storage), defaults: defaults)
        await next.connectOnLaunch()
        await next.connectOnLaunch()
        XCTAssertEqual(next.auth, .ready)
        XCTAssertEqual(vault.counts, [1, 1])
        let requests = await server.requests
        XCTAssertEqual(requests.filter { $0.url?.host == "github.com" }.count, 2)
        XCTAssertEqual(requests.filter { $0.url?.path == "/user" }.count, 2)
        XCTAssertTrue(requests.filter { $0.url?.host == "api.github.com" }.allSatisfy {
            $0.value(forHTTPHeaderField: "Authorization") == "Bearer sample"
        })
    }

    func testLogoutClearsStoredCredentialAndStaysSignedOutOnRelaunch() async throws {
        let defaults = try preferences()
        let vault = TestVault()
        let server = LoginServer([LoginServer.device, LoginServer.success])
        let app = store(GitHubLogin(flow: server.flow(vault), storage: vault.storage), defaults: defaults)
        await app.connectOnLaunch()
        app.startGitHubLogin()
        try await until { !app.signIn.busy && !app.isRefreshing }
        XCTAssertEqual(app.auth, .ready)
        XCTAssertEqual(app.displayName, "Fixture User")
        XCTAssertEqual(app.avatarURL?.absoluteString, "https://avatars.githubusercontent.com/u/1?v=4")
        await app.logout()
        XCTAssertEqual(app.auth, .missing(""))
        XCTAssertEqual(app.login, "")
        XCTAssertNil(app.displayName)
        XCTAssertNil(app.avatarURL)
        XCTAssertNil(vault.savedCredential)
        XCTAssertEqual(vault.deleteCount, 1)
        XCTAssertTrue(defaults.bool(forKey: "authSignedOut"))
        let next = store(GitHubLogin(flow: server.flow(vault), storage: vault.storage), defaults: defaults)
        await next.connectOnLaunch()
        XCTAssertEqual(next.auth, .missing(""))
        XCTAssertEqual(next.login, "")
    }

    func testStoredSessionCanRetryAfterTemporaryFailureWithoutDeviceFlow() async throws {
        let defaults = try preferences()
        defaults.set("github", forKey: "authSource")
        let vault = TestVault(GitHubCredential(access: "fixture"))
        let server = LoginServer([], userStatus: 503)
        let app = store(GitHubLogin(flow: server.flow(vault), storage: vault.storage), defaults: defaults)
        await app.connectOnLaunch()
        XCTAssertTrue(app.canRetryConnection)
        await server.recover()
        await app.connect()
        XCTAssertEqual(app.auth, .ready)
        XCTAssertFalse(app.canRetryConnection)
        XCTAssertEqual(vault.counts, [1, 0])
        let requests = await server.requests
        XCTAssertTrue(requests.allSatisfy { $0.url?.host == "api.github.com" })
    }

    func testFailedSwitchPreservesAccountAndSelection() async throws {
        for denied in [true, false] {
            let defaults = try preferences()
            defaults.set("pat", forKey: "authSource")
            let vault = TestVault(reject: !denied)
            let server = LoginServer([LoginServer.device, LoginServer.success], userStatus: denied ? 401 : 200)
            let app = store(GitHubLogin(flow: server.flow(vault), storage: vault.storage), defaults: defaults)
            let before = LoginServer([])
            await app.connect { _ in (GitHubClient(token: "fixture") { try await before.send($0) }, "original") }
            app.startGitHubLogin()
            try await until { !app.signIn.busy }
            XCTAssertEqual(app.auth, .ready)
            XCTAssertEqual(app.authLabel, "original")
            XCTAssertEqual(app.authSource, .pat)
            XCTAssertEqual(defaults.string(forKey: "authSource"), "pat")
            XCTAssertEqual(vault.counts, [0, 0])
            XCTAssertEqual(app.signIn, .failed((denied ? GitHubLoginError.signInAgain : .keychain).localizedDescription))
        }
    }

    func testCancelWhileWaitingNeverFinishesSignIn() async throws {
        let vault = TestVault()
        let server = LoginServer([LoginServer.device, LoginServer.success])
        var flow = server.flow(vault)
        flow.sleep = { _ in try await Task.sleep(for: .seconds(60)) }
        let app = store(GitHubLogin(flow: flow, storage: vault.storage), defaults: try preferences())
        await app.connectOnLaunch()
        app.startGitHubLogin()
        try await until { if case .waiting = app.signIn { return true }; return false }
        app.cancelGitHubLogin()
        await Task.yield()
        XCTAssertEqual(app.signIn, .idle)
        XCTAssertEqual(app.auth, .missing(""))
        XCTAssertEqual(vault.counts, [0, 0])
        let count = await server.requests.count
        XCTAssertEqual(count, 1)
    }

    private func waitingForCode(_ clipboard: DeviceCodeClipboard, reply: String = LoginServer.success,
                                expired: Bool = false) async throws -> (AppStore, GitHubDeviceFlow.Prompt, AsyncStream<Void>.Continuation) {
        let vault = TestVault()
        let server = LoginServer([LoginServer.device, reply])
        var flow = server.flow(vault)
        if !expired { flow.now = { Date() } }
        let resume = AsyncStream<Void>.makeStream()
        flow.sleep = { _ in
            for await _ in resume.stream { break }
        }
        let login = GitHubLogin(flow: flow, storage: vault.storage)
        let app = store(login, defaults: try preferences(), clipboard: clipboard)
        await app.connectOnLaunch()
        app.startGitHubLogin()
        try await until { if case .waiting = app.signIn { return true }; return false }
        guard case .waiting(let prompt) = app.signIn else { throw GitHubLoginError.invalidResponse }
        return (app, prompt, resume.continuation)
    }

    func testVerificationCopiesOnlyOnOpenAndClearsOnCancel() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString("prior", forType: .string)
        let before = board.changeCount
        let (app, prompt, resume) = try await waitingForCode(DeviceCodeClipboard(board: board))
        defer { resume.finish() }
        XCTAssertEqual(board.changeCount, before)
        XCTAssertNil(app.deviceCodeCopied)
        var opened = 0
        app.openGitHubVerification(for: prompt) { url in
            opened += 1
            XCTAssertTrue(url.absoluteString == "https://github.com/login/device")
            XCTAssertTrue(board.string(forType: .string) == prompt.code)
            XCTAssertTrue(board.types?.contains(.init("org.nspasteboard.TransientType")) == true)
            XCTAssertTrue(board.types?.contains(.init("org.nspasteboard.ConcealedType")) == true)
        }
        XCTAssertEqual(opened, 1)
        XCTAssertEqual(app.deviceCodeCopied, true)
        app.cancelGitHubLogin()
        XCTAssertNil(app.deviceCodeCopied)
        XCTAssertTrue(board.string(forType: .string) == nil)
        let cancelled = board.changeCount
        app.openGitHubVerification(for: prompt) { _ in XCTFail() }
        XCTAssertEqual(board.changeCount, cancelled)
    }

    func testClipboardFailureStillOpensVerificationAndKeepsSelectableCode() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let clipboard = DeviceCodeClipboard(board: board, write: { _, _ in false })
        let (app, prompt, resume) = try await waitingForCode(clipboard)
        defer { app.cancelGitHubLogin(); resume.finish() }
        var didOpen = false
        app.openGitHubVerification(for: prompt) { url in didOpen = url == GitHubDeviceFlow.verificationURL }
        XCTAssertTrue(didOpen)
        XCTAssertEqual(app.deviceCodeCopied, false)
        guard case .waiting(let shown) = app.signIn else { return XCTFail() }
        XCTAssertTrue(shown == prompt)
        XCTAssertTrue(board.string(forType: .string) == nil)
    }

    func testDeviceClipboardExpiresOrIsClearedWhenSignInEnds() async throws {
        for reply in [LoginServer.success, #"{"error":"expired_token"}"#, #"{"error":"access_denied"}"#] {
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            let (app, prompt, resume) = try await waitingForCode(DeviceCodeClipboard(board: board), reply: reply)
            app.openGitHubVerification(for: prompt) { _ in }
            XCTAssertTrue(board.string(forType: .string) == prompt.code)
            resume.finish()
            try await until { !app.signIn.busy && !app.isRefreshing }
            XCTAssertTrue(board.string(forType: .string) == nil)
            XCTAssertNil(app.deviceCodeCopied)
            XCTAssertEqual(app.auth == .ready, reply == LoginServer.success)
        }
    }

    func testVerificationDoesNotOverwriteLaterCopiesOnCleanup() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let (app, prompt, resume) = try await waitingForCode(DeviceCodeClipboard(board: board))
        defer { resume.finish() }
        app.openGitHubVerification(for: prompt) { _ in }
        board.clearContents()
        board.setString("newer", forType: .string)
        let later = board.changeCount
        app.cancelGitHubLogin()
        XCTAssertEqual(board.changeCount, later)
        XCTAssertTrue(board.string(forType: .string) == "newer")
    }

    func testVerificationRejectsExpiredCodeBeforeOpening() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let (app, prompt, resume) = try await waitingForCode(DeviceCodeClipboard(board: board), expired: true)
        defer { resume.finish() }
        let prior = board.changeCount
        app.openGitHubVerification(for: prompt) { _ in XCTFail() }
        XCTAssertEqual(board.changeCount, prior)
        guard case .failed = app.signIn else { return XCTFail() }
    }

    func testCopyNoticeIsBriefAndAnotherOpenCopiesAgain() async throws {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let (app, prompt, resume) = try await waitingForCode(DeviceCodeClipboard(board: board))
        defer { app.cancelGitHubLogin(); resume.finish() }
        app.openGitHubVerification(for: prompt) { _ in }
        XCTAssertEqual(app.deviceCodeCopied, true)
        try await Task.sleep(for: .seconds(3))
        try await until { app.deviceCodeCopied == nil }
        XCTAssertTrue(board.string(forType: .string) == prompt.code)
        board.clearContents()
        app.openGitHubVerification(for: prompt) { _ in }
        XCTAssertTrue(board.string(forType: .string) == prompt.code)
        XCTAssertEqual(app.deviceCodeCopied, true)
    }

    func testStoredTokenIsUsedWithoutAnotherLoginRequest() async throws {
        let vault = TestVault(GitHubCredential(access: "stored"))
        let server = LoginServer([])
        let login = GitHubLogin(flow: server.flow(vault), storage: vault.storage)
        let restored = try await login.restore()
        let client = try XCTUnwrap(restored)
        async let first = client.whoami()
        async let second = client.whoami()
        let (one, two) = try await (first, second)
        XCTAssertEqual(one.scopes, ["project", "read:org", "repo"])
        XCTAssertEqual(two.login, "fixture-user")
        XCTAssertEqual(vault.counts, [1, 0])
        let requests = await server.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertTrue(requests.allSatisfy {
            $0.url?.host == "api.github.com" && $0.value(forHTTPHeaderField: "Authorization") == "Bearer stored"
        })
    }

    func testRevokedTokenRechecksOnceAndAsksToSignInAgain() async throws {
        let vault = TestVault(GitHubCredential(access: "fixture"))
        let server = LoginServer([], userStatus: 401)
        let login = GitHubLogin(flow: server.flow(vault), storage: vault.storage)
        let restored = try await login.restore()
        let client = try XCTUnwrap(restored)
        do {
            try await client.rerunFailedJobs(repo: "fixture/test", runID: 1)
            XCTFail()
        } catch { XCTAssertEqual(error as? GitHubLoginError, .signInAgain) }
        let requests = await server.requests
        // 원래 요청(401) + GET /user 재확인(401)만 있고, 원래 요청은 다시 보내지 않는다.
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[1].url?.path, "/user")
        XCTAssertEqual(vault.counts, [1, 0])
    }

    func testSingleUnauthorizedRequestSucceedsAfterRecheckWithoutRefreshToken() async throws {
        let vault = TestVault(GitHubCredential(access: "fixture"))
        let server = LoginServer([], firstUserStatus: 401)
        let login = GitHubLogin(flow: server.flow(vault), storage: vault.storage)
        let restored = try await login.restore()
        let client = try XCTUnwrap(restored)
        let who = try await client.whoami()
        XCTAssertEqual(who.login, "fixture-user")
        let requests = await server.requests
        // 원래 요청(401) + GET /user 재확인(200) + 원래 요청 재시도(200)
        XCTAssertEqual(requests.count, 3)
        XCTAssertTrue(requests.allSatisfy { $0.url?.path == "/user" })
        XCTAssertTrue(requests.allSatisfy { $0.url?.host == "api.github.com" })
    }

    func testWebLoginWithoutStoredSessionShowsSignInWithoutNetwork() async throws {
        let defaults = try preferences()
        defaults.set("github", forKey: "authSource")
        let vault = TestVault()
        let server = LoginServer([])
        let app = store(GitHubLogin(flow: server.flow(vault), storage: vault.storage), defaults: defaults)
        await app.connectOnLaunch()
        XCTAssertEqual(app.auth, .missing(""))
        XCTAssertTrue(app.canSignInWithGitHub)
        XCTAssertEqual(vault.counts, [1, 0])
        let count = await server.requests.count
        XCTAssertEqual(count, 0)
    }

    func testSuccessfulLegacyOptionsDoNotReadWebCredential() async throws {
        let defaults = try preferences()
        let vault = TestVault()
        let server = LoginServer([])
        let app = store(GitHubLogin(flow: server.flow(vault), storage: vault.storage), defaults: defaults)
        await app.connectOnLaunch()
        for option in [AuthSource.gh, .pat] {
            await app.useAlternative(option, resolveToken: {
                XCTAssertEqual($0, option)
                return ResolvedToken(token: "fixture", label: option.label)
            }, makeClient: { token in
                GitHubClient(token: token) { try await server.send($0) }
            }, persist: { _ in XCTFail(); return false })
            XCTAssertEqual(app.auth, .ready)
            XCTAssertEqual(app.authLabel, option.label)
            XCTAssertEqual(defaults.string(forKey: "authSource"), option.rawValue)
        }
        XCTAssertEqual(vault.counts, [0, 0])
    }

    func testInvalidPATAndFailedSaveKeepPreviousConnection() async throws {
        let defaults = try preferences()
        defaults.set("gh", forKey: "authSource")
        let old = LoginServer([])
        let app = store(nil, defaults: defaults)
        await app.connect { _ in (GitHubClient(token: "fixture") { try await old.send($0) }, "previous") }
        for status in [401, 200] {
            let server = LoginServer([], userStatus: status)
            await app.useAlternative(.pat, newPAT: " fixture ", resolveToken: { _ in XCTFail(); return nil },
                                     makeClient: { value in
                GitHubClient(token: value) { try await server.send($0) }
            }, persist: { value in
                XCTAssertEqual(status, 200)
                XCTAssertEqual(value, "fixture")
                return false
            })
            XCTAssertEqual(app.authLabel, "previous")
            XCTAssertEqual(app.authSource, .gh)
            XCTAssertEqual(defaults.string(forKey: "authSource"), "gh")
            guard case .failed = app.signIn else { return XCTFail() }
        }
    }

    func testAccountChangeInvalidatesPreviousClient() async throws {
        let vault = TestVault()
        let server = LoginServer([])
        let login = GitHubLogin(flow: server.flow(vault), storage: vault.storage)
        let old = GitHubCredential(access: "first")
        let new = GitHubCredential(access: "second")
        let (client, _) = try await login.verifyAndSave(old)
        _ = try await login.verifyAndSave(new)
        do { _ = try await client.whoami(); XCTFail() }
        catch { XCTAssertEqual(error as? GitHubLoginError, .signInAgain) }
        let count = await server.requests.count
        XCTAssertEqual(count, 2)
    }

    func testAuthorizeKeepsRefreshTokenAndExpiry() async throws {
        let server = LoginServer([LoginServer.device, LoginServer.successExpiring])
        let flow = GitHubDeviceFlow(clientID: "fixture-id", transport: { try await server.send($0) },
                                    now: { Date(timeIntervalSince1970: 1_000_000) }, sleep: { _ in })
        let credential = try await flow.authorize { _ in }
        XCTAssertEqual(credential.access, "fresh")
        XCTAssertEqual(credential.refresh, "ghr-1")
        XCTAssertEqual(credential.accessExpiresAt, Date(timeIntervalSince1970: 1_028_800))
        XCTAssertEqual(credential.refreshExpiresAt, Date(timeIntervalSince1970: 1_000_000 + 15_897_600))
    }

    func testLegacyStoredCredentialWithoutRefreshFieldsDecodes() throws {
        let legacy = try XCTUnwrap(try? JSONDecoder().decode(GitHubCredential.self,
                                                              from: Data(#"{"access":"old"}"#.utf8)))
        XCTAssertEqual(legacy.access, "old")
        XCTAssertNil(legacy.refresh)
        XCTAssertNil(legacy.accessExpiresAt)
        XCTAssertNil(legacy.refreshExpiresAt)
    }

    func testExpiredStoredSessionRefreshesBeforeRequestWithoutDeviceFlow() async throws {
        let vault = TestVault(GitHubCredential(access: "stale", refresh: "ghr-1",
                                               accessExpiresAt: Date(timeIntervalSince1970: 999_000)))
        let server = LoginServer([LoginServer.refreshSuccess])
        let login = GitHubLogin(flow: server.flow(vault), storage: vault.storage)
        let restored = try await login.restore()
        let client = try XCTUnwrap(restored)
        let who = try await client.whoami()
        XCTAssertEqual(who.login, "fixture-user")
        XCTAssertEqual(vault.counts, [1, 1])
        XCTAssertEqual(vault.savedCredential?.access, "renewed")
        XCTAssertEqual(vault.savedCredential?.refresh, "ghr-2")
        let requests = await server.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests[0].url?.absoluteString, "https://github.com/login/oauth/access_token")
        let body = String(decoding: try XCTUnwrap(requests[0].httpBody), as: UTF8.self)
        XCTAssertTrue(body.contains("grant_type=refresh_token"))
        XCTAssertTrue(body.contains("refresh_token=ghr-1"))
        XCTAssertEqual(requests[1].url?.absoluteString, "https://api.github.com/user")
        XCTAssertEqual(requests[1].value(forHTTPHeaderField: "Authorization"), "Bearer renewed")
    }

    func testUnauthorizedRequestRefreshesOnceAndRetries() async throws {
        let vault = TestVault(GitHubCredential(access: "stale", refresh: "ghr-1"))
        let server = LoginServer([LoginServer.refreshSuccess], firstUserStatus: 401)
        let login = GitHubLogin(flow: server.flow(vault), storage: vault.storage)
        let restored = try await login.restore()
        let client = try XCTUnwrap(restored)
        let who = try await client.whoami()
        XCTAssertEqual(who.login, "fixture-user")
        let requests = await server.requests
        XCTAssertEqual(requests.count, 3)
        XCTAssertEqual(requests[0].value(forHTTPHeaderField: "Authorization"), "Bearer stale")
        XCTAssertEqual(requests[1].url?.absoluteString, "https://github.com/login/oauth/access_token")
        XCTAssertEqual(requests[2].value(forHTTPHeaderField: "Authorization"), "Bearer renewed")
    }

    func testBadRefreshTokenAsksToSignInAgainWithoutSaving() async throws {
        let vault = TestVault(GitHubCredential(access: "stale", refresh: "bad",
                                               accessExpiresAt: Date(timeIntervalSince1970: 999_000)))
        let server = LoginServer([#"{"error":"bad_refresh_token"}"#])
        let login = GitHubLogin(flow: server.flow(vault), storage: vault.storage)
        let restored = try await login.restore()
        let client = try XCTUnwrap(restored)
        do { _ = try await client.whoami(); XCTFail() }
        catch { XCTAssertEqual(error as? GitHubLoginError, .signInAgain) }
        XCTAssertEqual(vault.counts, [1, 0])
        let requestCount = await server.requests.count
        XCTAssertEqual(requestCount, 1)
    }

    func testExpiredStoredSessionRefreshesOnLaunch() async throws {
        let defaults = try preferences()
        defaults.set("github", forKey: "authSource")
        let vault = TestVault(GitHubCredential(access: "stale", refresh: "ghr-1",
                                               accessExpiresAt: Date(timeIntervalSince1970: 999_000)))
        let server = LoginServer([LoginServer.refreshSuccess])
        let app = store(GitHubLogin(flow: server.flow(vault), storage: vault.storage), defaults: defaults)
        await app.connectOnLaunch()
        XCTAssertEqual(app.auth, .ready)
        XCTAssertEqual(vault.counts, [1, 1])
        let requests = await server.requests
        XCTAssertTrue(requests.filter { $0.url?.host == "github.com" }.allSatisfy {
            $0.url?.absoluteString == "https://github.com/login/oauth/access_token"
        })
    }
}
