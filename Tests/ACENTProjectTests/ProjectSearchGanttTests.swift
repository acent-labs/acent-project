import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class ProjectSearchGanttTests: XCTestCase {
    func testSearchMatchesTitleNumberAndRepository() throws {
        let items = try [
            item("a", title: "간트 검색", number: 93, repo: "acent-labs/acent-project"),
            item("b", title: "로그인 풀림", number: 91, repo: "acent-labs/acent-project"),
            item("c", title: "다른 저장소", number: 12, repo: "demo/other-app"),
            item("d", title: "초안 메모", kind: "DraftIssue", type: "DRAFT_ISSUE")
        ]

        XCTAssertEqual(ids(filter(items, search: "간트")), ["a"])
        XCTAssertEqual(ids(filter(items, search: "  로그인  ")), ["b"])
        XCTAssertEqual(ids(filter(items, search: "#93")), ["a"])
        XCTAssertEqual(ids(filter(items, search: "93")), ["a"])
        XCTAssertEqual(ids(filter(items, search: "acent-project")), ["a", "b"])
        XCTAssertEqual(ids(filter(items, search: "acent-labs/acent-project")), ["a", "b"])
        XCTAssertEqual(ids(filter(items, search: "OTHER-APP")), ["c"])
        XCTAssertEqual(ids(filter(items, search: "초안")), ["d"])
        XCTAssertEqual(ids(filter(items, search: "없는검색어")), [])
        XCTAssertEqual(ids(filter(items, search: "   ")), ["a", "b", "c", "d"])
    }

    func testSearchCombinesWithRepoAndAssigneeFilters() throws {
        let items = try [
            item("a", title: "간트 검색", number: 93, repo: "acent-labs/acent-project", assignees: ["lee"]),
            item("b", title: "간트 차트", number: 94, repo: "demo/other-app", assignees: ["lee"]),
            item("c", title: "간트 축", number: 95, repo: "acent-labs/acent-project", assignees: [])
        ]

        XCTAssertEqual(ids(filter(items, repo: "acent-labs/acent-project", search: "간트")), ["a", "c"])
        XCTAssertEqual(ids(filter(items, assignee: "lee", search: "#94")), ["b"])
        XCTAssertEqual(ids(filter(items, assignee: ProjectViewFilter.noneKey, search: "간트")), ["c"])
        XCTAssertEqual(ids(filter(items, repo: ProjectViewFilter.draftKey, search: "간트")), [])
    }

    func testGanttCountsBarsAndUndatedItemsSeparately() throws {
        let start = PField(id: "start", name: "Start date", dataType: "DATE", options: [])
        let end = PField(id: "end", name: "Target date", dataType: "DATE", options: [])
        let dated = try (1...4).map { (index: Int) in
            try item("dated-\(index)", title: "막대 \(index)", number: index, repo: "demo/app",
                     dates: ["start": "2026-12-01", "end": "2026-12-10"])
        }
        let undated = try (1...31).map { (index: Int) in
            try item("undated-\(index)", title: "날짜 없음 \(index)", number: 100 + index, repo: "demo/app")
        }
        let project = Project(id: "p", number: 1, title: "Demo", desc: "", url: nil, closed: false, owner: "lee",
                              repos: ["demo/app"], fields: [start, end], items: dated + undated,
                              viewerCanUpdate: true, loadedAt: Date())
        let config = try XCTUnwrap(project.spanConfig(nil))
        let split = GanttUndatedDisplay.split(project.items, project: project, config: config)

        XCTAssertEqual(split.dated.count, 4)
        XCTAssertEqual(split.undated.count, 31)
        XCTAssertEqual(GanttUndatedDisplay.headerCount(bars: split.dated.count, undated: split.undated.count),
                       "막대 4 · 날짜 없음 31")
    }

    func testGanttUndatedPreviewShowsRemainingAndSearchShowsAll() throws {
        let undated = try (1...35).map { (index: Int) in
            try item("u-\(index)", title: index == 35 ? "숨은 검색 대상" : "항목 \(index)",
                     number: index, repo: "demo/app")
        }

        let collapsed = GanttUndatedDisplay.visible(undated, searching: false, expanded: false)
        XCTAssertEqual(collapsed.count, 30)
        XCTAssertEqual(GanttUndatedDisplay.remaining(undated, searching: false, expanded: false), 5)
        XCTAssertFalse(collapsed.contains { $0.work.title == "숨은 검색 대상" })

        let expanded = GanttUndatedDisplay.visible(undated, searching: false, expanded: true)
        XCTAssertEqual(expanded.count, 35)
        XCTAssertEqual(GanttUndatedDisplay.remaining(undated, searching: false, expanded: true), 0)

        let matches = ProjectViewFilter.items(undated, repo: "", assignee: "", search: "숨은 검색")
        XCTAssertEqual(matches.count, 1)
        let searched = GanttUndatedDisplay.visible(matches, searching: true, expanded: false)
        XCTAssertEqual(searched.map(\.work.title), ["숨은 검색 대상"])
        XCTAssertEqual(GanttUndatedDisplay.remaining(matches, searching: true, expanded: false), 0)

        let manyMatches = ProjectViewFilter.items(undated, repo: "", assignee: "", search: "항목")
        XCTAssertEqual(manyMatches.count, 34)
        XCTAssertEqual(GanttUndatedDisplay.visible(manyMatches, searching: true, expanded: false).count, 34)
        XCTAssertEqual(GanttUndatedDisplay.remaining(manyMatches, searching: true, expanded: false), 0)
    }

    func testGanttUndatedAtOrBelowLimitShowsEveryItem() throws {
        let undated = try (1...30).map { (index: Int) in
            try item("u-\(index)", title: "항목 \(index)", number: index, repo: "demo/app")
        }
        XCTAssertEqual(GanttUndatedDisplay.visible(undated, searching: false, expanded: false).count, 30)
        XCTAssertEqual(GanttUndatedDisplay.remaining(undated, searching: false, expanded: false), 0)
    }

    private func filter(_ items: [PItem], repo: String = "", assignee: String = "", search: String) -> [PItem] {
        ProjectViewFilter.items(items, repo: repo, assignee: assignee, search: search)
    }

    private func ids(_ items: [PItem]) -> [String] { items.map(\.id) }

    private func item(_ id: String, title: String, number: Int? = nil, repo: String? = nil,
                      kind: String = "Issue", type: String = "ISSUE", assignees: [String] = [],
                      dates: [String: String] = [:]) throws -> PItem {
        var content: [String: Any] = ["id": id, "title": title, "kind": kind, "state": "OPEN"]
        if let number { content["number"] = number }
        if let repo { content["repository"] = ["nameWithOwner": repo] }
        if !assignees.isEmpty {
            content["assignees"] = ["nodes": assignees.map { ["login": $0] }]
        }
        let values = dates.map { ["field": ["id": $0.key], "date": $0.value] }
        let json: [String: Any] = [
            "id": id, "type": type, "isArchived": false,
            "content": content, "fieldValues": ["nodes": values]
        ]
        return PItem(try JSONDecoder().decode(ItemNode.self, from: JSONSerialization.data(withJSONObject: json)))
    }
}
