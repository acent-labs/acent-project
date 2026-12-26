import XCTest
@testable import ACENTProjectCore

final class IssueStatusGroupingTests: XCTestCase {
    func testRepositoryIssuesUseLinkedProjectStatusOrder() throws {
        let project = project(
            items: [
                ("i-1", "todo"),
                ("i-2", "doing"),
                ("i-3", "done")
            ]
        )
        let issues = [
            try issue(id: "i-3", number: 3, state: "CLOSED"),
            try issue(id: "i-1", number: 1, state: "OPEN"),
            try issue(id: "i-2", number: 2, state: "OPEN"),
            try issue(id: "i-9", number: 9, state: "OPEN")
        ]
        let columns = IssueStatusGrouping.columns(issues: issues, projects: [project], repo: "acent-labs/acent-project")
        XCTAssertEqual(columns.map(\.name), ["Todo", "In Progress", "Done", L10n.t("미지정")])
        XCTAssertEqual(columns[0].issues.map(\.id), ["i-1"])
        XCTAssertEqual(columns[1].issues.map(\.id), ["i-2"])
        XCTAssertEqual(columns[2].issues.map(\.id), ["i-3"])
        XCTAssertEqual(columns[3].issues.map(\.id), ["i-9"])
    }

    func testLaterStatusesStayVisibleWhenBacklogIsLong() throws {
        var items: [(String, String)] = (1...30).map { ("backlog-\($0)", "todo") }
        items.append(("doing-1", "doing"))
        items.append(("done-1", "done"))
        let project = project(items: items)
        let issues = try items.enumerated().map { index, pair in
            try issue(id: pair.0, number: index + 1, state: pair.1 == "done" ? "CLOSED" : "OPEN")
        }
        let columns = IssueStatusGrouping.columns(issues: issues, projects: [project], repo: "acent-labs/acent-project")
        XCTAssertEqual(columns.first { $0.id == "todo" }?.count, 30)
        XCTAssertEqual(columns.first { $0.id == "doing" }?.issues.map(\.id), ["doing-1"])
        XCTAssertEqual(columns.first { $0.id == "done" }?.issues.map(\.id), ["done-1"])
    }

    func testIssuesWithoutProjectStatusFallBackToOpenAndClosed() throws {
        let issues = [
            try issue(id: "open", number: 1, state: "OPEN"),
            try issue(id: "closed", number: 2, state: "CLOSED")
        ]
        let columns = IssueStatusGrouping.columns(issues: issues, projects: [], repo: "acent-labs/acent-project")
        XCTAssertEqual(columns.map(\.id), [ProjectStatusGrouping.openFallbackID, ProjectStatusGrouping.closedFallbackID])
        XCTAssertEqual(columns[0].issues.map(\.id), ["open"])
        XCTAssertEqual(columns[1].issues.map(\.id), ["closed"])
    }

    private func project(items: [(String, String)]) -> Project {
        let field = PField(id: "status", name: "Status", dataType: "SINGLE_SELECT", options: [
            OptionNode(id: "todo", name: "Todo", color: nil),
            OptionNode(id: "doing", name: "In Progress", color: nil),
            OptionNode(id: "done", name: "Done", color: nil)
        ])
        let cards = items.map { id, status -> PItem in
            var work = Work(placeholder: id, title: id, kind: .issue)
            work.repo = "acent-labs/acent-project"
            work.number = 1
            work.state = status == "done" ? "CLOSED" : "OPEN"
            return PItem(id: "card-\(id)", type: "ISSUE", work: work, updated: nil,
                         single: ["status": status], dates: [:], iters: [:])
        }
        return Project(id: "project", number: 5, title: "ACENT Project", desc: "", url: nil, closed: false,
                       owner: "acent-labs", repos: ["acent-labs/acent-project"], fields: [field], items: cards,
                       viewerCanUpdate: true, loadedAt: Date())
    }

    private func issue(id: String, number: Int, state: String) throws -> DeskIssue {
        let json: [String: Any] = [
            "id": id, "repository": ["nameWithOwner": "acent-labs/acent-project", "id": "repo", "isArchived": false],
            "number": number, "title": id, "body": "", "url": "https://github.com/acent-labs/acent-project/issues/\(number)",
            "state": state, "author": ["login": "tester"], "updatedAt": "2026-12-26T00:00:00Z",
            "labels": ["nodes": []], "assignees": ["nodes": []], "comments": ["totalCount": 0],
            "locked": false, "viewerCanUpdate": true, "viewerCanAssign": true, "viewerCanLabel": true,
            "viewerCanSetMilestone": true, "viewerCanClose": true, "viewerCanReopen": true
        ]
        return try JSONDecoder().decode(DeskIssue.self, from: JSONSerialization.data(withJSONObject: json))
    }
}
