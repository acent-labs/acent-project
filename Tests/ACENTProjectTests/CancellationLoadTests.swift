import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class CancellationClassificationTests: XCTestCase {
    func testCancellationErrorAndURLCancelledAreIgnored() {
        XCTAssertTrue(CancellationError().isCancellation)
        XCTAssertTrue(URLError(.cancelled).isCancellation)
        XCTAssertTrue((NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled) as Error).isCancellation)
        XCTAssertTrue(LoadCancellation.shouldIgnore(CancellationError()))
        XCTAssertTrue(LoadCancellation.shouldIgnore(URLError(.cancelled)))
    }

    func testNetworkAndPermissionFailuresAreNotCancellation() {
        XCTAssertFalse(URLError(.timedOut).isCancellation)
        XCTAssertFalse(URLError(.notConnectedToInternet).isCancellation)
        XCTAssertFalse(GitHubError.http(403, "Denied").isCancellation)
        XCTAssertFalse(GitHubError.graphQL("Something went wrong").isCancellation)
        XCTAssertFalse(LoadCancellation.shouldIgnore(URLError(.timedOut)))
    }
}

private actor CancellationRepoServer {
    enum ViewerFailure {
        case none
        case cancellation
        case urlCancelled
        case network
        case graphQL
    }

    enum OrgFailure {
        case none
        case cancellation
        case urlCancelled
        case network
    }

    var personal: [String]
    var organization: [String]
    var viewerFailure: ViewerFailure
    var orgFailure: OrgFailure
    var pauseViewer = false
    let started = XCTestExpectation(description: "Viewer repositories request started")
    let resume = AsyncStream<Void>.makeStream()

    init(personal: [String] = ["tester/notes"], organization: [String] = ["acent-labs/open"],
         viewerFailure: ViewerFailure = .none, orgFailure: OrgFailure = .none) {
        self.personal = personal
        self.organization = organization
        self.viewerFailure = viewerFailure
        self.orgFailure = orgFailure
    }

    nonisolated var client: GitHubClient {
        GitHubClient(token: "") { try await self.respond($0) }
    }

    func setPersonal(_ names: [String]) { personal = names }
    func setViewerFailure(_ failure: ViewerFailure) { viewerFailure = failure }
    func setOrgFailure(_ failure: OrgFailure) { orgFailure = failure }
    func pauseNextViewerLoad() { pauseViewer = true }

    private func page(_ rows: [Any]) -> [String: Any] {
        ["nodes": rows, "pageInfo": ["hasNextPage": false, "endCursor": ""] as [String: Any]]
    }

    private func repo(_ name: String) -> [String: Any] {
        let owner = String(name.split(separator: "/")[0])
        return ["id": name, "name": String(name.split(separator: "/")[1]), "nameWithOwner": name, "url": "https://example.org/repo",
                "owner": ["login": owner, "__typename": owner == "tester" ? "User" : "Organization"],
                "isPrivate": false, "isArchived": false, "isFork": false,
                "stargazerCount": 0, "hasIssuesEnabled": true, "viewerCanCreateIssues": true,
                "issues": ["totalCount": 0], "pullRequests": ["totalCount": 0], "repositoryTopics": page([])]
    }

    private func fail(_ failure: ViewerFailure) throws {
        switch failure {
        case .none: return
        case .cancellation: throw CancellationError()
        case .urlCancelled: throw URLError(.cancelled)
        case .network: throw URLError(.notConnectedToInternet)
        case .graphQL: throw GitHubError.graphQL("Something went wrong")
        }
    }

    private func fail(_ failure: OrgFailure) throws {
        switch failure {
        case .none: return
        case .cancellation: throw CancellationError()
        case .urlCancelled: throw URLError(.cancelled)
        case .network: throw URLError(.timedOut)
        }
    }

    private func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        func reply(_ body: Any) throws -> (Data, URLResponse) {
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
            return (try JSONSerialization.data(withJSONObject: body), response)
        }
        if url.path == "/user" { return try reply(["login": "tester"]) }
        if url.path == "/user/repos" { return try reply([] as [Any]) }
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        let data: [String: Any]
        switch try XCTUnwrap(body["query"] as? String) {
        case Q.viewer:
            data = ["viewer": ["login": "tester", "id": "me", "organizations": page([["id": "O_labs", "login": "acent-labs"]])]]
        case Q.dashboard:
            let empty = ["issueCount": 0]
            data = ["review": empty, "mine": empty, "assigned": empty]
        case Q.viewerRepos:
            if pauseViewer {
                pauseViewer = false
                started.fulfill()
                for await _ in resume.stream { break }
                try Task.checkCancellation()
            }
            if viewerFailure == .graphQL {
                return try reply(["errors": [["message": "Something went wrong"]]])
            }
            try fail(viewerFailure)
            data = ["viewer": ["repositories": page(personal.map(repo))]]
        case Q.orgRepos:
            try fail(orgFailure)
            data = ["organization": ["repositories": page(organization.map(repo))]]
        case Q.projects:
            data = ["viewer": ["organizations": page([]), "projectsV2": page([])]]
        case Q.orgProjects:
            data = ["organization": ["id": "acent-labs", "login": "acent-labs", "projectsV2": page([])]]
        default:
            throw URLError(.badURL)
        }
        return try reply(["data": data])
    }
}

@MainActor
final class CancellationLoadTests: XCTestCase {
    private func makeStore() -> AppStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return AppStore(snapshotURL: url, githubLogin: nil)
    }

    private func assertNoCancellationBanner(_ store: AppStore, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNil(store.reposError, file: file, line: line)
        XCTAssertTrue(store.repoNotices.isEmpty, "\(store.repoNotices)", file: file, line: line)
        XCTAssertFalse(store.repoNotices.contains { $0.contains("CancellationError") }, file: file, line: line)
        XCTAssertFalse((store.warnings + store.repoNotices).contains { $0.localizedCaseInsensitiveContains("cancelled") }, file: file, line: line)
    }

    func testViewerCancellationErrorDoesNotShowPartialLoadBanner() async {
        let store = makeStore()
        let server = CancellationRepoServer(viewerFailure: .cancellation)
        await store.connect { _ in (server.client, "PAT") }
        assertNoCancellationBanner(store)
        XCTAssertNil(store.repos)
    }

    func testViewerURLCancelledDoesNotShowPartialLoadBanner() async {
        let store = makeStore()
        let server = CancellationRepoServer(viewerFailure: .urlCancelled)
        await store.connect { _ in (server.client, "PAT") }
        assertNoCancellationBanner(store)
        XCTAssertNil(store.repos)
    }

    func testOrganizationCancellationDoesNotShowPartialLoadBanner() async {
        let store = makeStore()
        let server = CancellationRepoServer(orgFailure: .cancellation)
        await store.connect { _ in (server.client, "PAT") }
        assertNoCancellationBanner(store)
        XCTAssertNil(store.repos)
    }

    func testOrganizationURLCancelledDoesNotShowPartialLoadBanner() async {
        let store = makeStore()
        let server = CancellationRepoServer(orgFailure: .urlCancelled)
        await store.connect { _ in (server.client, "PAT") }
        assertNoCancellationBanner(store)
        XCTAssertNil(store.repos)
    }

    func testRealViewerNetworkFailureStillShowsPartialLoadBanner() async {
        let store = makeStore()
        let server = CancellationRepoServer(viewerFailure: .network)
        await store.connect { _ in (server.client, "PAT") }
        XCTAssertNotNil(store.reposError)
        XCTAssertEqual(store.repoNotices.count, 1)
        XCTAssertEqual(store.repos?.map(\.nwo), ["acent-labs/open"])
        XCTAssertFalse(store.repoNotices.contains { $0.contains("CancellationError") })
    }

    func testRealViewerGraphQLFailureStillShowsPartialLoadBanner() async {
        let store = makeStore()
        let server = CancellationRepoServer(viewerFailure: .graphQL)
        await store.connect { _ in (server.client, "PAT") }
        XCTAssertNotNil(store.reposError)
        XCTAssertEqual(store.repoNotices.count, 1)
        XCTAssertEqual(store.repos?.map(\.nwo), ["acent-labs/open"])
    }

    func testRealOrganizationFailureStillShowsPartialLoadBanner() async {
        let store = makeStore()
        let server = CancellationRepoServer(orgFailure: .network)
        await store.connect { _ in (server.client, "PAT") }
        XCTAssertNil(store.reposError)
        XCTAssertEqual(store.repoNotices.count, 1)
        XCTAssertEqual(store.repos?.map(\.nwo), ["tester/notes"])
        XCTAssertTrue(store.repoNotices[0].contains("acent-labs"))
    }

    func testCancelledRefreshDoesNotOverwriteLaterSuccessfulLoad() async {
        let store = makeStore()
        let server = CancellationRepoServer(personal: ["tester/notes"], organization: ["acent-labs/open"])
        await store.connect { _ in (server.client, "PAT") }
        XCTAssertEqual(Set(store.repos?.map(\.nwo) ?? []), ["tester/notes", "acent-labs/open"])
        let firstRefresh = store.lastRefresh

        await server.pauseNextViewerLoad()
        let stale = Task { await store.refreshAll() }
        await fulfillment(of: [server.started], timeout: 5)
        stale.cancel()
        await server.setPersonal(["tester/stale"])
        server.resume.continuation.yield()
        await stale.value

        assertNoCancellationBanner(store)
        XCTAssertEqual(Set(store.repos?.map(\.nwo) ?? []), ["tester/notes", "acent-labs/open"])
        XCTAssertEqual(store.lastRefresh, firstRefresh)
        XCTAssertFalse(store.isRefreshing)

        await server.setPersonal(["tester/fresh"])
        await store.refreshAll()
        assertNoCancellationBanner(store)
        XCTAssertEqual(Set(store.repos?.map(\.nwo) ?? []), ["tester/fresh", "acent-labs/open"])
        XCTAssertNotEqual(store.lastRefresh, firstRefresh)
    }

    func testCancelledRefreshDoesNotLeaveBannerWhenLaterRefreshSucceeds() async {
        let store = makeStore()
        let server = CancellationRepoServer()
        await store.connect { _ in (server.client, "PAT") }

        await server.pauseNextViewerLoad()
        let stale = Task { await store.refreshAll() }
        await fulfillment(of: [server.started], timeout: 5)
        stale.cancel()
        server.resume.continuation.yield()
        await stale.value
        assertNoCancellationBanner(store)

        await store.refreshAll()
        assertNoCancellationBanner(store)
        XCTAssertEqual(Set(store.repos?.map(\.nwo) ?? []), ["tester/notes", "acent-labs/open"])
    }
}
