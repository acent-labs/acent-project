import XCTest
@testable import ACENTProject

private actor AppTokenServer {
    enum Mode { case publicOnly, viewerFails, unreadable, listingFails, failingBatch }

    let mode: Mode
    private(set) var listedPages: [Int] = []
    private(set) var hydrated: [[String]] = []
    private(set) var organizations: [String] = []

    init(_ mode: Mode) { self.mode = mode }

    nonisolated var client: GitHubClient {
        GitHubClient(webToken: { "fixture" }, transport: { try await self.respond($0) })
    }

    nonisolated var token: GitHubClient {
        GitHubClient(token: "fixture") { try await self.respond($0) }
    }

    private func page(_ rows: [Any]) -> [String: Any] {
        ["nodes": rows, "pageInfo": ["hasNextPage": false, "endCursor": ""] as [String: Any]]
    }

    static let repositories: [(id: String, owner: String, name: String, organization: Bool, isPrivate: Bool)] = [
        ("R_open", "acent-labs", "open", true, false),
        ("R_os", "acent-labs", "acent-os", true, true),
        ("R_notes", "tester", "notes", false, true),
        ("R_site", "tester", "site", false, false),
    ]

    private var listed: [(id: String, owner: String, name: String, organization: Bool, isPrivate: Bool)] {
        Self.repositories + (mode == .failingBatch ? (0..<150).map { ("R_x\($0)", "acent-labs", "x\($0)", true, true) } : [])
    }

    private func repo(_ id: String) -> [String: Any] {
        let r = listed.first { $0.id == id }!
        return ["id": r.id, "name": r.name, "nameWithOwner": "\(r.owner)/\(r.name)", "url": "https://example.org/repo",
                "owner": ["login": r.owner, "__typename": r.organization ? "Organization" : "User"],
                "isPrivate": r.isPrivate, "isArchived": false, "isFork": false, "stargazerCount": 0,
                "hasIssuesEnabled": true, "viewerCanCreateIssues": true,
                "issues": ["totalCount": 0], "pullRequests": ["totalCount": 0], "repositoryTopics": page([])]
    }

    private func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        func reply(_ body: Any) throws -> (Data, URLResponse) {
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (try JSONSerialization.data(withJSONObject: body), response)
        }
        if url.path == "/user" { return try reply(["login": "tester"]) }
        if url.path == "/user/repos" {
            let value = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "page" }?.value
            listedPages.append(Int(value ?? "") ?? 0)
            if mode == .listingFails { throw URLError(.notConnectedToInternet) }
            return try reply(listed.enumerated().map { index, r in
                ["id": index + 1, "node_id": r.id, "full_name": "\(r.owner)/\(r.name)",
                 "owner": ["login": r.owner, "type": r.organization ? "Organization" : "User"]] as [String: Any]
            })
        }
        XCTAssertEqual(url.path, "/graphql")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        let variables = try XCTUnwrap(body["variables"] as? [String: Any])
        let data: [String: Any]
        switch try XCTUnwrap(body["query"] as? String) {
        case Q.viewer:
            data = ["viewer": ["login": "tester", "id": "me", "organizations": page([])]]
        case Q.dashboard:
            let empty = ["issueCount": 0]
            data = ["review": empty, "mine": empty, "assigned": empty]
        case Q.viewerRepos:
            if mode == .viewerFails { return try reply(["errors": [["message": "Something went wrong"]]]) }
            var nodes: [Any] = [repo("R_open"), repo("R_site")]
            if mode == .unreadable { nodes.append(["id": "R_broken", "nameWithOwner": "tester/broken"]) }
            data = ["viewer": ["repositories": page(nodes)]]
        case Q.repoNodes:
            let ids = try XCTUnwrap(variables["ids"] as? [String])
            XCTAssertLessThanOrEqual(ids.count, 100)
            hydrated.append(ids)
            if mode == .failingBatch && ids.contains("R_x149") {
                return try reply(["errors": [["message": "Something went wrong while executing your query."]]])
            }
            data = ["nodes": ids.map { id -> Any in
                mode == .unreadable && id == "R_notes" ? NSNull() : repo(id)
            }]
        case Q.projects:
            data = ["viewer": ["organizations": page([]), "projectsV2": page([])]]
        case Q.orgProjects:
            let login = try XCTUnwrap(variables["login"] as? String)
            organizations.append(login)
            data = ["organization": ["id": login, "login": login, "projectsV2": page([])]]
        default:
            XCTFail("Unexpected request")
            throw URLError(.badURL)
        }
        return try reply(["data": data])
    }
}

@MainActor
final class RepositoryAccessTests: XCTestCase {
    private func makeStore() -> AppStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return AppStore(snapshotURL: url, githubLogin: nil)
    }

    private var everyRepository: [String] {
        AppTokenServer.repositories.map { "\($0.owner)/\($0.name)" }.sorted()
    }

    func testGitHubAppLoginAddsPrivateRepositoriesTheViewerQueryLeavesOut() async {
        let store = makeStore()
        let server = AppTokenServer(.publicOnly)
        await store.connect { _ in (server.client, "GitHub") }
        XCTAssertEqual(store.repos?.map(\.nwo).sorted(), everyRepository)
        XCTAssertEqual(store.repos?.filter(\.isPrivate).map(\.nwo).sorted(), ["acent-labs/acent-os", "tester/notes"])
        XCTAssertTrue(store.repoNotices.isEmpty)
        let hydrated = await server.hydrated
        let pages = await server.listedPages
        let organizations = await server.organizations
        XCTAssertEqual(hydrated.map { $0.sorted() }, [["R_notes", "R_os"]])
        XCTAssertEqual(pages, [1])
        XCTAssertEqual(organizations, ["acent-labs"])
    }

    func testViewerFailureStillListsAccessibleRepositoriesAndTellsTheUser() async {
        let store = makeStore()
        let server = AppTokenServer(.viewerFails)
        await store.connect { _ in (server.client, "GitHub") }
        XCTAssertEqual(store.repos?.map(\.nwo).sorted(), everyRepository)
        XCTAssertNotNil(store.reposError)
        XCTAssertEqual(store.repoNotices.count, 1)
        let hydrated = await server.hydrated
        XCTAssertEqual(hydrated.map { $0.sorted() }, [AppTokenServer.repositories.map(\.id).sorted()])
    }

    func testUnreadableRepositoryDropsOnlyItselfAndIsReported() async throws {
        let store = makeStore()
        let server = AppTokenServer(.unreadable)
        await store.connect { _ in (server.client, "GitHub") }
        XCTAssertEqual(store.repos?.map(\.nwo).sorted(), ["acent-labs/acent-os", "acent-labs/open", "tester/site"])
        XCTAssertNil(store.reposError)
        XCTAssertEqual(store.repoNotices.count, 1)
        let notice = try XCTUnwrap(store.repoNotices.first)
        XCTAssertTrue(notice.contains("tester/broken"))
        XCTAssertTrue(notice.contains("name"))
    }

    func testFailedDetailBatchKeepsTheBatchesThatLoaded() async throws {
        let store = makeStore()
        let server = AppTokenServer(.failingBatch)
        await store.connect { _ in (server.client, "GitHub") }
        let hydrated = await server.hydrated
        XCTAssertEqual(hydrated.map(\.count), [100, 52])
        XCTAssertEqual(store.repos?.count, 102)
        XCTAssertTrue(store.repos?.contains { $0.nwo == "acent-labs/acent-os" } == true)
        XCTAssertFalse(store.repos?.contains { $0.nwo == "acent-labs/x149" } == true)
        XCTAssertEqual(store.repoNotices.count, 1)
        XCTAssertTrue(try XCTUnwrap(store.repoNotices.first).contains("52"))
    }

    func testListingFailureKeepsViewerRepositoriesAndTellsTheUser() async {
        let store = makeStore()
        let server = AppTokenServer(.listingFails)
        await store.connect { _ in (server.client, "GitHub") }
        XCTAssertEqual(store.repos?.map(\.nwo).sorted(), ["acent-labs/open", "tester/site"])
        XCTAssertEqual(store.repoNotices.count, 1)
        let hydrated = await server.hydrated
        XCTAssertTrue(hydrated.isEmpty)
    }

    func testTokenLoginKeepsUsingTheViewerQueryOnly() async {
        let store = makeStore()
        let server = AppTokenServer(.publicOnly)
        await store.connect { _ in (server.token, "PAT") }
        XCTAssertEqual(store.repos?.map(\.nwo).sorted(), ["acent-labs/open", "tester/site"])
        XCTAssertTrue(store.repoNotices.isEmpty)
        let hydrated = await server.hydrated
        let pages = await server.listedPages
        XCTAssertTrue(hydrated.isEmpty)
        XCTAssertTrue(pages.isEmpty)
    }
}
