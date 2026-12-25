import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

private actor RepositoryServer {
    enum Mode { case complete, viewerFails, unreadable }

    let mode: Mode
    private(set) var paths: [String] = []
    private(set) var organizations: [String] = []

    init(_ mode: Mode) { self.mode = mode }

    nonisolated var web: GitHubClient {
        GitHubClient(webToken: { "fixture" }, transport: { try await self.respond($0) })
    }

    private func page(_ rows: [Any]) -> [String: Any] {
        ["nodes": rows, "pageInfo": ["hasNextPage": false, "endCursor": ""] as [String: Any]]
    }

    static let personal = ["tester/notes", "tester/site"]
    static let organization = ["acent-labs/acent-os", "acent-labs/open"]

    private func repo(_ name: String) -> [String: Any] {
        let owner = String(name.split(separator: "/")[0])
        return ["id": name, "name": String(name.split(separator: "/")[1]), "nameWithOwner": name, "url": "https://example.org/repo",
                "owner": ["login": owner, "__typename": owner == "tester" ? "User" : "Organization"],
                "isPrivate": name.hasSuffix("notes") || name.hasSuffix("acent-os"), "isArchived": false, "isFork": false,
                "stargazerCount": 0, "hasIssuesEnabled": true, "viewerCanCreateIssues": true,
                "issues": ["totalCount": 0], "pullRequests": ["totalCount": 0], "repositoryTopics": page([])]
    }

    private func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        paths.append(url.path)
        func reply(_ body: Any) throws -> (Data, URLResponse) {
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                                         headerFields: ["X-OAuth-Scopes": "project, read:org, repo"]))
            return (try JSONSerialization.data(withJSONObject: body), response)
        }
        if url.path == "/user" { return try reply(["login": "tester"]) }
        if url.path == "/user/repos" { return try reply([] as [Any]) }
        XCTAssertEqual(url.path, "/graphql")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        let variables = try XCTUnwrap(body["variables"] as? [String: Any])
        let data: [String: Any]
        switch try XCTUnwrap(body["query"] as? String) {
        case Q.viewer:
            data = ["viewer": ["login": "tester", "id": "me", "organizations": page([["id": "O_labs", "login": "acent-labs"]])]]
        case Q.dashboard:
            let empty = ["issueCount": 0]
            data = ["review": empty, "mine": empty, "assigned": empty]
        case Q.viewerRepos:
            if mode == .viewerFails { return try reply(["errors": [["message": "Something went wrong"]]]) }
            var nodes: [Any] = Self.personal.map(repo)
            if mode == .unreadable { nodes.append(["id": "R_broken", "nameWithOwner": "tester/broken"]) }
            data = ["viewer": ["repositories": page(nodes)]]
        case Q.orgRepos:
            organizations.append(try XCTUnwrap(variables["o"] as? String))
            data = ["organization": ["repositories": page(Self.organization.map(repo))]]
        case Q.projects:
            data = ["viewer": ["organizations": page([]), "projectsV2": page([])]]
        case Q.orgProjects:
            let login = try XCTUnwrap(variables["login"] as? String)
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

    func testWebLoginListsPersonalAndOrganizationPrivateRepositoriesWithItsScopes() async throws {
        let store = makeStore()
        let server = RepositoryServer(.complete)
        await store.connect { _ in (server.web, "GitHub") }
        XCTAssertEqual(store.repos?.map(\.nwo).sorted(), (RepositoryServer.personal + RepositoryServer.organization).sorted())
        XCTAssertEqual(store.repos?.filter(\.isPrivate).map(\.nwo).sorted(), ["acent-labs/acent-os", "tester/notes"])
        XCTAssertEqual(store.scopes?.sorted(), ["project", "read:org", "repo"])
        XCTAssertTrue(store.hasProjectScope)
        XCTAssertTrue(store.repoNotices.isEmpty)
        let paths = await server.paths
        let organizations = await server.organizations
        XCTAssertFalse(paths.contains("/user/repos"))
        XCTAssertEqual(organizations, ["acent-labs"])
    }

    func testViewerFailureKeepsOrganizationRepositoriesAndTellsTheUser() async {
        let store = makeStore()
        let server = RepositoryServer(.viewerFails)
        await store.connect { _ in (server.web, "GitHub") }
        XCTAssertEqual(store.repos?.map(\.nwo).sorted(), RepositoryServer.organization)
        XCTAssertNotNil(store.reposError)
        XCTAssertEqual(store.repoNotices.count, 1)
    }

    func testUnreadableRepositoryDropsOnlyItselfAndIsReported() async throws {
        let store = makeStore()
        let server = RepositoryServer(.unreadable)
        await store.connect { _ in (server.web, "GitHub") }
        XCTAssertEqual(store.repos?.map(\.nwo).sorted(), (RepositoryServer.personal + RepositoryServer.organization).sorted())
        XCTAssertNil(store.reposError)
        XCTAssertEqual(store.repoNotices.count, 1)
        let notice = try XCTUnwrap(store.repoNotices.first)
        XCTAssertTrue(notice.contains("tester/broken"))
        XCTAssertTrue(notice.contains("name"))
    }
}
