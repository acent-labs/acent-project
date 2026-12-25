import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class IssueAssigneeDropTests: XCTestCase {
    private func person(_ name: String) -> IssueOption {
        IssueOption(id: "id-" + name, name: name, color: nil)
    }

    private func issue(assignees: [String], archived: Bool = false, canAssign: Bool = true) throws -> DeskIssue {
        let users = assignees.map { ["id": "id-" + $0, "name": $0] }
        let json: [String: Any] = [
            "id": "A",
            "repository": ["id": "repo-A", "nameWithOwner": "demo/A", "isArchived": archived, "viewerPermission": "WRITE"],
            "number": 12, "title": "Title", "body": "Body",
            "url": "https://github.com/demo/A/issues/12",
            "state": "OPEN", "updatedAt": "2026-12-14T08:00:00Z",
            "author": ["login": "tester"],
            "labels": ["nodes": []],
            "assignees": ["nodes": users],
            "milestone": NSNull(),
            "comments": ["totalCount": 0],
            "locked": false,
            "viewerCanUpdate": true, "viewerCanAssign": canAssign, "viewerCanLabel": true,
            "viewerCanSetMilestone": true, "viewerCanClose": true, "viewerCanReopen": true
        ]
        return try JSONDecoder().decode(DeskIssue.self, from: JSONSerialization.data(withJSONObject: json))
    }

    func testGroupNameUsesSortedLoginsOrUnassigned() {
        XCTAssertEqual(IssueAssigneeDrop.groupName(for: []), "담당자 없음")
        XCTAssertEqual(IssueAssigneeDrop.groupName(for: [person("bob"), person("alice")]), "@alice, @bob")
        XCTAssertEqual(IssueAssigneeDrop.groupName(for: [person("carol")]), "@carol")
    }

    func testDropOnUnassignedClearsAssignees() {
        XCTAssertEqual(IssueAssigneeDrop.resultingLogins(current: [person("alice"), person("bob")], droppingOn: "담당자 없음"), [])
        XCTAssertFalse(IssueAssigneeDrop.isUnchanged(current: [person("alice")], droppingOn: "담당자 없음"))
        XCTAssertTrue(IssueAssigneeDrop.isUnchanged(current: [], droppingOn: "담당자 없음"))
    }

    func testDropOnSingleAssigneeReplacesCurrentAssignees() {
        XCTAssertEqual(
            IssueAssigneeDrop.resultingLogins(current: [person("alice"), person("bob")], droppingOn: "@carol"),
            ["carol"]
        )
        XCTAssertTrue(IssueAssigneeDrop.isUnchanged(current: [person("carol")], droppingOn: "@carol"))
    }

    func testDropOnMultiAssigneeGroupReplacesWithThatExactSet() {
        // 여러 명 그룹은 대상만 더하지 않고 그 그룹의 담당자 조합으로 바꾼다.
        XCTAssertEqual(
            IssueAssigneeDrop.resultingLogins(current: [person("carol")], droppingOn: "@alice, @bob"),
            ["alice", "bob"]
        )
        XCTAssertEqual(
            IssueAssigneeDrop.resultingLogins(current: [person("alice")], droppingOn: "@alice, @bob"),
            ["alice", "bob"]
        )
        XCTAssertTrue(IssueAssigneeDrop.isUnchanged(current: [person("bob"), person("alice")], droppingOn: "@alice, @bob"))
    }

    func testRepositoryGroupNamesAreNotAssigneeDrops() {
        XCTAssertNil(IssueAssigneeDrop.logins(in: "demo/A"))
        XCTAssertNil(IssueAssigneeDrop.resultingLogins(current: [person("alice")], droppingOn: "demo/A"))
        XCTAssertNil(IssueAssigneeDrop.logins(in: ""))
        XCTAssertNil(IssueAssigneeDrop.logins(in: "@"))
    }

    func testPermissionReasons() throws {
        XCTAssertTrue(IssueAssigneeDrop.canDrag(try issue(assignees: ["alice"])))
        XCTAssertNil(IssueAssigneeDrop.dragDeniedReason(try issue(assignees: ["alice"])))
        XCTAssertEqual(
            IssueAssigneeDrop.dragDeniedReason(try issue(assignees: ["alice"], canAssign: false)),
            "이 이슈의 담당자를 변경할 권한이 없습니다."
        )
        XCTAssertEqual(
            IssueAssigneeDrop.dragDeniedReason(try issue(assignees: [], archived: true)),
            "보관된 저장소의 이슈는 담당자를 바꿀 수 없습니다."
        )
        XCTAssertFalse(IssueAssigneeDrop.canDrag(try issue(assignees: [], archived: true, canAssign: true)))
    }

    func testAssigneeGroupingAlwaysIncludesUnassignedDropTarget() throws {
        let assigned = try issue(assignees: ["alice"])
        var filter = IssueFilter(grouping: .assignee)
        let groups = filter.groups([assigned])
        XCTAssertEqual(groups.map(\.name), ["@alice", "담당자 없음"].sorted())
        XCTAssertEqual(groups.first { $0.name == "담당자 없음" }?.rows.count, 0)
        filter.grouping = .repo
        XCTAssertEqual(filter.groups([assigned]).map(\.name), ["demo/A"])
    }
}
