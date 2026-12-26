import XCTest
@testable import ACENTProjectCore

final class ProjectStatusGroupingTests: XCTestCase {
    func testCustomStatusOrderAndUnassignedFallback() {
        let project = makeProject(
            fields: [statusField(options: [
                ("review", "In Review"),
                ("todo", "Todo"),
                ("doing", "In Progress"),
                ("done", "Done")
            ])],
            items: [
                item("a", status: "todo"),
                item("b", status: "doing"),
                item("c", status: nil),
                item("d", status: "review"),
                item("e", status: "missing-option")
            ]
        )

        let columns = ProjectStatusGrouping.columns(for: project)
        XCTAssertEqual(columns.map(\.name), ["In Review", "Todo", "In Progress", "Done", L10n.t("미지정")])
        XCTAssertEqual(columns.map(\.id).dropLast(), ["review", "todo", "doing", "done"])
        XCTAssertEqual(columns.last?.id, ProjectStatusGrouping.unassignedID)
        XCTAssertEqual(columns[0].items.map(\.id), ["d"])
        XCTAssertEqual(columns[1].items.map(\.id), ["a"])
        XCTAssertEqual(columns[2].items.map(\.id), ["b"])
        XCTAssertTrue(columns[3].items.isEmpty)
        XCTAssertEqual(Set(columns[4].items.map(\.id)), ["c", "e"])
    }

    func testFilterShowsOnlyTheSelectedStatus() {
        let project = makeProject(
            fields: [statusField()],
            items: [item("a", status: "todo"), item("b", status: "doing"), item("c", status: "todo")]
        )
        let columns = ProjectStatusGrouping.columns(for: project)
        XCTAssertEqual(ProjectStatusGrouping.visibleColumns(columns, filterID: nil).map(\.id), columns.map(\.id))
        XCTAssertEqual(ProjectStatusGrouping.visibleColumns(columns, filterID: "").map(\.id), columns.map(\.id))

        let todo = ProjectStatusGrouping.visibleColumns(columns, filterID: "todo")
        XCTAssertEqual(todo.map(\.id), ["todo"])
        XCTAssertEqual(todo[0].items.map(\.id), ["a", "c"])

        let unassigned = ProjectStatusGrouping.visibleColumns(
            ProjectStatusGrouping.columns(for: makeProject(fields: [statusField()], items: [item("z", status: nil)])),
            filterID: ProjectStatusGrouping.unassignedID
        )
        XCTAssertEqual(unassigned.map(\.id), [ProjectStatusGrouping.unassignedID])
        XCTAssertEqual(unassigned[0].items.map(\.id), ["z"])
    }

    func testStatusChangeMovesItemIntoTheNewColumn() {
        var moving = item("card", status: "todo")
        var project = makeProject(fields: [statusField()], items: [moving, item("other", status: "doing")])
        XCTAssertEqual(ProjectStatusGrouping.columnID(for: moving, in: project), "todo")

        moving.single["status"] = "done"
        project.items[0] = moving
        let columns = ProjectStatusGrouping.columns(for: project)
        XCTAssertEqual(columns.first { $0.id == "todo" }?.items.map(\.id), [])
        XCTAssertEqual(columns.first { $0.id == "done" }?.items.map(\.id), ["card"])
        XCTAssertEqual(ProjectStatusGrouping.columnID(for: moving, in: project), "done")
    }

    func testProjectsWithoutStatusFallBackToOpenAndClosed() {
        let open = item("open", status: nil, state: "OPEN")
        let closed = item("closed", status: nil, state: "CLOSED")
        let merged = item("merged", status: nil, kind: .pr, state: "MERGED")
        let project = makeProject(fields: [
            PField(id: "priority", name: "Priority", dataType: "SINGLE_SELECT", options: [
                OptionNode(id: "p0", name: "P0", color: nil)
            ])
        ], items: [open, closed, merged])

        XCTAssertNil(ProjectStatusGrouping.statusField(in: project))
        let columns = ProjectStatusGrouping.columns(for: project)
        XCTAssertEqual(columns.map(\.id), [ProjectStatusGrouping.openFallbackID, ProjectStatusGrouping.closedFallbackID])
        XCTAssertEqual(columns.map(\.name), [L10n.t("열림"), L10n.t("닫힘")])
        XCTAssertEqual(columns[0].items.map(\.id), ["open"])
        XCTAssertEqual(columns[1].items.map(\.id), ["closed", "merged"])
    }

    func testNamedStatusFieldWinsOverOtherSingleSelects() {
        let project = makeProject(
            fields: [
                PField(id: "priority", name: "Priority", dataType: "SINGLE_SELECT", options: [
                    OptionNode(id: "p0", name: "P0", color: nil)
                ]),
                PField(id: "state", name: "진행 상태", dataType: "SINGLE_SELECT", options: [
                    OptionNode(id: "now", name: "Now", color: nil),
                    OptionNode(id: "later", name: "Later", color: nil)
                ])
            ],
            items: [item("a", field: "state", status: "later")]
        )
        XCTAssertEqual(ProjectStatusGrouping.statusField(in: project)?.id, "state")
        XCTAssertEqual(ProjectStatusGrouping.columns(for: project).map(\.name), ["Now", "Later"])
        XCTAssertEqual(ProjectStatusGrouping.columns(for: project)[1].items.map(\.id), ["a"])
    }

    func testGroupingUsesEveryLoadedItemBeyondOnePage() {
        let items = (1...120).map { index in
            item("item-\(index)", status: index.isMultiple(of: 2) ? "todo" : "doing")
        }
        let columns = ProjectStatusGrouping.columns(for: makeProject(fields: [statusField()], items: items))
        XCTAssertEqual(columns.first { $0.id == "todo" }?.count, 60)
        XCTAssertEqual(columns.first { $0.id == "doing" }?.count, 60)
        XCTAssertEqual(columns.flatMap(\.items).count, 120)
    }

    func testCachedProjectKeepsStatusGrouping() {
        let original = makeProject(
            fields: [statusField()],
            items: [item("a", status: "todo"), item("b", status: "done"), item("c", status: nil)]
        )
        let restored = CachedProject(original).project
        XCTAssertEqual(
            ProjectStatusGrouping.columns(for: restored).map { ($0.id, $0.items.map(\.id)) }.map { "\($0.0):\($0.1.joined(separator: ","))" },
            ProjectStatusGrouping.columns(for: original).map { ($0.id, $0.items.map(\.id)) }.map { "\($0.0):\($0.1.joined(separator: ","))" }
        )
        XCTAssertEqual(ProjectStatusGrouping.columns(for: restored).first { $0.id == "todo" }?.items.map(\.id), ["a"])
        XCTAssertEqual(ProjectStatusGrouping.columns(for: restored).last?.id, ProjectStatusGrouping.unassignedID)
    }

    private func statusField(options: [(String, String)] = [("todo", "Todo"), ("doing", "In Progress"), ("done", "Done")]) -> PField {
        PField(id: "status", name: "Status", dataType: "SINGLE_SELECT", options: options.map {
            OptionNode(id: $0.0, name: $0.1, color: nil)
        })
    }

    private func item(_ id: String, field: String = "status", status: String?, kind: WorkKind = .issue, state: String = "OPEN") -> PItem {
        var work = Work(placeholder: id, title: id, kind: kind)
        work.state = state
        work.repo = "acent-labs/acent-project"
        work.number = 1
        var single: [String: String] = [:]
        if let status { single[field] = status }
        return PItem(id: id, type: kind == .pr ? "PULL_REQUEST" : "ISSUE", work: work, updated: nil,
                     single: single, dates: [:], iters: [:])
    }

    private func makeProject(fields: [PField], items: [PItem]) -> Project {
        Project(id: "project", number: 5, title: "ACENT Project", desc: "", url: nil, closed: false,
                owner: "acent-labs", repos: ["acent-labs/acent-project"], fields: fields, items: items,
                viewerCanUpdate: true, loadedAt: Date())
    }
}
