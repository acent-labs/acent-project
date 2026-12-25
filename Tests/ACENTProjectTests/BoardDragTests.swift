import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class BoardDragRuleTests: XCTestCase {
    private let status = PField(id: "status", name: "Status", dataType: "SINGLE_SELECT", options: [
        OptionNode(id: "todo", name: "Todo", color: "GRAY"),
        OptionNode(id: "doing", name: "In Progress", color: "YELLOW"),
        OptionNode(id: "done", name: "Done", color: "GREEN")
    ])
    private let priority = PField(id: "priority", name: "Priority", dataType: "SINGLE_SELECT", options: [
        OptionNode(id: "high", name: "High", color: nil),
        OptionNode(id: "low", name: "Low", color: nil)
    ])
    private let size = PField(id: "size", name: "Size", dataType: "SINGLE_SELECT", options: [
        OptionNode(id: "s", name: "S", color: nil),
        OptionNode(id: "m", name: "M", color: nil)
    ])

    private func project(canUpdate: Bool = true) -> Project {
        Project(id: "project", number: 1, title: "Demo", desc: "", url: nil, closed: false, owner: "demo",
                repos: [], fields: [status, priority, size], items: [], viewerCanUpdate: canUpdate, loadedAt: Date())
    }

    func testStatusAndPriorityGroupsAcceptMovesAndUnassignedClears() {
        let p = project()
        XCTAssertEqual(BoardDrag.drop(columnID: "doing", original: "todo", groupField: status, project: p, canEdit: true),
                       .move("doing"))
        XCTAssertEqual(BoardDrag.drop(columnID: "low", original: "high", groupField: priority, project: p, canEdit: true),
                       .move("low"))
        XCTAssertEqual(BoardDrag.drop(columnID: BoardDrag.unassignedID, original: "todo", groupField: status,
                                      project: p, canEdit: true), .clear)
        XCTAssertEqual(BoardDrag.drop(columnID: BoardDrag.unassignedID, original: "high", groupField: priority,
                                      project: p, canEdit: true), .clear)
        XCTAssertEqual(BoardDrag.targetName(.move("doing"), field: status), "In Progress")
        XCTAssertEqual(BoardDrag.targetName(.clear, field: status), "미지정")
    }

    func testCurrentColumnUnknownColumnAndAlreadyUnassignedAreRejected() {
        let p = project()
        XCTAssertEqual(BoardDrag.drop(columnID: "todo", original: "todo", groupField: status, project: p, canEdit: true),
                       .none)
        XCTAssertEqual(BoardDrag.drop(columnID: "missing", original: "todo", groupField: status, project: p, canEdit: true),
                       .none)
        XCTAssertEqual(BoardDrag.drop(columnID: BoardDrag.unassignedID, original: nil, groupField: status,
                                      project: p, canEdit: true), .none)
        XCTAssertEqual(BoardDrag.drop(columnID: nil, original: "todo", groupField: status, project: p, canEdit: true),
                       .none)
        XCTAssertNil(BoardDrag.targetName(.none, field: status))
    }

    func testOtherSingleSelectFieldsAndMissingPermissionCannotDrop() {
        let p = project()
        XCTAssertFalse(BoardDrag.isWritableGroup(size, project: p))
        XCTAssertEqual(BoardDrag.drop(columnID: "m", original: "s", groupField: size, project: p, canEdit: true), .none)
        XCTAssertEqual(BoardDrag.drop(columnID: BoardDrag.unassignedID, original: "s", groupField: size,
                                      project: p, canEdit: true), .none)
        XCTAssertEqual(BoardDrag.drop(columnID: "doing", original: "todo", groupField: status, project: p, canEdit: false),
                       .none)
        XCTAssertEqual(BoardDrag.drop(columnID: BoardDrag.unassignedID, original: "todo", groupField: status,
                                      project: p, canEdit: false), .none)
        XCTAssertEqual(BoardDrag.highlight(columnID: "doing", original: "todo", groupField: status,
                                           project: p, canEdit: false, dragging: true), .blocked)
        XCTAssertEqual(BoardDrag.highlight(columnID: "todo", original: "todo", groupField: status,
                                           project: p, canEdit: true, dragging: true), .current)
        XCTAssertEqual(BoardDrag.highlight(columnID: "doing", original: "todo", groupField: status,
                                           project: p, canEdit: true, dragging: true), .allowed)
        XCTAssertEqual(BoardDrag.highlight(columnID: BoardDrag.unassignedID, original: "todo", groupField: status,
                                           project: p, canEdit: true, dragging: true), .allowed)
    }

    func testEmptyUnassignedColumnAppearsOnlyWhileDraggingWritableGroups() {
        let p = project()
        XCTAssertFalse(BoardDrag.showsUnassignedColumn(itemCount: 0, groupField: status, project: p, dragging: false))
        XCTAssertTrue(BoardDrag.showsUnassignedColumn(itemCount: 0, groupField: status, project: p, dragging: true))
        XCTAssertTrue(BoardDrag.showsUnassignedColumn(itemCount: 0, groupField: priority, project: p, dragging: true))
        XCTAssertFalse(BoardDrag.showsUnassignedColumn(itemCount: 0, groupField: size, project: p, dragging: true))
        XCTAssertTrue(BoardDrag.showsUnassignedColumn(itemCount: 2, groupField: size, project: p, dragging: false))
    }
}

private actor BoardDragServer {
    enum Mode { case success, rejected, lostResponse, offline, readOnly, noAccess, partial }

    let mode: Mode
    private(set) var writes = 0
    private(set) var clears = 0
    private(set) var reads = 0
    private var status: String? = "todo"
    private var priority: String? = "high"

    init(_ mode: Mode) { self.mode = mode }

    nonisolated var client: GitHubClient {
        GitHubClient(token: "") { try await self.respond($0) }
    }

    private func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        let scopes = mode == .readOnly ? "read:project" : "project"
        let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
            headerFields: ["X-OAuth-Scopes": scopes]))
        if url.path == "/user" { return (Data(#"{"login":"tester"}"#.utf8), response) }
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any]
        let empty = ["nodes": [String]()]
        var data: [String: Any] = [:]
        var errors: [[String: Any]] = []
        switch body?["query"] as? String {
        case Q.viewer:
            data = ["viewer": ["id": "tester", "login": "tester", "organizations": empty]]
        case Q.viewerRepos:
            data = ["viewer": ["repositories": empty]]
        case Q.dashboard:
            let result = ["issueCount": 0]
            data = ["review": result, "mine": result, "assigned": result]
        case Q.projects:
            data = ["viewer": ["organizations": empty, "projectsV2": ["nodes": [summary()]]]]
        case Q.projectDetail:
            reads += 1
            if (writes > 0 || clears > 0) && mode == .offline { throw URLError(.notConnectedToInternet) }
            data = ["node": project()]
            if mode == .partial {
                errors.append(["message": "Resource not accessible by personal access token", "type": "FORBIDDEN",
                               "path": ["node", "items", "nodes", 0, "content"]])
            }
        case Q.updateStatus:
            writes += 1
            let input = try XCTUnwrap((body?["variables"] as? [String: Any])?["input"] as? [String: Any])
            XCTAssertEqual(input["projectId"] as? String, "project")
            XCTAssertEqual(input["itemId"] as? String, "card")
            let value = try XCTUnwrap(input["value"] as? [String: String])
            if mode == .rejected {
                return (Data(#"{"data":{"updateProjectV2ItemFieldValue":null},"errors":[{"message":"Forbidden"}]}"#.utf8), response)
            }
            switch input["fieldId"] as? String {
            case "status": status = try XCTUnwrap(value["singleSelectOptionId"])
            case "priority": priority = try XCTUnwrap(value["singleSelectOptionId"])
            default: XCTFail("Unexpected field")
            }
            if mode == .lostResponse { throw URLError(.timedOut) }
            data = ["updateProjectV2ItemFieldValue": ["projectV2Item": ["id": "card"]]]
        case Q.clearField:
            clears += 1
            let input = try XCTUnwrap((body?["variables"] as? [String: Any])?["input"] as? [String: Any])
            XCTAssertEqual(input["projectId"] as? String, "project")
            XCTAssertEqual(input["itemId"] as? String, "card")
            XCTAssertNil(input["value"])
            if mode == .rejected {
                return (Data(#"{"data":{"clearProjectV2ItemFieldValue":null},"errors":[{"message":"Forbidden"}]}"#.utf8), response)
            }
            switch input["fieldId"] as? String {
            case "status": status = nil
            case "priority": priority = nil
            default: XCTFail("Unexpected field")
            }
            if mode == .lostResponse { throw URLError(.timedOut) }
            data = ["clearProjectV2ItemFieldValue": ["projectV2Item": ["id": "card"]]]
        default:
            throw URLError(.badURL)
        }
        return (try JSONSerialization.data(withJSONObject: ["data": data, "errors": errors]), response)
    }

    private func summary() -> [String: Any] {
        ["id": "project", "number": 1, "title": "ACENT Project", "closed": false,
         "url": "https://example.org", "items": ["totalCount": 2], "repositories": ["nodes": []]]
    }

    private func project() -> [String: Any] {
        let statusField: [String: Any] = ["id": "status", "name": "Status", "dataType": "SINGLE_SELECT",
            "options": [["id": "todo", "name": "Todo", "color": "GRAY"],
                        ["id": "doing", "name": "In Progress", "color": "YELLOW"],
                        ["id": "done", "name": "Done", "color": "GREEN"]]]
        let priorityField: [String: Any] = ["id": "priority", "name": "Priority", "dataType": "SINGLE_SELECT",
            "options": [["id": "high", "name": "High"], ["id": "low", "name": "Low"]]]
        let sizeField: [String: Any] = ["id": "size", "name": "Size", "dataType": "SINGLE_SELECT",
            "options": [["id": "s", "name": "S"], ["id": "m", "name": "M"]]]
        func values(status: String?, priority: String?) -> [[String: Any]] {
            var rows: [[String: Any]] = [["field": ["id": "size"], "optionId": "s"]]
            if let status { rows.append(["field": ["id": "status"], "optionId": status]) }
            if let priority { rows.append(["field": ["id": "priority"], "optionId": priority]) }
            return rows
        }
        func item(_ id: String, _ title: String, status: String?, priority: String?, number: Int) -> [String: Any] {
            var content: [String: Any] = ["kind": "Issue", "id": "issue-\(id)", "title": title,
                "repository": ["nameWithOwner": "demo/acent-project"], "number": number, "state": "OPEN",
                "assignees": ["nodes": [["login": "tester"]]]]
            if mode == .partial && id == "card" {
                content = [:]
            }
            var node: [String: Any] = ["id": id, "type": "ISSUE", "isArchived": false,
                                       "fieldValues": ["nodes": values(status: status, priority: priority)]]
            if mode == .partial && id == "card" {
                node["content"] = NSNull()
            } else {
                node["content"] = content
            }
            return node
        }
        let items = [item("card", "보드 카드", status: status, priority: priority, number: 96),
                     item("open", "미지정 카드", status: nil, priority: nil, number: 97)]
        return ["id": "project", "number": 1, "title": "ACENT Project", "closed": false, "owner": ["login": "demo"],
                "url": "https://example.org", "viewerCanUpdate": mode != .noAccess,
                "repositories": ["nodes": []], "fields": ["nodes": [priorityField, statusField, sizeField]],
                "items": ["nodes": items, "totalCount": items.count]]
    }
}

@MainActor
final class BoardDragWriteTests: XCTestCase {
    private func setup(_ mode: BoardDragServer.Mode) async throws -> (AppStore, BoardDragServer, Project) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let store = AppStore(snapshotURL: url)
        let server = BoardDragServer(mode)
        await store.connect { _ in (server.client, "Test") }
        return (store, server, try XCTUnwrap(store.displayedProject("project")))
    }

    func testPriorityMoveAndStatusClearUseExistingWritePath() async throws {
        for mode in [BoardDragServer.Mode.success, .lostResponse] {
            let (store, server, project) = try await setup(mode)
            store.groupPrefs[project.id] = "priority"
            let item = try XCTUnwrap(project.items.first { $0.id == "card" })
            let priority = try XCTUnwrap(project.priorityField)
            XCTAssertEqual(store.groupField(project)?.id, "priority")
            let card = try XCTUnwrap(store.fieldTarget(project, item, priority))
            XCTAssertEqual(BoardDrag.drop(columnID: "low", original: card.original, groupField: priority,
                                          project: project, canEdit: store.canEditFields(project)), .move("low"))
            await store.changeField(card, to: "low")
            var updated = try XCTUnwrap(store.displayedProject(project.id))
            XCTAssertEqual(updated.items.first { $0.id == "card" }?.single["priority"], "low")
            XCTAssertEqual(updated.items.first { $0.id == "card" }?.single["status"], "todo")
            XCTAssertNil(store.statusErrors[project.id])

            store.groupPrefs[project.id] = "status"
            updated = try XCTUnwrap(store.displayedProject(project.id))
            let statusItem = try XCTUnwrap(updated.items.first { $0.id == "card" })
            let status = try XCTUnwrap(updated.explicitStatus)
            let statusCard = try XCTUnwrap(store.fieldTarget(updated, statusItem, status))
            XCTAssertEqual(BoardDrag.drop(columnID: BoardDrag.unassignedID, original: statusCard.original,
                                          groupField: status, project: updated, canEdit: true), .clear)
            await store.clearField(statusCard)
            let cleared = try XCTUnwrap(store.displayedProject(project.id))
            XCTAssertNil(cleared.items.first { $0.id == "card" }?.single["status"])
            XCTAssertEqual(cleared.items.first { $0.id == "card" }?.single["priority"], "low")
            XCTAssertNil(store.statusErrors[project.id])
            let totals = await (server.writes, server.clears)
            XCTAssertEqual(totals.0, 1)
            XCTAssertEqual(totals.1, 1)
        }
    }

    func testPriorityClearAndUnassignedNoOp() async throws {
        let (store, server, project) = try await setup(.success)
        let item = try XCTUnwrap(project.items.first { $0.id == "card" })
        let unset = try XCTUnwrap(project.items.first { $0.id == "open" })
        let priority = try XCTUnwrap(project.priorityField)
        let status = try XCTUnwrap(project.explicitStatus)
        let card = try XCTUnwrap(store.fieldTarget(project, item, priority))
        await store.clearField(card)
        let updated = try XCTUnwrap(store.displayedProject(project.id))
        XCTAssertNil(updated.items.first { $0.id == "card" }?.single["priority"])
        XCTAssertEqual(updated.items.first { $0.id == "card" }?.single["status"], "todo")

        let alreadyClear = try XCTUnwrap(store.fieldTarget(updated, unset, status))
        await store.clearField(alreadyClear)
        let size = try XCTUnwrap(updated.field("size"))
        XCTAssertNil(store.fieldTarget(updated, item, size))
        let writes = await (server.writes, server.clears)
        XCTAssertEqual(writes.0, 0)
        XCTAssertEqual(writes.1, 1)
    }

    func testPermissionAndPartialAccessBlockBoardWrites() async throws {
        for mode in [BoardDragServer.Mode.readOnly, .noAccess, .partial] {
            let (store, server, project) = try await setup(mode)
            let item = project.items.first { $0.id == "card" } ?? project.items[0]
            if mode == .partial { XCTAssertTrue(project.cardAccess.isPartial) }
            XCTAssertFalse(store.canEditFields(project))
            XCTAssertNil(store.statusCard(project, item))
            if let status = project.explicitStatus {
                XCTAssertNil(store.fieldTarget(project, item, status))
                XCTAssertEqual(BoardDrag.drop(columnID: "doing", original: "todo", groupField: status,
                                              project: project, canEdit: store.canEditFields(project)), .none)
            }
            let writes = await (server.writes, server.clears)
            XCTAssertEqual(writes.0, 0)
            XCTAssertEqual(writes.1, 0)
        }
    }

    func testClearRejectionAndOfflineRestoreActualValue() async throws {
        for mode in [BoardDragServer.Mode.rejected, .offline] {
            let (store, server, project) = try await setup(mode)
            let item = try XCTUnwrap(project.items.first { $0.id == "card" })
            let status = try XCTUnwrap(project.explicitStatus)
            let card = try XCTUnwrap(store.fieldTarget(project, item, status))
            await store.clearField(card)
            XCTAssertEqual(store.displayedProject(project.id)?.items.first { $0.id == "card" }?.single["status"], "todo")
            XCTAssertNotNil(store.statusErrors[project.id])
            XCTAssertFalse(store.isSavingStatus(project.id))
            if mode == .offline {
                XCTAssertNil(store.fieldTarget(try XCTUnwrap(store.displayedProject(project.id)), item, status))
            }
            let clears = await server.clears
            XCTAssertEqual(clears, 1)
        }
    }

    func testInvalidClearTargetsDoNotWrite() async throws {
        let (store, server, project) = try await setup(.success)
        let item = try XCTUnwrap(project.items.first { $0.id == "card" })
        let status = try XCTUnwrap(store.fieldTarget(project, item, try XCTUnwrap(project.explicitStatus)))
        await store.changeField(status, to: "todo")
        await store.changeField(status, to: "")
        let writes = await (server.writes, server.clears)
        XCTAssertEqual(writes.0, 0)
        XCTAssertEqual(writes.1, 0)
        XCTAssertEqual(store.displayedProject(project.id)?.items.first { $0.id == "card" }?.single["status"], "todo")
    }
}
