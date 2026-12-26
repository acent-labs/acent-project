import XCTest
@testable import ACENTProjectCore

private actor BoardPageServer {
    private(set) var listPages: [Int] = []

    nonisolated var client: GitHubClient {
        GitHubClient(token: "") { try await self.respond($0) }
    }

    private func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        func response(_ json: Any, more: Bool = false) throws -> (Data, URLResponse) {
            let headers = more ? ["Link": "<https://api.github.com/issues?page=2>; rel=\"next\""] : [:]
            let http = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: headers))
            return (try JSONSerialization.data(withJSONObject: json), http)
        }
        if request.httpMethod == "GET" {
            let page = Int(URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first { $0.name == "page" }?.value ?? "1") ?? 1
            listPages.append(page)
            if page == 1 {
                return try response([["node_id": "A"], ["node_id": "B"]], more: true)
            }
            if page == 2 {
                return try response([["node_id": "C"]], more: true)
            }
            return try response([["node_id": "D"]])
        }
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any]
        let variables = try XCTUnwrap(body?["variables"] as? [String: Any])
        let ids = try XCTUnwrap(variables["ids"] as? [String])
        let nodes = ids.map { id -> [String: Any] in
            [
                "id": id, "repository": ["nameWithOwner": "demo/A", "id": "repo-A", "isArchived": false],
                "number": 1, "title": id, "body": "", "url": "https://github.com/demo/A/issues/1",
                "state": id == "D" ? "CLOSED" : "OPEN", "author": ["login": "tester"],
                "updatedAt": "2026-12-26T00:00:00Z", "labels": ["nodes": []], "assignees": ["nodes": []],
                "comments": ["totalCount": 0], "locked": false, "viewerCanUpdate": true, "viewerCanAssign": true,
                "viewerCanLabel": true, "viewerCanSetMilestone": true, "viewerCanClose": true, "viewerCanReopen": true
            ]
        }
        return try response(["data": ["nodes": nodes]])
    }
}

@MainActor
final class IssueBoardLoadTests: XCTestCase {
    func testIncompleteCountsAreMarkedPartial() {
        XCTAssertEqual(IssueBoardLoad.countLabel(12, complete: true), "12")
        XCTAssertEqual(IssueBoardLoad.countLabel(12, complete: false), "12+")
        XCTAssertTrue(IssueBoardLoad.isComplete(more: false))
        XCTAssertFalse(IssueBoardLoad.isComplete(more: true))
    }

    func testInitialBoardLoadReadsOnlyTheFirstPage() async throws {
        let server = BoardPageServer()
        let desk = IssueWorkspace(client: server.client, login: "tester")
        desk.filter.state = .all
        await desk.loadBoardIfNeeded()
        XCTAssertEqual(desk.rows.map(\.id), ["A", "B"])
        XCTAssertTrue(desk.more)
        let pages = await server.listPages
        XCTAssertEqual(pages, [1])
    }

    func testLoadMoreReadsTheNextPageOnly() async throws {
        let server = BoardPageServer()
        let desk = IssueWorkspace(client: server.client, login: "tester")
        desk.filter.state = .all
        await desk.loadBoardIfNeeded()
        await desk.loadNextPage()
        XCTAssertEqual(desk.rows.map(\.id), ["A", "B", "C"])
        XCTAssertTrue(desk.more)
        await desk.loadNextPage()
        XCTAssertEqual(desk.rows.map(\.id), ["A", "B", "C", "D"])
        XCTAssertFalse(desk.more)
        XCTAssertEqual(desk.rows.last?.state, "CLOSED")
        let pages = await server.listPages
        XCTAssertEqual(pages, [1, 2, 3])
    }

    func testCachedRowsAreReusedWithoutAnotherFirstPage() async throws {
        let server = BoardPageServer()
        let desk = IssueWorkspace(client: server.client, login: "tester")
        desk.filter.state = .all
        let cached = try JSONDecoder().decode(DeskIssue.self, from: JSONSerialization.data(withJSONObject: [
            "id": "cached", "repository": ["nameWithOwner": "demo/A", "id": "repo-A", "isArchived": false],
            "number": 9, "title": "Cached", "body": "", "url": "https://github.com/demo/A/issues/9",
            "state": "OPEN", "author": ["login": "tester"], "updatedAt": "2026-12-26T00:00:00Z",
            "labels": ["nodes": []], "assignees": ["nodes": []], "comments": ["totalCount": 0],
            "locked": false, "viewerCanUpdate": true, "viewerCanAssign": true, "viewerCanLabel": true,
            "viewerCanSetMilestone": true, "viewerCanClose": true, "viewerCanReopen": true
        ] as [String: Any]))
        desk.restoreCachedList(rows: [cached], more: true, filter: desk.filter)
        await desk.loadBoardIfNeeded()
        XCTAssertEqual(desk.rows.map(\.id), ["cached"])
        let pages = await server.listPages
        XCTAssertEqual(pages, [])
    }

    func testCachedRowsReloadWhenOrganizationChanges() async throws {
        let server = BoardPageServer()
        let desk = IssueWorkspace(client: server.client, login: "tester")
        desk.filter.state = .all
        desk.organization = "other"
        let cached = try JSONDecoder().decode(DeskIssue.self, from: JSONSerialization.data(withJSONObject: [
            "id": "cached", "repository": ["nameWithOwner": "demo/A", "id": "repo-A", "isArchived": false],
            "number": 9, "title": "Cached", "body": "", "url": "https://github.com/demo/A/issues/9",
            "state": "OPEN", "author": ["login": "tester"], "updatedAt": "2026-12-26T00:00:00Z",
            "labels": ["nodes": []], "assignees": ["nodes": []], "comments": ["totalCount": 0],
            "locked": false, "viewerCanUpdate": true, "viewerCanAssign": true, "viewerCanLabel": true,
            "viewerCanSetMilestone": true, "viewerCanClose": true, "viewerCanReopen": true
        ] as [String: Any]))
        desk.restoreCachedList(rows: [cached], more: true, filter: desk.filter)
        desk.organization = "demo"
        await desk.loadBoardIfNeeded()
        XCTAssertEqual(desk.rows.map(\.id), ["A", "B"])
        let pages = await server.listPages
        XCTAssertEqual(pages, [1])
    }

    func testConcurrentLoadMoreDoesNotStartASecondRequest() async throws {
        let server = BoardPageServer()
        let desk = IssueWorkspace(client: server.client, login: "tester")
        desk.filter.state = .all
        await desk.loadBoardIfNeeded()
        async let first: Void = desk.loadNextPage()
        async let second: Void = desk.loadNextPage()
        _ = await (first, second)
        let pages = await server.listPages
        XCTAssertEqual(pages.filter { $0 == 2 }.count, 1)
        XCTAssertEqual(desk.rows.map(\.id), ["A", "B", "C"])
    }
}
