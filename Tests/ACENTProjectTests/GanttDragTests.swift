import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class GanttDragTests: XCTestCase {
    private let startField = PField(id: "start", name: "Start date", dataType: "DATE", options: [])
    private let endField = PField(id: "end", name: "Target date", dataType: "DATE", options: [])
    private let iteration = PField(id: "sprint", name: "Sprint", dataType: "ITERATION", options: [])

    func testPixelDistanceSnapsToWholeDays() {
        XCTAssertEqual(GanttDrag.dayDelta(translation: 0, width: 300, totalDays: 30), 0)
        XCTAssertEqual(GanttDrag.dayDelta(translation: 10, width: 300, totalDays: 30), 1)
        XCTAssertEqual(GanttDrag.dayDelta(translation: 14, width: 300, totalDays: 30), 1)
        XCTAssertEqual(GanttDrag.dayDelta(translation: 16, width: 300, totalDays: 30), 2)
        XCTAssertEqual(GanttDrag.dayDelta(translation: -10, width: 300, totalDays: 30), -1)
        XCTAssertEqual(GanttDrag.dayDelta(translation: 25, width: 0, totalDays: 30), 0)
        XCTAssertEqual(GanttDrag.dayDelta(translation: 25, width: 300, totalDays: 0), 0)
    }

    func testDropIndexClampsToTimeline() {
        XCTAssertEqual(GanttDrag.dayIndex(at: 0, width: 310, totalDays: 31), 0)
        XCTAssertEqual(GanttDrag.dayIndex(at: 9, width: 310, totalDays: 31), 0)
        XCTAssertEqual(GanttDrag.dayIndex(at: 10, width: 310, totalDays: 31), 1)
        XCTAssertEqual(GanttDrag.dayIndex(at: 309, width: 310, totalDays: 31), 30)
        XCTAssertEqual(GanttDrag.dayIndex(at: 400, width: 310, totalDays: 31), 30)
        XCTAssertEqual(GanttDrag.dayIndex(at: -20, width: 310, totalDays: 31), 0)
        let lo = Fmt.day("2026-12-01")!
        XCTAssertEqual(Fmt.dayString(GanttDrag.date(at: 20, lo: lo, width: 310, totalDays: 31)), "2026-12-03")
    }

    func testMoveKeepsDurationAndShiftsBothEnds() throws {
        let span = Span(start: try day("2026-12-10"), end: try day("2026-12-14"))
        let moved = GanttDrag.moved(span, by: 3)
        XCTAssertEqual(Fmt.dayString(moved.start), "2026-12-13")
        XCTAssertEqual(Fmt.dayString(moved.end), "2026-12-17")
        XCTAssertEqual(Day.between(moved.start, moved.end), Day.between(span.start, span.end))

        let back = GanttDrag.preview(span, kind: .move, days: -2, canResize: true)
        XCTAssertEqual(Fmt.dayString(back.start), "2026-12-08")
        XCTAssertEqual(Fmt.dayString(back.end), "2026-12-12")
    }

    func testResizeClampsStartAndEndOrder() throws {
        let span = Span(start: try day("2026-12-10"), end: try day("2026-12-14"))

        let longer = GanttDrag.resizedStart(span, by: -2)
        XCTAssertEqual(Fmt.dayString(longer.start), "2026-12-08")
        XCTAssertEqual(Fmt.dayString(longer.end), "2026-12-14")

        let startClamped = GanttDrag.resizedStart(span, by: 10)
        XCTAssertEqual(Fmt.dayString(startClamped.start), "2026-12-14")
        XCTAssertEqual(Fmt.dayString(startClamped.end), "2026-12-14")

        let shorter = GanttDrag.resizedEnd(span, by: -1)
        XCTAssertEqual(Fmt.dayString(shorter.start), "2026-12-10")
        XCTAssertEqual(Fmt.dayString(shorter.end), "2026-12-13")

        let endClamped = GanttDrag.resizedEnd(span, by: -10)
        XCTAssertEqual(Fmt.dayString(endClamped.start), "2026-12-10")
        XCTAssertEqual(Fmt.dayString(endClamped.end), "2026-12-10")
    }

    func testSameDateFieldDisablesEdgeResize() throws {
        let span = Span(start: try day("2026-12-10"), end: try day("2026-12-10"))
        let same = SpanConfig.dates(start: startField, end: startField)
        XCTAssertFalse(GanttDrag.canResize(same))
        XCTAssertTrue(GanttDrag.canResize(.dates(start: startField, end: endField)))
        XCTAssertFalse(GanttDrag.canResize(.iteration(iteration)))

        let ignored = GanttDrag.preview(span, kind: .resizeEnd, days: 4, canResize: false)
        XCTAssertEqual(ignored, span)
        XCTAssertEqual(GanttDrag.kind(at: 2, barStart: 0, barEnd: 40, handle: 8, canResize: false), .move)
        XCTAssertEqual(GanttDrag.kind(at: 2, barStart: 0, barEnd: 40, handle: 8, canResize: true), .resizeStart)
        XCTAssertEqual(GanttDrag.kind(at: 20, barStart: 0, barEnd: 40, handle: 8, canResize: true), .move)
        XCTAssertEqual(GanttDrag.kind(at: 39, barStart: 0, barEnd: 40, handle: 8, canResize: true), .resizeEnd)
    }

    func testWritesMoveResizeAndDrop() throws {
        let dated = try datedItem(start: "2026-12-10", end: "2026-12-14")
        let cfg = SpanConfig.dates(start: startField, end: endField)
        let moved = GanttDrag.moved(try XCTUnwrap(project().span(dated, cfg)), by: 2)
        XCTAssertEqual(GanttDrag.writes(config: cfg, item: dated, span: moved), [
            GanttDateWrite(fieldID: "start", value: "2026-12-12"),
            GanttDateWrite(fieldID: "end", value: "2026-12-16")
        ])

        let resized = GanttDrag.resizedEnd(try XCTUnwrap(project().span(dated, cfg)), by: 1)
        XCTAssertEqual(GanttDrag.writes(config: cfg, item: dated, span: resized), [
            GanttDateWrite(fieldID: "end", value: "2026-12-15")
        ])

        let undated = try makeItem("loose", dates: [:])
        let drop = GanttDrag.dropped(on: try day("2026-12-20"))
        XCTAssertEqual(GanttDrag.writes(config: cfg, item: undated, span: drop), [
            GanttDateWrite(fieldID: "start", value: "2026-12-20"),
            GanttDateWrite(fieldID: "end", value: "2026-12-20")
        ])

        let single = SpanConfig.dates(start: startField, end: startField)
        XCTAssertEqual(GanttDrag.writes(config: single, item: undated, span: drop), [
            GanttDateWrite(fieldID: "start", value: "2026-12-20")
        ])
        XCTAssertTrue(GanttDrag.writes(config: .iteration(iteration), item: dated, span: moved).isEmpty)
        XCTAssertTrue(GanttDrag.writes(config: cfg, item: dated, span: try XCTUnwrap(project().span(dated, cfg))).isEmpty)
    }

    func testDisabledReasons() throws {
        let visible = try datedItem(start: "2026-12-10", end: "2026-12-14")
        let hidden = try hiddenItem()
        let dates = SpanConfig.dates(start: startField, end: endField)

        XCTAssertEqual(GanttDrag.block(config: .iteration(iteration), item: visible, canEdit: true, partial: false, saving: false), .iteration)
        XCTAssertEqual(GanttDrag.block(config: dates, item: hidden, canEdit: true, partial: false, saving: false), .hidden)
        XCTAssertEqual(GanttDrag.block(config: dates, item: visible, canEdit: true, partial: true, saving: false), .partial)
        XCTAssertEqual(GanttDrag.block(config: dates, item: visible, canEdit: false, partial: false, saving: false), .noPermission)
        XCTAssertEqual(GanttDrag.block(config: dates, item: visible, canEdit: true, partial: false, saving: true), .saving)
        XCTAssertNil(GanttDrag.block(config: dates, item: visible, canEdit: true, partial: false, saving: false))
        XCTAssertTrue(GanttDragBlock.iteration.help.contains("반복 주기"))
        XCTAssertTrue(GanttDragBlock.noPermission.help.contains("쓰기 권한"))
        XCTAssertTrue(GanttDragBlock.partial.help.contains("부분 조회"))
        XCTAssertTrue(GanttDragBlock.hidden.help.contains("숨김"))
    }

    private func day(_ value: String) throws -> Date {
        try XCTUnwrap(Fmt.day(value))
    }

    private func project() -> Project {
        Project(id: "p", number: 1, title: "Demo", desc: "", url: nil, closed: false, owner: "lee",
                repos: ["demo/app"], fields: [startField, endField], items: [],
                viewerCanUpdate: true, loadedAt: Date())
    }

    private func datedItem(start: String, end: String) throws -> PItem {
        try makeItem("card", dates: ["start": start, "end": end])
    }

    private func hiddenItem() throws -> PItem {
        let json: [String: Any] = [
            "id": "hidden", "type": "REDACTED", "isArchived": false,
            "content": NSNull(), "fieldValues": ["nodes": []]
        ]
        return PItem(try JSONDecoder().decode(ItemNode.self, from: JSONSerialization.data(withJSONObject: json)))
    }

    private func makeItem(_ id: String, dates: [String: String]) throws -> PItem {
        let values = dates.map { ["field": ["id": $0.key], "date": $0.value] }
        let json: [String: Any] = [
            "id": id, "type": "ISSUE", "isArchived": false,
            "content": ["id": id, "title": "카드", "kind": "Issue", "state": "OPEN",
                        "repository": ["nameWithOwner": "demo/app"], "number": 1],
            "fieldValues": ["nodes": values]
        ]
        return PItem(try JSONDecoder().decode(ItemNode.self, from: JSONSerialization.data(withJSONObject: json)))
    }
}

private actor GanttDateServer {
    enum Mode { case success, secondRejected, noAccess, partial }

    let mode: Mode
    private(set) var writes: [String] = []
    private(set) var reads = 0
    private var start = "2026-12-10"
    private var end = "2026-12-14"
    private var looseStart: String?
    private var looseEnd: String?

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
        let empty: [String: Any] = ["nodes": [String](), "pageInfo": ["hasNextPage": false, "endCursor": ""]]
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
            data = ["viewer": ["organizations": empty, "projectsV2": ["nodes": [projectSummary()], "pageInfo": ["hasNextPage": false]]]]
        case Q.projectDetail:
            reads += 1
            data = ["node": projectDetail()]
        case Q.updateStatus:
            let variables = body?["variables"] as? [String: Any]
            let input = try XCTUnwrap(variables?["input"] as? [String: Any])
            let field = try XCTUnwrap(input["fieldId"] as? String)
            let value = try XCTUnwrap((input["value"] as? [String: String])?["date"])
            writes.append("\(input["itemId"] as? String ?? ""):\(field)=\(value)")
            if mode == .secondRejected && writes.count == 2 {
                return (Data(#"{"data":{"updateProjectV2ItemFieldValue":null},"errors":[{"message":"Forbidden"}]}"#.utf8), response)
            }
            switch (input["itemId"] as? String, field) {
            case ("card", "start"): start = value
            case ("card", "end"): end = value
            case ("loose", "start"): looseStart = value
            case ("loose", "end"): looseEnd = value
            default: XCTFail("unexpected field \(field)")
            }
            data = ["updateProjectV2ItemFieldValue": ["projectV2Item": ["id": input["itemId"] as Any]]]
        default:
            throw URLError(.badURL)
        }
        return (try JSONSerialization.data(withJSONObject: ["data": data]), response)
    }

    private func projectSummary() -> [String: Any] {
        ["id": "project", "number": 1, "title": "Gantt", "closed": false, "owner": ["login": "demo"],
         "url": "https://example.org", "repositories": ["nodes": []], "items": ["totalCount": 2]]
    }

    private func projectDetail() -> [String: Any] {
        let fields: [[String: Any]] = [
            ["id": "start", "name": "Start date", "dataType": "DATE"],
            ["id": "end", "name": "Target date", "dataType": "DATE"]
        ]
        func item(_ id: String, start: String?, end: String?) -> [String: Any] {
            var values: [[String: Any]] = []
            if let start { values.append(["field": ["id": "start"], "date": start]) }
            if let end { values.append(["field": ["id": "end"], "date": end]) }
            let content: [String: Any] = ["kind": "Issue", "id": "issue-\(id)", "title": id,
                "repository": ["nameWithOwner": "demo/app"], "number": 1, "state": "OPEN"]
            return ["id": id, "type": "ISSUE", "isArchived": false, "content": content,
                    "fieldValues": ["nodes": values, "pageInfo": ["hasNextPage": false]]]
        }
        var nodes: [Any] = [item("card", start: start, end: end), item("loose", start: looseStart, end: looseEnd)]
        if mode == .partial { nodes.append(NSNull()) }
        return ["id": "project", "number": 1, "title": "Gantt", "closed": false, "owner": ["login": "demo"],
                "url": "https://example.org", "viewerCanUpdate": mode != .noAccess,
                "repositories": ["nodes": []],
                "fields": ["nodes": fields, "pageInfo": ["hasNextPage": false]],
                "items": ["nodes": nodes, "totalCount": nodes.count, "pageInfo": ["hasNextPage": false]]]
    }
}

@MainActor
final class GanttDateWriteTests: XCTestCase {
    private func setup(_ mode: GanttDateServer.Mode) async throws -> (AppStore, GanttDateServer, Project) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let store = AppStore(snapshotURL: url)
        let server = GanttDateServer(mode)
        await store.connect { _ in (server.client, "Test") }
        await store.loadProject("project", force: true)
        return (store, server, try XCTUnwrap(store.displayedProject("project")))
    }

    func testMoveWritesBothDatesAndReloadsOnce() async throws {
        let (store, server, project) = try await setup(.success)
        let item = try XCTUnwrap(project.items.first { $0.id == "card" })
        let cfg = try XCTUnwrap(project.spanConfig(nil))
        let moved = GanttDrag.moved(try XCTUnwrap(project.span(item, cfg)), by: 3)
        let readsBefore = await server.reads
        await store.changeDates(project, item: item, writes: GanttDrag.writes(config: cfg, item: item, span: moved))
        let updated = try XCTUnwrap(store.displayedProject(project.id)?.items.first { $0.id == "card" })
        XCTAssertEqual(updated.dates["start"], "2026-12-13")
        XCTAssertEqual(updated.dates["end"], "2026-12-17")
        XCTAssertNil(store.statusErrors[project.id])
        let writes = await server.writes
        let reads = await server.reads
        XCTAssertEqual(writes, ["card:start=2026-12-13", "card:end=2026-12-17"])
        XCTAssertEqual(reads, readsBefore + 1)
    }

    func testPartialWriteShowsActualDatesAndReason() async throws {
        let (store, server, project) = try await setup(.secondRejected)
        let item = try XCTUnwrap(project.items.first { $0.id == "card" })
        let cfg = try XCTUnwrap(project.spanConfig(nil))
        let moved = GanttDrag.moved(try XCTUnwrap(project.span(item, cfg)), by: 1)
        await store.changeDates(project, item: item, writes: GanttDrag.writes(config: cfg, item: item, span: moved))
        let updated = try XCTUnwrap(store.displayedProject(project.id)?.items.first { $0.id == "card" })
        XCTAssertEqual(updated.dates["start"], "2026-12-11")
        XCTAssertEqual(updated.dates["end"], "2026-12-14")
        let error = try XCTUnwrap(store.statusErrors[project.id])
        XCTAssertTrue(error.contains("Forbidden") || error.contains("반영되지 않았습니다"))
        XCTAssertTrue(error.contains("Target date"))
        XCTAssertTrue(error.contains("2026-12-14"))
        let writes = await server.writes
        XCTAssertEqual(writes.count, 2)
    }

    func testDropAssignsUndatedItem() async throws {
        let (store, server, project) = try await setup(.success)
        let item = try XCTUnwrap(project.items.first { $0.id == "loose" })
        let cfg = try XCTUnwrap(project.spanConfig(nil))
        XCTAssertNil(project.span(item, cfg))
        let drop = GanttDrag.dropped(on: try XCTUnwrap(Fmt.day("2026-12-22")))
        await store.changeDates(project, item: item, writes: GanttDrag.writes(config: cfg, item: item, span: drop))
        let updated = try XCTUnwrap(store.displayedProject(project.id))
        let loose = try XCTUnwrap(updated.items.first { $0.id == "loose" })
        XCTAssertEqual(loose.dates["start"], "2026-12-22")
        XCTAssertEqual(loose.dates["end"], "2026-12-22")
        XCTAssertNotNil(updated.span(loose, cfg))
        let writes = await server.writes
        XCTAssertEqual(writes, ["loose:start=2026-12-22", "loose:end=2026-12-22"])
    }

    func testNoWriteWithoutPermissionOrOnPartialProject() async throws {
        for mode in [GanttDateServer.Mode.noAccess, .partial] {
            let (store, server, project) = try await setup(mode)
            let item = try XCTUnwrap(project.items.first { $0.id == "card" })
            await store.changeDates(project, item: item, writes: [
                GanttDateWrite(fieldID: "start", value: "2026-12-20")
            ])
            let writes = await server.writes
            XCTAssertEqual(writes, [])
            XCTAssertEqual(store.displayedProject(project.id)?.items.first { $0.id == "card" }?.dates["start"], "2026-12-10")
        }
    }
}
