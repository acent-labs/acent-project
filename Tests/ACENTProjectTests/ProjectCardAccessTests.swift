import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

private actor CardServer {
    enum Mode { case denied, checks, mixed, fields, unscoped, healthy }
    private var mode: Mode

    init(_ mode: Mode) { self.mode = mode }
    func restore() { mode = .healthy }

    nonisolated var client: GitHubClient {
        GitHubClient(token: "") { try await self.respond($0) }
    }

    private func respond(_ request: URLRequest) throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        if url.path == "/user" { return (Data(#"{"login":"tester"}"#.utf8), response) }
        if url.path == "/user/repos" { return (Data("[]".utf8), response) }
        XCTAssertEqual(url.path, "/graphql")
        let requestBody = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        let variables = try XCTUnwrap(requestBody["variables"] as? [String: Any])
        let empty = ["nodes": [String]()]
        let summary: [String: Any] = ["id": "p", "number": 1, "title": "acent os", "closed": false,
                                      "url": "https://example.org/project", "items": ["totalCount": 16], "repositories": empty]
        let data: [String: Any]
        var errors: [[String: Any]] = []
        switch requestBody["query"] as? String {
        case Q.viewer:
            data = ["viewer": ["id": "me", "login": "tester", "organizations": ["nodes": [["login": "demo", "id": "org"]]]]]
        case Q.viewerRepos:
            data = ["viewer": ["repositories": empty]]
        case Q.orgRepos:
            data = ["organization": ["repositories": empty]]
        case Q.dashboard:
            let none = ["issueCount": 0]
            data = ["review": none, "mine": none, "assigned": none]
        case Q.projects:
            let org: [String: Any] = ["id": "org", "login": "demo", "projectsV2": ["nodes": [summary]]]
            data = ["viewer": ["organizations": ["nodes": [org]], "projectsV2": empty]]
        case Q.projectDetail:
            var project = summary
            project["viewerCanUpdate"] = true
            project["owner"] = ["login": "demo"]
            let status: [String: Any] = ["id": "s", "name": "Status", "dataType": "SINGLE_SELECT",
                "options": ["Backlog", "In progress", "Done"].map { ["id": $0, "name": $0] }]
            project["fields"] = ["nodes": [status]]
            let second = variables["after"] as? String == "second"
            let indices = second ? 2..<16 : 0..<2
            var nodes: [[String: Any]] = []
            for (offset, index) in indices.enumerated() {
                let pr = index < 4
                let state = pr ? "Backlog" : index < 6 ? "In progress" : "Done"
                let fields: [[String: Any]] = [["field": ["id": "s"], "optionId": state]]
                var item: [String: Any] = ["id": "card-\(index)", "isArchived": false, "type": pr ? "PULL_REQUEST" : "ISSUE",
                                           "fieldValues": ["nodes": fields], "updatedAt": "2026-12-14T12:00:00Z"]
                let id = "content-\(index)"
                let content: [String: Any] = ["id": id, "kind": pr ? "PullRequest" : "Issue", "title": "작업 \(index)",
                                               "number": index + 1, "repository": ["nameWithOwner": "demo/app"],
                                               "state": "OPEN", "assignees": ["nodes": [["login": "tester"]]]]
                item["content"] = content
                var activity: [String: Any] = ["id": id]
                if pr {
                    activity["reviewDecision"] = "REVIEW_REQUIRED"
                    activity["commits"] = ["nodes": [["commit": ["statusCheckRollup": ["state": "FAILURE"]]]]]
                } else {
                    activity["issueDependenciesSummary"] = ["blockedBy": index == 4 ? 2 : 0]
                }
                item["activity"] = activity
                func deny(_ path: [Any]) {
                    let base: [Any] = ["node", "items", "nodes", offset]
                    errors.append(["message": "Resource not accessible by personal access token", "type": "FORBIDDEN", "path": base + path])
                }
                if mode == .denied && pr {
                    item["content"] = NSNull()
                    item["activity"] = NSNull()
                    deny(["content"])
                    deny(["activity"])
                } else if mode == .checks && index == 2 {
                    item["activity"] = NSNull()
                    deny(["activity", "commits", "nodes", 0, "commit", "statusCheckRollup"])
                } else if mode == .mixed && index == 2 {
                    item["type"] = "REDACTED"
                } else if mode == .mixed && index == 4 {
                    item["content"] = NSNull()
                    deny(["content"])
                } else if mode == .mixed && index == 5 {
                    item["isArchived"] = true
                    item["content"] = NSNull()
                    deny(["content"])
                } else if mode == .fields && index == 1 {
                    deny(["fieldValues"])
                } else if mode == .unscoped && index == 1 {
                    errors.append(["message": "Resource not accessible by personal access token"])
                }
                nodes.append(item)
            }
            project["items"] = ["nodes": nodes, "pageInfo": ["hasNextPage": !second, "endCursor": "second"] as [String: Any]]
            data = ["node": project]
        default:
            XCTFail("Unexpected operation")
            throw URLError(.badURL)
        }
        return (try JSONSerialization.data(withJSONObject: ["data": data, "errors": errors]), response)
    }
}

@MainActor
final class ProjectCardAccessTests: XCTestCase {
    private func setup(_ mode: CardServer.Mode) async throws -> (AppStore, CardServer, Project) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let store = AppStore(snapshotURL: url)
        let server = CardServer(mode)
        await store.connect { _ in (server.client, "fixture") }
        return (store, server, try XCTUnwrap(store.displayedProject("p")))
    }

    func testFourInaccessibleCardsRetainBoardPositionsAndReadableWork() async throws {
        let (store, _, project) = try await setup(.denied)
        XCTAssertEqual(project.items.count, 16)
        XCTAssertEqual(project.items.filter { project.isDone($0) }.count, 10)
        XCTAssertEqual(project.cardAccess.restricted, ["card-0", "card-1", "card-2", "card-3"])
        XCTAssertEqual(project.cardAccess.unavailable, project.cardAccess.restricted)
        XCTAssertTrue(project.items.prefix(4).allSatisfy { $0.work.kind == .hidden && $0.single["s"] == "Backlog" })
        XCTAssertEqual(store.homeProjects.first?.cards.count, 12)
        XCTAssertEqual(store.homeProjects.first?.hidden, 4)
        XCTAssertEqual(store.homeProjects.first?.canReview, false)
        XCTAssertFalse(store.homeWarnings.isEmpty)
        XCTAssertTrue(store.followups.noOwner.isEmpty)
        XCTAssertNil(store.statusCard(project, project.items[4]))
        XCTAssertNil(store.snapshots["p"])
    }

    func testCIRestrictionKeepsReadablePullRequestAndOtherCardData() async throws {
        let (store, _, project) = try await setup(.checks)
        XCTAssertEqual(project.cardAccess.restricted, ["card-2"])
        XCTAssertEqual(project.cardAccess.details, [.checks])
        XCTAssertTrue(project.cardAccess.unavailable.isEmpty)
        XCTAssertEqual(project.items[2].work.kind, .pr)
        XCTAssertEqual(project.items[2].work.number, 3)
        XCTAssertEqual(project.items[2].work.title, "작업 2")
        XCTAssertNil(project.items[2].work.ci)
        XCTAssertEqual(project.items[3].work.ci, "FAILURE")
        XCTAssertEqual(project.items[4].work.blockedBy, 2)
        XCTAssertEqual(store.homeProjects.first?.count(.blocked), 1)
        XCTAssertNil(store.snapshots["p"])
    }

    func testRedactedAndArchivedItemsDoNotExposeContentOrInflateWarnings() async throws {
        let (store, _, project) = try await setup(.mixed)
        XCTAssertEqual(project.items.count, 15)
        XCTAssertEqual(project.cardAccess.unavailable, ["card-2", "card-4"])
        XCTAssertEqual(project.cardAccess.restricted, ["card-4"])
        XCTAssertNil(project.items[2].work.repo)
        XCTAssertNil(project.items[2].work.number)
        XCTAssertEqual(store.homeProjects.first?.cards.count, 13)
        XCTAssertFalse(store.canEditFields(project))
    }

    func testUnscopedOrStructuralErrorsStillPreventAggregation() async throws {
        for mode in [CardServer.Mode.fields, .unscoped] {
            let (store, _, project) = try await setup(mode)
            XCTAssertNotNil(store.projectErrors["p"])
            XCTAssertTrue(store.homeProjects.isEmpty)
            XCTAssertNil(store.statusCard(project, project.items[0]))
            XCTAssertNil(store.snapshots["p"])
        }
    }

    func testSuccessfulRefreshClearsRestrictionsAndRestoresMetrics() async throws {
        let (store, server, _) = try await setup(.denied)
        await server.restore()
        await store.refreshAll()
        let project = try XCTUnwrap(store.displayedProject("p"))
        XCTAssertFalse(project.cardAccess.isPartial)
        XCTAssertTrue(store.homeWarnings.isEmpty)
        XCTAssertEqual(store.homeProjects.first?.cards.count, 16)
        XCTAssertEqual(store.homeProjects.first?.canReview, true)
        XCTAssertEqual(store.homeProjects.first?.count(.review), 4)
        XCTAssertNotNil(store.statusCard(project, project.items[0]))
        XCTAssertEqual(store.snapshots["p"]?.last?.total, 16)
    }
}
