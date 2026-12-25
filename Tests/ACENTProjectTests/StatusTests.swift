import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

actor StatusFixture {
    enum Mode { case success, rejected, lostResponse, offline, delayed, readOnly, noAccess, priorityOnly }

    let mode: Mode
    private(set) var writes = 0
    private(set) var reads = 0
    private var selected = "todo"
    let started = XCTestExpectation(description: "Status submitted")
    let resume = AsyncStream<Void>.makeStream()

    init(_ mode: Mode) { self.mode = mode }

    nonisolated var client: GitHubClient {
        GitHubClient(token: "") { try await self.respond($0) }
    }

    private func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
            headerFields: ["X-OAuth-Scopes": mode == .readOnly ? "read:project" : "project"]))
        if url.path == "/user" { return (Data(#"{"login":"tester"}"#.utf8), response) }
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any]
        let empty = ["nodes": [String]()]
        let data: [String: Any]
        switch body?["query"] as? String {
        case Q.viewer:
            data = ["viewer": ["id": "tester", "login": "tester", "organizations": empty]]
        case Q.viewerRepos:
            data = ["viewer": ["repositories": empty]]
        case Q.dashboard:
            let result = ["issueCount": 0]
            data = ["review": result, "mine": result, "assigned": result]
        case Q.projects:
            data = ["viewer": ["organizations": empty, "projectsV2": ["nodes": [project()]]]]
        case Q.projectDetail:
            reads += 1
            if writes > 0 && mode == .offline { throw URLError(.notConnectedToInternet) }
            data = ["node": project()]
        case Q.updateStatus:
            writes += 1
            let variables = body?["variables"] as? [String: Any]
            let input = try XCTUnwrap(variables?["input"] as? [String: Any])
            XCTAssertEqual(input["projectId"] as? String, "project")
            XCTAssertEqual(input["itemId"] as? String, "card")
            XCTAssertEqual(input["fieldId"] as? String, "status")
            let value = try XCTUnwrap(input["value"] as? [String: String])
            XCTAssertEqual(value, ["singleSelectOptionId": "done"])
            if mode == .delayed {
                started.fulfill()
                for await _ in resume.stream { break }
            }
            if mode == .rejected {
                return (Data(#"{"data":{"updateProjectV2ItemFieldValue":null},"errors":[{"message":"Forbidden"}]}"#.utf8), response)
            }
            selected = "done"
            if mode == .lostResponse || mode == .offline { throw URLError(.timedOut) }
            data = ["updateProjectV2ItemFieldValue": ["projectV2Item": ["id": "card"]]]
        default:
            throw URLError(.badURL)
        }
        return (try JSONSerialization.data(withJSONObject: ["data": data]), response)
    }

    private func project() -> [String: Any] {
        let status: [String: Any] = ["id": "status", "name": "Status", "dataType": "SINGLE_SELECT",
            "options": [["id": "todo", "name": "Todo", "color": "GRAY"],
                        ["id": "doing", "name": "In Progress", "color": "YELLOW"],
                        ["id": "done", "name": "Done", "color": "GREEN"]]]
        let priority: [String: Any] = ["id": "priority", "name": "Priority", "dataType": "SINGLE_SELECT",
            "options": [["id": "high", "name": "High"]]]
        func item(_ id: String, _ title: String, _ option: String, _ number: Int) -> [String: Any] {
            let values: [[String: Any]] = [["field": ["id": "priority"], "optionId": "high"],
                                           ["field": ["id": "status"], "optionId": option]]
            let content: [String: Any] = ["kind": "Issue", "id": "issue-\(id)", "title": title,
                "repository": ["nameWithOwner": "demo/acent-project"], "number": number, "state": "OPEN",
                "assignees": ["nodes": [["login": "tester"]]]]
            return ["id": id, "type": "ISSUE", "isArchived": false, "content": content, "fieldValues": ["nodes": values]]
        }
        let items = [item("card", "프로젝트 카드 상태 변경", selected, 6),
                     item("second", "PR 상세에서 댓글 작성", "doing", 7),
                     item("third", "선택한 프로젝트 새로고침", "done", 5)]
        return ["id": "project", "number": 1, "title": "ACENT Project", "closed": false, "owner": ["login": "demo"],
                "url": "https://example.org", "viewerCanUpdate": mode != .noAccess,
                "repositories": ["nodes": []], "fields": ["nodes": mode == .priorityOnly ? [priority] : [priority, status]],
                "items": ["nodes": items, "totalCount": items.count]]
    }
}

@MainActor
final class StatusTests: XCTestCase {
    private func setup(_ mode: StatusFixture.Mode) async throws -> (AppStore, StatusFixture, Project) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let store = AppStore(snapshotURL: url)
        let server = StatusFixture(mode)
        await store.connect { _ in (server.client, "Test") }
        return (store, server, try XCTUnwrap(store.displayedProject("project")))
    }

    func testConfirmedStatusAndLostResponse() async throws {
        for mode in [StatusFixture.Mode.success, .lostResponse] {
            let (store, server, project) = try await setup(mode)
            let card = try XCTUnwrap(store.statusCard(project, project.items[0]))
            await store.changeStatus(card, to: "done")
            await store.changeStatus(card, to: "done")
            let updated = try XCTUnwrap(store.displayedProject(project.id))
            XCTAssertEqual(updated.optionName(updated.statusField, updated.items[0]), "Done")
            XCTAssertEqual(updated.items[0].single["priority"], "high")
            XCTAssertEqual(updated.items.filter(updated.isDone).count, 2)
            XCTAssertEqual(store.snapshots[project.id]?.last?.done, 2)
            XCTAssertNil(store.statusErrors[project.id])
            let totals = await (server.writes, server.reads)
            XCTAssertEqual(totals.0, 1)
            XCTAssertEqual(totals.1, 2)
        }
    }

    func testInvalidTargetsAndUnavailablePermissions() async throws {
        for mode in [StatusFixture.Mode.readOnly, .noAccess, .priorityOnly, .success] {
            let (store, server, p) = try await setup(mode)
            if mode == .success {
                let card = try XCTUnwrap(store.statusCard(p, p.items[0]))
                let priority = StatusCard(session: card.session, projectID: p.id, itemID: card.itemID,
                                          fieldID: "priority", original: "high")
                await store.changeStatus(priority, to: "done")
                await store.changeStatus(card, to: "high")
                await store.changeStatus(card, to: "todo")
            } else {
                XCTAssertNil(store.statusCard(p, p.items[0]))
            }
            let writes = await server.writes
            XCTAssertEqual(writes, 0)
        }
    }

    func testRejectionAndOfflineRollback() async throws {
        for mode in [StatusFixture.Mode.rejected, .offline] {
            let (store, server, p) = try await setup(mode)
            let card = try XCTUnwrap(store.statusCard(p, p.items[0]))
            await store.changeStatus(card, to: "done")
            XCTAssertEqual(store.displayedProject(p.id)?.items.first?.single["status"], "todo")
            XCTAssertNotNil(store.statusErrors[p.id])
            XCTAssertFalse(store.isSavingStatus(p.id))
            if mode == .offline {
                await store.changeStatus(card, to: "done")
                XCTAssertNil(store.statusCard(p, p.items[0]))
            }
            let writes = await server.writes
            XCTAssertEqual(writes, 1)
        }
    }

    func testPendingChangeAndAccountSwitch() async throws {
        let (store, server, p) = try await setup(.delayed)
        let card = try XCTUnwrap(store.statusCard(p, p.items[0]))
        let first = Task { await store.changeStatus(card, to: "done") }
        await fulfillment(of: [server.started], timeout: 5)
        XCTAssertEqual(store.displayedProject(p.id)?.items.first?.single["status"], "done")
        XCTAssertEqual(store.snapshots[p.id]?.last?.done, 1)
        await store.changeStatus(card, to: "done")
        await store.loadProject(p.id, force: true)
        let next = StatusFixture(.success)
        await store.connect { _ in (next.client, "Next") }
        server.resume.continuation.yield()
        await first.value
        await store.changeStatus(card, to: "done")
        XCTAssertEqual(store.displayedProject(p.id)?.items.first?.single["status"], "todo")
        let writes = await (server.writes, next.writes)
        XCTAssertEqual(writes.0, 1)
        XCTAssertEqual(writes.1, 0)
    }
}
