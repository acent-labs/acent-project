import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

private actor OrganizationServer {
    enum Mode {
        case hidden, mixed, metadata, denied, empty, lostViewer, repeated, paused, noProjects, missingMetadata
        case nullProjects, repeatedMetadata, partialOwner, warningOnly
    }

    let mode: Mode
    let started = XCTestExpectation(description: "Direct organization query")
    let resume = AsyncStream<Void>.makeStream()
    private(set) var queried: [String] = []
    private(set) var metadataPages: [Int] = []
    private(set) var details: [String] = []
    private var appRepository: String?

    func setAppRepository(_ name: String) { appRepository = name }

    init(_ mode: Mode) { self.mode = mode }

    nonisolated var client: GitHubClient {
        GitHubClient(token: "") { try await self.respond($0) }
    }

    private func page(_ rows: [[String: Any]], next: String? = nil) -> [String: Any] {
        ["nodes": rows, "pageInfo": ["hasNextPage": next != nil, "endCursor": next ?? ""] as [String: Any]]
    }

    private func project(_ id: String, closed: Bool = false) -> [String: Any] {
        let login = id == "mine" ? "tester" : id == "existing" ? "listed" : "acent-labs"
        return ["id": id, "number": 1, "title": id, "closed": closed, "url": "https://example.org/project",
                "fields": page([]), "repositories": page([]), "items": ["nodes": [], "totalCount": 0],
                "owner": ["login": login], "viewerCanUpdate": false]
    }

    private func repo(_ id: String, _ owner: String, organization: Bool = true) -> [String: Any] {
        ["id": id, "name": id, "nameWithOwner": owner + "/" + id, "url": "https://example.org/repo",
         "owner": ["login": owner, "__typename": organization ? "Organization" : "User", "id": owner.lowercased()],
         "isPrivate": true, "isArchived": false, "isFork": false, "stargazerCount": 0,
         "issues": ["totalCount": 0], "pullRequests": ["totalCount": 0], "repositoryTopics": page([])]
    }

    private func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        func respond(_ body: Any, more: Bool = false) throws -> (Data, URLResponse) {
            let headers = more ? ["Link": #"<https://api.github.com/user/repos?page=2>; rel="next""#] : [:]
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: headers))
            return (try JSONSerialization.data(withJSONObject: body), response)
        }
        if url.path == "/user" { return try respond(["login": "tester"]) }
        if url.path == "/user/repos" {
            XCTAssertEqual(request.httpMethod, "GET")
            let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "page" }?.value
            let page = Int(value ?? "1") ?? 0
            metadataPages.append(page)
            if mode == .empty { return try respond([]) }
            if mode == .missingMetadata { throw URLError(.notConnectedToInternet) }
            if page == 1 || mode == .repeatedMetadata {
                if page > 2 { XCTFail("Repeated metadata page requested again"); throw URLError(.badServerResponse) }
                return try respond([["id": 1, "owner": ["login": "other", "type": "User"]]], more: true)
            }
            return try respond([["id": 2, "owner": ["login": "acent-labs", "type": "Organization", "node_id": "org"]]])
        }
        XCTAssertEqual(url.path, "/graphql")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        let variables = try XCTUnwrap(body["variables"] as? [String: Any])
        let query = try XCTUnwrap(body["query"] as? String)
        let after = variables["after"] as? String
        let data: [String: Any]
        switch query {
        case Q.viewer:
            data = ["viewer": ["login": "tester", "id": "me", "organizations": page(mode == .mixed ? [["login": "listed", "id": "listed"]] : [])]]
        case Q.dashboard:
            let empty = ["issueCount": 0]
            data = ["review": empty, "mine": empty, "assigned": empty]
        case Q.viewerRepos:
            if let appRepository {
                var item = repo(appRepository, "acent-labs")
                item["id"] = "R_kgDOWSmMLQ"
                return try respond(["data": ["viewer": ["repositories": page([item])]]])
            }
            if mode == .metadata { return try respond(["errors": [["message": "restricted repository field"]]]) }
            if mode == .partialOwner || mode == .warningOnly {
                var nodes: [Any] = [repo("one", "listed")]
                if mode == .partialOwner { nodes.append(NSNull()) }
                var body: [String: Any] = ["data": ["viewer": ["repositories": ["nodes": nodes]]]]
                if mode == .warningOnly { body["errors"] = [["message": "restricted repository field"]] }
                return try respond(body)
            }
            var rows = [repo("one", "other", organization: false)]
            if mode == .mixed { rows.append(repo("two", "Listed")) }
            let repos = after == nil ? page(rows, next: "next") : page([repo("three", "acent-labs"), repo("four", "ACENT-LABS")])
            let noRows = mode == .empty || mode == .missingMetadata || mode == .repeatedMetadata
            data = ["viewer": ["repositories": noRows ? page([]) : repos]]
        case Q.orgRepos:
            data = ["organization": ["repositories": page([])]]
        case Q.projects:
            if mode == .lostViewer { return try respond(["errors": [["message": "viewer unavailable"]]]) }
            let listed: [String: Any] = ["login": "listed", "id": "listed", "projectsV2": page([project("existing")])]
            let restricted: [String: Any] = ["login": "acent-labs", "id": "org", "projectsV2": NSNull()]
            let organizations = [.mixed, .partialOwner, .warningOnly].contains(mode) ? [listed] : mode == .nullProjects ? [restricted] : []
            data = ["viewer": ["organizations": page(organizations),
                               "projectsV2": page(mode == .mixed || mode == .denied ? [project("mine")] : [])]]
        case Q.orgProjects:
            let name = try XCTUnwrap(variables["login"] as? String)
            queried.append(name)
            XCTAssertEqual(name, "acent-labs")
            if mode == .paused {
                started.fulfill()
                for await _ in resume.stream { break }
            }
            if mode == .denied {
                return try respond(["data": ["organization": NSNull()], "errors": [["message": "Forbidden"]]])
            }
            let projects = mode == .noProjects ? page([]) : page([project("acent os")], next: "next")
            data = ["organization": ["id": "org", "login": "acent-labs", "projectsV2": projects]]
        case Q.moreOrgProjects:
            XCTAssertEqual(variables["id"] as? String, "org")
            XCTAssertEqual(after, "next")
            data = ["node": ["id": "org", "login": "acent-labs",
                             "projectsV2": page([project("acent os"), project("ACENT Project"), project("closed", closed: true)],
                                                next: mode == .repeated ? "next" : nil)]]
        case Q.projectDetail:
            let id = try XCTUnwrap(variables["id"] as? String)
            details.append(id)
            data = ["node": project(id)]
        default:
            XCTFail("Unexpected request")
            throw URLError(.badURL)
        }
        return try respond(["data": data])
    }
}

@MainActor
final class OrganizationDiscoveryTests: XCTestCase {
    private func makeStore() -> AppStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return AppStore(snapshotURL: url)
    }

    func testHiddenMembershipStillLoadsOpenOrganizationProjects() async {
        let store = makeStore()
        let server = OrganizationServer(.hidden)
        await store.connect { _ in (server.client, "fixture") }
        XCTAssertEqual(store.auth, .ready)
        XCTAssertNil(store.scopes)
        XCTAssertEqual(store.repos?.count, 3)
        XCTAssertEqual(store.orgs.map(\.login), ["acent-labs"])
        XCTAssertEqual(store.homeProjects.map(\.id), ["acent os", "ACENT Project"])
        XCTAssertEqual(store.homeProjects.map(\.project.owner), ["acent-labs", "acent-labs"])
        XCTAssertEqual(store.projects?.count, 3)
        XCTAssertTrue(store.homeWarnings.isEmpty)
        let queries = await server.queried
        let details = await server.details
        let metadataPages = await server.metadataPages
        XCTAssertEqual(queries, ["acent-labs"])
        XCTAssertTrue(metadataPages.isEmpty)
        XCTAssertEqual(details.sorted(), ["ACENT Project", "acent os"])
        XCTAssertTrue(store.homeProjects.allSatisfy { !store.canEditFields($0.project) })
    }

    func testRepositoryRefreshKeepsSelectionAndPreferencesThroughRollback() async throws {
        let suite = "test.acent-project.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: url)
        }
        let original = "acent-labs/git-desk"
        let renamed = "acent-labs/acent-project"
        defaults.set([original], forKey: "favorites")
        let home = HomePreferences(account: "tester", defaults: defaults)
        home.filter.repo = original
        home.save(name: "Watch")
        let originalData = try XCTUnwrap(defaults.data(forKey: "projectHome.tester"))
        let server = OrganizationServer(.hidden)
        await server.setAppRepository("git-desk")
        let store = AppStore(snapshotURL: url, authDefaults: defaults, githubLogin: nil)
        await store.connect { _ in (server.client, "fixture") }
        store.selectedRepo = original
        store.home.open(try XCTUnwrap(store.home.views.first).filter)
        for (name, expected) in [("acent-project", renamed), ("git-desk", original)] {
            await server.setAppRepository(name)
            await store.refreshAll()
            XCTAssertEqual(store.selectedRepo, expected)
            XCTAssertEqual(store.favorites, [expected])
            XCTAssertEqual(store.home.filter.repo, expected)
            XCTAssertEqual(store.home.views.first?.filter.repo, expected)
            XCTAssertEqual(defaults.stringArray(forKey: "favorites"), [original])
            XCTAssertEqual(defaults.data(forKey: "projectHome.tester"), originalData)
        }
    }

    func testCombinesPersonalMembershipAndRepositoryOwnersWithoutDuplicates() async {
        let store = makeStore()
        let server = OrganizationServer(.mixed)
        await store.connect { _ in (server.client, "fixture") }
        await store.refreshAll()
        let queries = await server.queried
        XCTAssertEqual(queries, ["acent-labs", "acent-labs"])
        XCTAssertEqual(store.orgs.map(\.login), ["listed", "acent-labs"])
        XCTAssertEqual(store.projects?.map(\.owner), ["tester", "listed", "acent-labs", "acent-labs", "acent-labs"])
        XCTAssertEqual(store.homeProjects.count, 4)
        XCTAssertTrue(store.homeWarnings.isEmpty)
    }

    func testPartialRepositoryPagesSupplementVisibleOwnersFromMetadata() async {
        for mode in [OrganizationServer.Mode.partialOwner, .warningOnly] {
            let store = makeStore()
            let server = OrganizationServer(mode)
            await store.connect { _ in (server.client, "fixture") }
            let pages = await server.metadataPages
            let queried = await server.queried
            XCTAssertEqual(pages, [1, 2])
            XCTAssertEqual(queried, ["acent-labs"])
            XCTAssertEqual(store.homeProjects.count, 3)
            XCTAssertEqual(store.repos?.count, 1)
        }
    }

    func testRepositoryMetadataRecoverableWithoutPullRequestFields() async {
        let store = makeStore()
        let server = OrganizationServer(.metadata)
        await store.connect { _ in (server.client, "fixture") }
        let metadataPages = await server.metadataPages
        let queries = await server.queried
        XCTAssertEqual(metadataPages, [1, 2])
        XCTAssertEqual(queries, ["acent-labs"])
        XCTAssertNotNil(store.reposError)
        XCTAssertEqual(store.orgs.map(\.login), ["acent-labs"])
        XCTAssertEqual(store.homeProjects.count, 2)
        XCTAssertNil(store.projectsError)
    }

    func testDirectQueryStillRunsWhenViewerProjectsFail() async {
        let store = makeStore()
        let server = OrganizationServer(.lostViewer)
        await store.connect { _ in (server.client, "fixture") }
        XCTAssertEqual(store.orgs.map(\.login), ["acent-labs"])
        XCTAssertEqual(store.homeProjects.count, 2)
        XCTAssertNotNil(store.projectsError)
    }

    func testNullNestedProjectsAreRetriedByOrganizationLogin() async {
        let store = makeStore()
        let server = OrganizationServer(.nullProjects)
        await store.connect { _ in (server.client, "fixture") }
        let queries = await server.queried
        XCTAssertEqual(queries, ["acent-labs"])
        XCTAssertEqual(store.orgs.count, 1)
        XCTAssertEqual(store.homeProjects.count, 2)
        XCTAssertNil(store.projectsError)
    }

    func testRepeatedMetadataPageStopsDiscovery() async {
        let store = makeStore()
        let server = OrganizationServer(.repeatedMetadata)
        await store.connect { _ in (server.client, "fixture") }
        let pages = await server.metadataPages
        XCTAssertEqual(pages, [1, 2])
        XCTAssertTrue(store.orgs.isEmpty)
        XCTAssertNotNil(store.projectsError)
    }

    func testDeniedOrganizationKeepsPersonalProjectsAndWarns() async {
        let store = makeStore()
        let server = OrganizationServer(.denied)
        await store.connect { _ in (server.client, "fixture") }
        XCTAssertEqual(store.homeProjects.map(\.id), ["mine"])
        XCTAssertFalse(store.homeWarnings.isEmpty)
        XCTAssertNotNil(store.projectsError)
    }

    func testEmptyOrganizationIsNotAnAuthorizationFailure() async {
        let store = makeStore()
        let server = OrganizationServer(.noProjects)
        await store.connect { _ in (server.client, "fixture") }
        XCTAssertEqual(store.orgs.map(\.login), ["acent-labs"])
        XCTAssertEqual(store.projects?.count, 0)
        XCTAssertNil(store.projectsError)
    }

    func testDiscoveryFailureDoesNotMasqueradeAsAnEmptyAccount() async {
        let store = makeStore()
        let server = OrganizationServer(.missingMetadata)
        await store.connect { _ in (server.client, "fixture") }
        XCTAssertTrue(store.homeProjects.isEmpty)
        XCTAssertNotNil(store.projectsError)
        XCTAssertFalse(store.homeWarnings.isEmpty)
    }

    func testRepeatedOrganizationCursorRetainsLoadedPages() async {
        let store = makeStore()
        let server = OrganizationServer(.repeated)
        await store.connect { _ in (server.client, "fixture") }
        XCTAssertEqual(store.homeProjects.count, 2)
        XCTAssertNotNil(store.projectsError)
    }

    func testPreviousConnectionCannotPublishLateOrganizationResults() async {
        let store = makeStore()
        let old = OrganizationServer(.paused)
        let next = OrganizationServer(.empty)
        let pending = Task { await store.connect { _ in (old.client, "fixture") } }
        await fulfillment(of: [old.started], timeout: 5)
        await store.connect { _ in (next.client, "replacement") }
        old.resume.continuation.yield()
        await pending.value
        XCTAssertEqual(store.authLabel, "replacement")
        XCTAssertTrue(store.orgs.isEmpty)
        XCTAssertEqual(store.projects?.count, 0)
        XCTAssertTrue(store.projectCache.isEmpty)
        XCTAssertTrue(store.snapshots.isEmpty)
        XCTAssertNil(store.projectsError)
    }
}
