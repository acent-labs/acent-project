import XCTest
@testable import ACENTProjectCore

private final class CacheVault: @unchecked Sendable {
    private let lock = NSLock()
    private var saved: GitHubCredential?
    init(_ value: GitHubCredential?) { saved = value }
    var storage: GitHubLoginStorage {
        GitHubLoginStorage(read: { self.lock.withLock { self.saved } },
                           write: { value in self.lock.withLock { self.saved = value } },
                           delete: { self.lock.withLock { self.saved = nil } })
    }
}

private actor CacheServer {
    private var pauseUser = false
    private var resume: CheckedContinuation<Void, Never>?
    private var failure: URLError?
    private var userStatus = 200
    private(set) var userHits = 0
    var projectTitle = "Cached Board"
    var issueTitle = "Cached Issue"

    func pauseWhoAmI() { pauseUser = true }

    func releaseWhoAmI() {
        pauseUser = false
        resume?.resume()
        resume = nil
    }

    func fail(_ code: URLError.Code) { failure = URLError(code) }
    func reject() { userStatus = 401 }
    func recover() { failure = nil; userStatus = 200 }

    func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        if let failure { throw failure }
        if url.path == "/user" {
            userHits += 1
            if pauseUser {
                await withCheckedContinuation { resume = $0 }
            }
            let status = userStatus
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil,
                                                         headerFields: ["X-OAuth-Scopes": "project, read:org, repo"]))
            if status == 401 { return (Data(#"{"message":"Bad credentials"}"#.utf8), response) }
            return (Data(#"{"login":"fixture-user","name":"Fixture User","avatar_url":"https://avatars.githubusercontent.com/u/1?v=4"}"#.utf8), response)
        }
        let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                                     headerFields: ["X-OAuth-Scopes": "project, read:org, repo"]))
        if url.path == "/user/repos" { return (Data("[]".utf8), response) }
        if url.path.hasPrefix("/repos/") {
            let issue = """
            [{"id":11,"number":7,"title":"\(issueTitle)","body":"body","state":"open","html_url":"https://github.com/acent-labs/acent-project/issues/7","updated_at":"2026-12-01T00:00:00Z","repository_url":"https://api.github.com/repos/acent-labs/acent-project","labels":[],"assignees":[],"comments":0}]
            """
            return (Data(issue.utf8), response)
        }
        let payload = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any]
        let query = payload?["query"] as? String ?? ""
        let data: [String: Any]
        switch query {
        case Q.viewer:
            data = ["viewer": ["id": "id", "login": "fixture-user", "organizations": ["nodes": [["id": "org1", "login": "acent-labs"]]]]]
        case Q.viewerRepos:
            data = ["viewer": ["repositories": ["nodes": []]]]
        case Q.projects:
            data = ["viewer": ["organizations": ["nodes": []], "projectsV2": ["nodes": [[
                "id": "PVT_1", "number": 1, "title": projectTitle, "closed": false,
                "url": "https://github.com/orgs/acent-labs/projects/1",
                "repositories": ["nodes": []], "items": ["totalCount": 1]
            ]]]]]
        case Q.projectDetail:
            data = ["node": [
                "id": "PVT_1", "number": 1, "title": projectTitle, "closed": false,
                "url": "https://github.com/orgs/acent-labs/projects/1",
                "owner": ["login": "acent-labs"],
                "repositories": ["nodes": []],
                "fields": ["nodes": []],
                "items": ["nodes": [], "totalCount": 0]
            ]]
        case Q.dashboard:
            data = ["review": ["issueCount": 1], "mine": ["issueCount": 0], "assigned": ["issueCount": 0]]
        default:
            if query.contains("search") || query.contains("issueCount") {
                data = ["review": ["issueCount": 1, "nodes": []], "mine": ["issueCount": 0, "nodes": []], "assigned": ["issueCount": 0, "nodes": []]]
            } else {
                throw URLError(.badURL)
            }
        }
        return (try JSONSerialization.data(withJSONObject: ["data": data]), response)
    }

    nonisolated func flow(_ vault: CacheVault) -> GitHubDeviceFlow {
        GitHubDeviceFlow(clientID: "fixture-id", transport: { try await self.send($0) },
                         now: { Date() }, sleep: { _ in })
    }
}

@MainActor
final class WorkspaceCacheTests: XCTestCase {
    private func directory() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cache-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func preferences() throws -> UserDefaults {
        let key = "test.acent-project.cache.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: key))
        addTeardownBlock { defaults.removePersistentDomain(forName: key) }
        defaults.set("github", forKey: "authSource")
        return defaults
    }

    private func sampleIssue() -> DeskIssue {
        DeskIssue(id: "I_1", createdParent: nil,
                  repository: DeskIssue.Repository(id: "R_1", nameWithOwner: "acent-labs/acent-project", isArchived: false, viewerPermission: "WRITE"),
                  number: 7, title: "Cached Issue", body: "body",
                  url: URL(string: "https://github.com/acent-labs/acent-project/issues/7")!,
                  state: "OPEN", updatedAt: "2026-12-01T00:00:00Z", author: OptLoginNode(login: "june"),
                  labels: Conn(nodes: [IssueOption(id: "L1", name: "bug", color: "ff0000")], pageInfo: nil, totalCount: 1),
                  assignees: Conn(nodes: [], pageInfo: nil, totalCount: 0),
                  milestone: nil, comments: CountNode(totalCount: 2), locked: false,
                  viewerCanUpdate: true, viewerCanAssign: true, viewerCanLabel: true,
                  viewerCanSetMilestone: true, viewerCanClose: true, viewerCanReopen: false)
    }

    private func sampleProject(id: String, title: String) -> Project {
        var work = Work(placeholder: "\(id)-item", title: title, kind: .issue)
        work.repo = "acent-labs/acent-project"
        work.number = 7
        let item = PItem(id: "\(id)-item", type: "ISSUE", work: work, updated: Date(timeIntervalSince1970: 1),
                         single: [:], dates: [:], iters: [:])
        return Project(id: id, number: 1, title: title, desc: "", url: nil, closed: false, owner: "acent-labs",
                       repos: ["acent-labs/acent-project"], fields: [], items: [item], viewerCanUpdate: true,
                       loadedAt: Date(timeIntervalSince1970: 2))
    }

    private func sampleCache(login: String = "fixture-user") -> WorkspaceCache {
        let project = sampleProject(id: "PVT_1", title: "Cached Board")
        let summary = ProjectSummary(id: "PVT_1", number: 1, title: "Cached Board", desc: "", url: nil, closed: false,
                                     updated: nil, itemCount: 1, repos: ["acent-labs/acent-project"], owner: "acent-labs")
        let repo = Repo(canCreateIssue: true, id: "R_1", name: "acent-project", nwo: "acent-labs/acent-project",
                        owner: "acent-labs", desc: "", url: nil, isPrivate: true, isArchived: false, isFork: false,
                        stars: 1, pushed: nil, language: "Swift", branch: "main", ci: "SUCCESS",
                        openIssues: 1, openPRs: 0, topics: [])
        var dashWork = Work(placeholder: "PR_1", title: "Review me", kind: .pr)
        dashWork.repo = "acent-labs/acent-project"
        dashWork.number = 3
        return WorkspaceCache(
            login: login, displayName: "Fixture User",
            avatarURL: URL(string: "https://avatars.githubusercontent.com/u/1?v=4"),
            authLabel: "GitHub", scopes: ["project"],
            orgs: [CachedOrg(OrgNode(id: "org1", login: "acent-labs"))],
            projects: [CachedProjectSummary(summary)],
            repos: [CachedRepo(repo)],
            dashboard: CachedDashboard(Dashboard(review: SearchResult(count: 1, items: [dashWork]),
                                                 mine: SearchResult(count: 0, items: []),
                                                 assigned: SearchResult(count: 0, items: []))),
            boards: [CachedProject(project)],
            boardOrder: ["PVT_1"],
            issues: CachedIssuePage(rows: [sampleIssue()], more: false, filter: IssueFilter(), organization: nil),
            section: "project:PVT_1"
        )
    }

    func testCacheRoundTripKeepsProjectsBoardsOrgsIssuesAndDashboard() throws {
        let dir = directory()
        let cache = sampleCache()
        WorkspaceCacheStore.save(cache, directory: dir)
        let loaded = try XCTUnwrap(WorkspaceCacheStore.load(login: "fixture-user", directory: dir))
        XCTAssertEqual(loaded.schemaVersion, 1)
        XCTAssertEqual(loaded.login, "fixture-user")
        XCTAssertEqual(loaded.orgs.map(\.login), ["acent-labs"])
        XCTAssertEqual(loaded.projects.map(\.title), ["Cached Board"])
        XCTAssertEqual(loaded.repos.map(\.nwo), ["acent-labs/acent-project"])
        XCTAssertEqual(loaded.dashboard?.review.items.first?.title, "Review me")
        XCTAssertEqual(loaded.boards.first?.items.first?.work.title, "Cached Board")
        XCTAssertEqual(loaded.issues?.rows.first?.title, "Cached Issue")
        XCTAssertEqual(loaded.section, "project:PVT_1")
        let json = try String(contentsOf: WorkspaceCacheStore.url(login: "fixture-user", directory: dir), encoding: .utf8)
        XCTAssertFalse(json.contains("token"))
        XCTAssertFalse(json.contains("Bearer"))
        XCTAssertFalse(json.contains("refresh"))
        XCTAssertFalse(json.contains("ghu_"))
        XCTAssertFalse(json.contains("ghp_"))
    }

    func testSchemaMismatchAndCorruptJSONAreIgnored() throws {
        let dir = directory()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = WorkspaceCacheStore.url(login: "fixture-user", directory: dir)
        var cache = sampleCache()
        cache.schemaVersion = 99
        try JSONEncoder().encode(cache).write(to: url)
        XCTAssertNil(WorkspaceCacheStore.load(login: "fixture-user", directory: dir))
        try Data("{not-json".utf8).write(to: url)
        XCTAssertNil(WorkspaceCacheStore.load(login: "fixture-user", directory: dir))
        try Data("{}".utf8).write(to: url)
        XCTAssertNil(WorkspaceCacheStore.load(login: "fixture-user", directory: dir))
    }

    func testBoardCacheKeepsMostRecentEight() {
        let dir = directory()
        var cache = sampleCache()
        cache.boards = (1...10).map { CachedProject(sampleProject(id: "PVT_\($0)", title: "Board \($0)")) }
        cache.boardOrder = (1...10).map { "PVT_\($0)" }
        WorkspaceCacheStore.save(cache, directory: dir)
        let loaded = WorkspaceCacheStore.load(login: "fixture-user", directory: dir)
        XCTAssertEqual(loaded?.boards.map(\.id), (3...10).map { "PVT_\($0)" })
        XCTAssertEqual(loaded?.boardOrder, (3...10).map { "PVT_\($0)" })
    }

    func testSanitizedLoginCannotEscapeCacheDirectory() {
        XCTAssertEqual(WorkspaceCacheStore.sanitizedLogin("June/../Admin"), "june----admin")
        let url = WorkspaceCacheStore.url(login: "June/../Admin", directory: directory())
        XCTAssertEqual(url.lastPathComponent, "workspace-cache-june----admin.json")
    }

    private func makeStore(defaults: UserDefaults, cache: URL, vault: CacheVault, server: CacheServer) -> AppStore {
        let snapshot = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: snapshot) }
        let login = GitHubLogin(flow: server.flow(vault), storage: vault.storage)
        return AppStore(snapshotURL: snapshot, authDefaults: defaults, githubLogin: login, cacheDirectory: cache)
    }

    private func until(_ condition: () -> Bool) async throws {
        for _ in 0..<400 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTFail("조건이 충족되지 않았습니다.")
    }

    func testLaunchHydratesCacheBeforeWhoAmIAndRefreshesInBackground() async throws {
        let defaults = try preferences()
        let cacheDir = directory()
        WorkspaceCacheStore.save(sampleCache(), directory: cacheDir)
        defaults.set("fixture-user", forKey: WorkspaceCacheStore.lastLoginKey)
        let vault = CacheVault(GitHubCredential(access: "fixture-secret-token"))
        let server = CacheServer()
        await server.pauseWhoAmI()
        let app = makeStore(defaults: defaults, cache: cacheDir, vault: vault, server: server)
        let launch = Task { await app.connectOnLaunch() }
        try await until { app.showsCachedWorkspace && app.projects?.first?.title == "Cached Board" }
        XCTAssertEqual(app.auth, .checking)
        XCTAssertEqual(app.login, "fixture-user")
        XCTAssertEqual(app.orgs.map(\.login), ["acent-labs"])
        XCTAssertEqual(app.dash?.review.count, 1)
        XCTAssertEqual(app.displayedProject("PVT_1")?.title, "Cached Board")
        XCTAssertEqual(app.issues?.rows.first?.title, "Cached Issue")
        XCTAssertEqual(app.section, .project("PVT_1"))
        await server.releaseWhoAmI()
        await launch.value
        XCTAssertEqual(app.auth, .ready)
        XCTAssertEqual(app.projects?.first?.title, "Cached Board")
        await app.flushWorkspaceCache()
        let saved = try XCTUnwrap(WorkspaceCacheStore.load(login: "fixture-user", directory: cacheDir))
        XCTAssertEqual(saved.login, "fixture-user")
        let json = try String(contentsOf: WorkspaceCacheStore.url(login: "fixture-user", directory: cacheDir), encoding: .utf8)
        XCTAssertFalse(json.contains("fixture-secret-token"))
    }

    func testOfflineLaunchKeepsHydratedCacheAndReconnects() async throws {
        let defaults = try preferences()
        let cacheDir = directory()
        WorkspaceCacheStore.save(sampleCache(), directory: cacheDir)
        defaults.set("fixture-user", forKey: WorkspaceCacheStore.lastLoginKey)
        let vault = CacheVault(GitHubCredential(access: "fixture"))
        let server = CacheServer()
        await server.fail(.notConnectedToInternet)
        let app = makeStore(defaults: defaults, cache: cacheDir, vault: vault, server: server)
        app.reconnectSleep = { _ in
            await server.recover()
        }
        await app.connectOnLaunch()
        guard case .disconnected = app.auth else { return XCTFail("\(app.auth)") }
        XCTAssertEqual(app.login, "fixture-user")
        XCTAssertEqual(app.projects?.first?.title, "Cached Board")
        XCTAssertEqual(app.displayedProject("PVT_1")?.items.count, 1)
        XCTAssertTrue(app.showsCachedWorkspace)
        try await until { app.auth == .ready }
        XCTAssertEqual(app.login, "fixture-user")
    }

    func testUnauthorizedLaunchClearsCacheAndShowsSignIn() async throws {
        let defaults = try preferences()
        let cacheDir = directory()
        WorkspaceCacheStore.save(sampleCache(), directory: cacheDir)
        defaults.set("fixture-user", forKey: WorkspaceCacheStore.lastLoginKey)
        let vault = CacheVault(GitHubCredential(access: "fixture"))
        let server = CacheServer()
        await server.reject()
        let app = makeStore(defaults: defaults, cache: cacheDir, vault: vault, server: server)
        app.reconnectSleep = { _ in XCTFail("토큰 거부에는 자동 재시도를 하지 않는다") }
        await app.connectOnLaunch()
        XCTAssertEqual(app.auth, .missing(GitHubLoginError.signInAgain.localizedDescription))
        XCTAssertEqual(app.login, "")
        XCTAssertNil(app.projects)
        XCTAssertFalse(app.showsCachedWorkspace)
        XCTAssertNil(WorkspaceCacheStore.load(login: "fixture-user", directory: cacheDir))
    }

    func testLogoutDeletesAccountCache() async throws {
        let defaults = try preferences()
        let cacheDir = directory()
        WorkspaceCacheStore.save(sampleCache(), directory: cacheDir)
        defaults.set("fixture-user", forKey: WorkspaceCacheStore.lastLoginKey)
        let vault = CacheVault(GitHubCredential(access: "fixture"))
        let server = CacheServer()
        let app = makeStore(defaults: defaults, cache: cacheDir, vault: vault, server: server)
        await app.connectOnLaunch()
        XCTAssertEqual(app.auth, .ready)
        await app.flushWorkspaceCache()
        XCTAssertNotNil(WorkspaceCacheStore.load(login: "fixture-user", directory: cacheDir))
        await app.logout()
        XCTAssertEqual(app.auth, .missing(""))
        XCTAssertNil(WorkspaceCacheStore.load(login: "fixture-user", directory: cacheDir))
        XCTAssertNil(defaults.string(forKey: WorkspaceCacheStore.lastLoginKey))
    }

    func testAccountSwitchDoesNotKeepPreviousCacheInMemory() async throws {
        let defaults = try preferences()
        let cacheDir = directory()
        WorkspaceCacheStore.save(sampleCache(), directory: cacheDir)
        defaults.set("fixture-user", forKey: WorkspaceCacheStore.lastLoginKey)
        let vault = CacheVault(GitHubCredential(access: "fixture"))
        let server = CacheServer()
        let app = makeStore(defaults: defaults, cache: cacheDir, vault: vault, server: server)
        await app.connectOnLaunch()
        XCTAssertEqual(app.login, "fixture-user")
        await app.logout()
        XCTAssertTrue(app.projectCache.isEmpty)
        XCTAssertNil(app.projects)
        XCTAssertNil(WorkspaceCacheStore.load(login: "fixture-user", directory: cacheDir))
    }
}
