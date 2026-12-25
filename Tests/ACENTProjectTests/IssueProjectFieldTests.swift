import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

actor IssueProjectFieldServer {
    enum Mode { case success, rejected }
    let mode: Mode
    private(set) var writes = 0
    private var notes = "old"
    private var points: Double = 1
    private var sprint = "it-1"
    private var priority = "p1"

    init(_ mode: Mode) { self.mode = mode }

    nonisolated var client: GitHubClient {
        GitHubClient(token: "") { try await self.respond($0) }
    }

    private func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
            headerFields: ["X-OAuth-Scopes": "project"]))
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
            data = ["node": project()]
        case Q.updateStatus:
            writes += 1
            let input = try XCTUnwrap((body?["variables"] as? [String: Any])?["input"] as? [String: Any])
            XCTAssertEqual(input["projectId"] as? String, "project")
            XCTAssertEqual(input["itemId"] as? String, "card")
            let value = try XCTUnwrap(input["value"] as? [String: Any])
            if mode == .rejected {
                return (Data(#"{"data":{"updateProjectV2ItemFieldValue":null},"errors":[{"message":"Forbidden"}]}"#.utf8), response)
            }
            switch input["fieldId"] as? String {
            case "notes":
                XCTAssertEqual(value["text"] as? String, "hello")
                notes = "hello"
            case "points":
                XCTAssertEqual((value["number"] as? NSNumber)?.doubleValue, 5)
                points = 5
            case "sprint":
                XCTAssertEqual(value["iterationId"] as? String, "it-2")
                sprint = "it-2"
            case "priority":
                XCTAssertEqual(value["singleSelectOptionId"] as? String, "p0")
                priority = "p0"
            default:
                XCTFail("unexpected field")
            }
            data = ["updateProjectV2ItemFieldValue": ["projectV2Item": ["id": "card"]]]
        case Q.clearField:
            writes += 1
            let input = try XCTUnwrap((body?["variables"] as? [String: Any])?["input"] as? [String: Any])
            if input["fieldId"] as? String == "notes" { notes = "" }
            data = ["clearProjectV2ItemFieldValue": ["projectV2Item": ["id": "card"]]]
        default:
            throw URLError(.badURL)
        }
        return (try JSONSerialization.data(withJSONObject: ["data": data]), response)
    }

    private func project() -> [String: Any] {
        let fields: [[String: Any]] = [
            ["id": "status", "name": "Status", "dataType": "SINGLE_SELECT",
             "options": [["id": "todo", "name": "Todo"]]],
            ["id": "priority", "name": "Priority", "dataType": "SINGLE_SELECT",
             "options": [["id": "p0", "name": "P0"], ["id": "p1", "name": "P1"]]],
            ["id": "notes", "name": "Notes", "dataType": "TEXT"],
            ["id": "points", "name": "Points", "dataType": "NUMBER"],
            ["id": "sprint", "name": "Sprint", "dataType": "ITERATION",
             "configuration": ["iterations": [["id": "it-1", "title": "Sprint 1", "startDate": "2026-12-01", "duration": 14],
                                              ["id": "it-2", "title": "Sprint 2", "startDate": "2026-12-15", "duration": 14]],
                               "completedIterations": []]]
        ]
        var values: [[String: Any]] = [
            ["field": ["id": "status"], "optionId": "todo"],
            ["field": ["id": "priority"], "optionId": priority],
            ["field": ["id": "points"], "number": points],
            ["field": ["id": "sprint"], "iterationId": sprint, "title": sprint == "it-1" ? "Sprint 1" : "Sprint 2",
             "startDate": sprint == "it-1" ? "2026-12-01" : "2026-12-15", "duration": 14]
        ]
        if !notes.isEmpty { values.append(["field": ["id": "notes"], "text": notes]) }
        let content: [String: Any] = ["kind": "Issue", "id": "issue-A", "title": "Issue",
            "repository": ["nameWithOwner": "demo/acent-project"], "number": 165, "state": "OPEN",
            "assignees": ["nodes": [["login": "tester"]]]]
        let item: [String: Any] = ["id": "card", "type": "ISSUE", "isArchived": false, "content": content,
                                   "fieldValues": ["nodes": values]]
        return ["id": "project", "number": 1, "title": "ACENT Project", "closed": false, "owner": ["login": "demo"],
                "url": "https://example.org", "viewerCanUpdate": true,
                "repositories": ["nodes": []], "fields": ["nodes": fields],
                "items": ["nodes": [item], "totalCount": 1]]
    }
}

@MainActor
final class IssueProjectFieldTests: XCTestCase {
    private func setup(_ mode: IssueProjectFieldServer.Mode) async throws -> (AppStore, IssueProjectFieldServer, Project) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let store = AppStore(snapshotURL: url)
        let server = IssueProjectFieldServer(mode)
        await store.connect { _ in (server.client, "Test") }
        return (store, server, try XCTUnwrap(store.displayedProject("project")))
    }

    func testIssueDetailCanEditTextNumberIterationAndPriority() async throws {
        let (store, server, project) = try await setup(.success)
        let item = try XCTUnwrap(project.items.first)
        XCTAssertEqual(item.texts["notes"], "old")
        XCTAssertEqual(item.numbers["points"], 1)
        XCTAssertEqual(project.fields.first { $0.id == "sprint" }?.iterations.map(\.name), ["Sprint 1", "Sprint 2"])

        let notes = try XCTUnwrap(store.issueProjectFieldTarget(project, item, try XCTUnwrap(project.field("notes"))))
        await store.changeIssueProjectField(notes, raw: "hello")
        var updated = try XCTUnwrap(store.displayedProject(project.id))
        XCTAssertEqual(updated.items[0].texts["notes"], "hello")

        let points = try XCTUnwrap(store.issueProjectFieldTarget(updated, updated.items[0], try XCTUnwrap(updated.field("points"))))
        await store.changeIssueProjectField(points, raw: "5")
        updated = try XCTUnwrap(store.displayedProject(project.id))
        XCTAssertEqual(updated.items[0].numbers["points"], 5)

        let sprint = try XCTUnwrap(store.issueProjectFieldTarget(updated, updated.items[0], try XCTUnwrap(updated.field("sprint"))))
        await store.changeIssueProjectField(sprint, raw: "it-2")
        updated = try XCTUnwrap(store.displayedProject(project.id))
        XCTAssertEqual(updated.items[0].iterationIDs["sprint"], "it-2")

        let priority = try XCTUnwrap(store.issueProjectFieldTarget(updated, updated.items[0], try XCTUnwrap(updated.field("priority"))))
        await store.changeIssueProjectField(priority, raw: "p0")
        updated = try XCTUnwrap(store.displayedProject(project.id))
        XCTAssertEqual(updated.items[0].single["priority"], "p0")
        XCTAssertNil(store.statusErrors[project.id])
        let writes = await server.writes
        XCTAssertEqual(writes, 4)
    }

    func testRejectedIssueProjectFieldWriteRollsBack() async throws {
        let (store, server, project) = try await setup(.rejected)
        let item = try XCTUnwrap(project.items.first)
        let notes = try XCTUnwrap(store.issueProjectFieldTarget(project, item, try XCTUnwrap(project.field("notes"))))
        await store.changeIssueProjectField(notes, raw: "hello")
        XCTAssertEqual(store.displayedProject(project.id)?.items.first?.texts["notes"], "old")
        XCTAssertNotNil(store.statusErrors[project.id])
        let writes = await server.writes
        XCTAssertEqual(writes, 1)
    }
}
