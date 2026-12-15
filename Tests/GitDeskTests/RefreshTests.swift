import XCTest
@testable import GitDesk

private actor Fixture {
    let login: String
    let count: Int
    let pause: Bool
    let fail: Bool
    let started = XCTestExpectation(description: "Project request started")
    let resume = AsyncStream<Void>.makeStream()
    var loads: [String: Int] = [:]

    init(_ login: String, count: Int = 0, pause: Bool = false, fail: Bool = false) {
        self.login = login
        self.count = count
        self.pause = pause
        self.fail = fail
    }

    nonisolated var client: GitHubClient {
        GitHubClient(token: "") { try await self.respond($0) }
    }

    func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        if url.path == "/user" {
            return (try JSONEncoder().encode(["login": login]), response)
        }
        if url.path == "/user/repos" { return (Data("[]".utf8), response) }
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any]
        let empty = ["nodes": [String]()]
        let data: [String: Any]
        switch body?["query"] as? String {
        case Q.viewer:
            data = ["viewer": ["id": login, "login": login, "organizations": empty]]
        case Q.viewerRepos:
            data = ["viewer": ["repositories": empty]]
        case Q.dashboard:
            let result = ["issueCount": count]
            data = ["review": result, "mine": result, "assigned": result]
        case Q.projects:
            let projects = (0..<count).map { project("\(login)\($0)") }
            data = ["viewer": ["organizations": empty, "projectsV2": ["nodes": projects]]]
        case Q.projectDetail:
            let id = try XCTUnwrap((body?["variables"] as? [String: Any])?["id"] as? String)
            if pause {
                started.fulfill()
                for await _ in resume.stream { break }
                if fail { throw URLError(.timedOut) }
            }
            loads[id, default: 0] += 1
            data = ["node": project(id)]
        default:
            throw URLError(.badURL)
        }
        return (try JSONSerialization.data(withJSONObject: ["data": data]), response)
    }

    func project(_ id: String) -> [String: Any] {
        ["id": id, "number": 1, "title": "\(id)-\(loads[id, default: 0])", "closed": false,
         "url": "https://example.org", "repositories": ["nodes": []], "fields": ["nodes": []],
         "items": ["nodes": [], "totalCount": 0]]
    }
}

@MainActor
final class RefreshTests: XCTestCase {
    private func makeStore() -> AppStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return AppStore(snapshotURL: url)
    }

    func testReconnectDuringRefresh() async {
        for fail in [false, true] {
            let store = makeStore()
            let a = Fixture("A", count: 1, pause: true, fail: fail)
            let b = Fixture("B")
            let first = Task { await store.connect { _ in (a.client, "A") } }
            await fulfillment(of: [a.started], timeout: 5)
            await store.connect { _ in (b.client, "B") }
            let refreshed = store.lastRefresh
            XCTAssertNotNil(refreshed)
            XCTAssertFalse(store.isRefreshing)
            a.resume.continuation.yield()
            await first.value
            XCTAssertEqual(store.login, "B")
            XCTAssertEqual(store.dash?.mine.count, 0)
            XCTAssertEqual(store.projects?.count, 0)
            XCTAssertEqual(store.repos?.count, 0)
            XCTAssertTrue(store.projectCache.isEmpty)
            XCTAssertTrue(store.projectErrors.isEmpty)
            XCTAssertTrue(store.snapshots.isEmpty)
            XCTAssertTrue(store.warnings.isEmpty)
            XCTAssertEqual(store.lastRefresh, refreshed)
        }
    }

    func testFailedReconnect() async {
        let store = makeStore()
        let a = Fixture("A", count: 1)
        await store.connect { _ in (a.client, "A") }
        XCTAssertNotNil(store.projectCache["A0"])
        await store.connect { _ in nil }
        guard case .missing = store.auth else { return XCTFail() }
        XCTAssertTrue(store.login.isEmpty)
        XCTAssertNil(store.projects)
        XCTAssertTrue(store.projectCache.isEmpty)
        XCTAssertNil(store.lastRefresh)
    }

    func testRefreshLoadsEveryProjectOnceIncludingSelection() async {
        let store = makeStore()
        let a = Fixture("A", count: 12)
        await store.connect { _ in (a.client, "A") }
        store.section = .project("A10")
        await store.loadProject("A10")
        await store.refreshAll()
        XCTAssertEqual(store.projectCache["A10"]?.title, "A10-2")
        store.section = .project("A0")
        await store.refreshAll()
        let loads = await a.loads
        XCTAssertEqual(loads.count, 12)
        XCTAssertTrue(loads.values.allSatisfy { $0 == 3 })
        XCTAssertEqual(store.homeProjects.count, 12)
    }
}
