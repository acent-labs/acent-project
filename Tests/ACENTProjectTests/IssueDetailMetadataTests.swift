import XCTest
@testable import ACENTProjectCore

final class IssueDetailMetadataTests: XCTestCase {
    func testMembershipDeltaAddsAndRemovesOnlyChangedOptions() {
        let bug = IssueOption(id: "bug", name: "bug", color: "cc5533")
        let qa = IssueOption(id: "qa", name: "qa", color: "3366cc")
        let docs = IssueOption(id: "docs", name: "docs", color: nil)
        let delta = IssueDetailMetadata.membershipDelta(current: [bug, qa], target: [qa, docs])
        XCTAssertEqual(delta.add.map(\.id), ["docs"])
        XCTAssertEqual(delta.remove.map(\.id), ["bug"])
        let unchanged = IssueDetailMetadata.membershipDelta(current: [bug], target: [bug])
        XCTAssertTrue(unchanged.add.isEmpty)
        XCTAssertTrue(unchanged.remove.isEmpty)
    }

    func testProjectLinksPreferOpenedBoardAndSkipUnrelatedItems() throws {
        let first = try project(id: "p1", title: "Alpha", issueID: "issue-1", itemID: "item-1")
        let second = try project(id: "p2", title: "Beta", issueID: "issue-1", itemID: "item-2")
        let other = try project(id: "p3", title: "Gamma", issueID: "issue-9", itemID: "item-9")
        let links = IssueDetailMetadata.links(issueID: "issue-1", projects: [second, other, first], preferredProjectID: "p2")
        XCTAssertEqual(links.map(\.project.id), ["p2", "p1"])
        XCTAssertEqual(links.map(\.item.id), ["item-2", "item-1"])
    }

    func testEditableProjectFieldsIncludeSupportedCustomTypes() throws {
        let project = try project(
            id: "p1", title: "Alpha", issueID: "issue-1", itemID: "item-1",
            fields: [
                PField(id: "status", name: "Status", dataType: "SINGLE_SELECT", options: [
                    OptionNode(id: "todo", name: "Todo", color: nil)
                ]),
                PField(id: "priority", name: "Priority", dataType: "SINGLE_SELECT", options: []),
                PField(id: "notes", name: "Notes", dataType: "TEXT", options: []),
                PField(id: "points", name: "Points", dataType: "NUMBER", options: []),
                PField(id: "due", name: "Due", dataType: "DATE", options: []),
                PField(id: "sprint", name: "Sprint", dataType: "ITERATION", options: [],
                       iterations: [OptionNode(id: "it-1", name: "Sprint 1", color: nil)]),
                PField(id: "title", name: "Title", dataType: "TITLE", options: [])
            ]
        )
        XCTAssertEqual(IssueDetailMetadata.statusField(in: project)?.id, "status")
        XCTAssertEqual(IssueDetailMetadata.editableFields(in: project).map(\.id),
                       ["status", "priority", "notes", "points", "due", "sprint"])
    }

    func testStatusAndPriorityDoNotShareAFieldWhenStatusIsMissing() throws {
        let priorityOnly = try project(
            id: "p1", title: "Alpha", issueID: "issue-1", itemID: "item-1",
            fields: [
                PField(id: "priority", name: "Priority", dataType: "SINGLE_SELECT", options: []),
                PField(id: "stage", name: "Stage", dataType: "SINGLE_SELECT", options: []),
                PField(id: "notes", name: "Notes", dataType: "TEXT", options: [])
            ]
        )
        XCTAssertNil(IssueDetailMetadata.statusField(in: priorityOnly))
        XCTAssertEqual(IssueDetailMetadata.priorityField(in: priorityOnly)?.id, "priority")
        XCTAssertEqual(IssueDetailMetadata.coreProjectFields(in: priorityOnly).map(\.id), ["priority"])
        XCTAssertEqual(IssueDetailMetadata.secondaryProjectFields(in: priorityOnly).map(\.id), ["stage", "notes"])

        let unnamedSelect = try project(
            id: "p2", title: "Beta", issueID: "issue-1", itemID: "item-2",
            fields: [
                PField(id: "lane", name: "Lane", dataType: "SINGLE_SELECT", options: []),
                PField(id: "notes", name: "Notes", dataType: "TEXT", options: [])
            ]
        )
        XCTAssertNil(IssueDetailMetadata.statusField(in: unnamedSelect))
        XCTAssertNil(IssueDetailMetadata.priorityField(in: unnamedSelect))
        XCTAssertTrue(IssueDetailMetadata.coreProjectFields(in: unnamedSelect).isEmpty)
        XCTAssertEqual(IssueDetailMetadata.secondaryProjectFields(in: unnamedSelect).map(\.id), ["lane", "notes"])
    }

    func testCoreAndSecondaryProjectFieldsSplitStatusAndPriority() throws {
        let project = try project(
            id: "p1", title: "Alpha", issueID: "issue-1", itemID: "item-1",
            fields: [
                PField(id: "status", name: "Status", dataType: "SINGLE_SELECT", options: []),
                PField(id: "priority", name: "Priority", dataType: "SINGLE_SELECT", options: []),
                PField(id: "notes", name: "Notes", dataType: "TEXT", options: []),
                PField(id: "due", name: "Due", dataType: "DATE", options: []),
                PField(id: "sprint", name: "Sprint", dataType: "ITERATION", options: [])
            ]
        )
        XCTAssertEqual(IssueDetailMetadata.coreProjectFields(in: project).map(\.id), ["status", "priority"])
        XCTAssertEqual(IssueDetailMetadata.secondaryProjectFields(in: project).map(\.id), ["notes", "due", "sprint"])
        XCTAssertTrue(IssueDetailMetadata.isCoreProjectField(project.fields[0], in: project))
        XCTAssertFalse(IssueDetailMetadata.isCoreProjectField(project.fields[2], in: project))
    }

    func testFilledSecondaryCountIncludesMilestoneAndValuedCustomFields() throws {
        let issue = try decodeIssue()
        let json: [String: Any] = [
            "id": "item-1", "type": "ISSUE", "isArchived": false,
            "content": ["id": "issue-1", "title": "카드", "kind": "Issue", "state": "OPEN",
                        "repository": ["nameWithOwner": "demo/app"], "number": 1],
            "fieldValues": ["nodes": [
                ["field": ["id": "notes"], "text": "hello"],
                ["field": ["id": "due"], "date": "2026-12-25"],
                ["field": ["id": "status"], "optionId": "todo"],
                ["field": ["id": "priority"], "optionId": "p0"]
            ]]
        ]
        let item = PItem(try JSONDecoder().decode(ItemNode.self, from: JSONSerialization.data(withJSONObject: json)))
        let project = Project(
            id: "p1", number: 1, title: "Alpha", desc: "", url: nil, closed: false, owner: "demo",
            repos: ["demo/app"],
            fields: [
                PField(id: "status", name: "Status", dataType: "SINGLE_SELECT", options: [
                    OptionNode(id: "todo", name: "Todo", color: nil)
                ]),
                PField(id: "priority", name: "Priority", dataType: "SINGLE_SELECT", options: [
                    OptionNode(id: "p0", name: "P0", color: nil)
                ]),
                PField(id: "notes", name: "Notes", dataType: "TEXT", options: []),
                PField(id: "due", name: "Due", dataType: "DATE", options: []),
                PField(id: "sprint", name: "Sprint", dataType: "ITERATION", options: [])
            ],
            items: [item], viewerCanUpdate: true, loadedAt: Date()
        )
        let links = [IssueProjectLink(project: project, item: item)]
        XCTAssertEqual(IssueDetailMetadata.filledSecondaryCount(issue: issue, links: links), 3)
        let cleared = issue.updating(milestone: .some(nil))
        XCTAssertEqual(IssueDetailMetadata.filledSecondaryCount(issue: cleared, links: links), 2)
        XCTAssertEqual(IssueDetailMetadata.filledSecondaryCount(issue: cleared, links: []), 0)
    }

    func testFilledSecondaryCountIgnoresPriorityWhenStatusFieldIsMissing() throws {
        let issue = try decodeIssue().updating(milestone: .some(nil))
        let json: [String: Any] = [
            "id": "item-1", "type": "ISSUE", "isArchived": false,
            "content": ["id": "issue-1", "title": "카드", "kind": "Issue", "state": "OPEN",
                        "repository": ["nameWithOwner": "demo/app"], "number": 1],
            "fieldValues": ["nodes": [
                ["field": ["id": "priority"], "optionId": "p0"],
                ["field": ["id": "notes"], "text": "hello"]
            ]]
        ]
        let item = PItem(try JSONDecoder().decode(ItemNode.self, from: JSONSerialization.data(withJSONObject: json)))
        let project = Project(
            id: "p1", number: 1, title: "Alpha", desc: "", url: nil, closed: false, owner: "demo",
            repos: ["demo/app"],
            fields: [
                PField(id: "priority", name: "Priority", dataType: "SINGLE_SELECT", options: [
                    OptionNode(id: "p0", name: "P0", color: nil)
                ]),
                PField(id: "notes", name: "Notes", dataType: "TEXT", options: [])
            ],
            items: [item], viewerCanUpdate: true, loadedAt: Date()
        )
        XCTAssertNil(IssueDetailMetadata.statusField(in: project))
        XCTAssertEqual(IssueDetailMetadata.priorityField(in: project)?.id, "priority")
        XCTAssertEqual(
            IssueDetailMetadata.filledSecondaryCount(issue: issue, links: [IssueProjectLink(project: project, item: item)]),
            1
        )
    }

    func testParsesTextNumberAndIterationFieldValues() throws {
        let json: [String: Any] = [
            "id": "item-1", "type": "ISSUE", "isArchived": false,
            "content": ["id": "issue-1", "title": "카드", "kind": "Issue", "state": "OPEN",
                        "repository": ["nameWithOwner": "demo/app"], "number": 1],
            "fieldValues": ["nodes": [
                ["field": ["id": "notes"], "text": "hello"],
                ["field": ["id": "points"], "number": 3],
                ["field": ["id": "sprint"], "iterationId": "it-1", "title": "Sprint 1",
                 "startDate": "2026-12-01", "duration": 14],
                ["field": ["id": "status"], "optionId": "todo"]
            ]]
        ]
        let item = PItem(try JSONDecoder().decode(ItemNode.self, from: JSONSerialization.data(withJSONObject: json)))
        XCTAssertEqual(item.texts["notes"], "hello")
        XCTAssertEqual(item.numbers["points"], 3)
        XCTAssertEqual(item.iterationIDs["sprint"], "it-1")
        XCTAssertEqual(item.iters["sprint"]?.start, "2026-12-01")
        XCTAssertEqual(item.single["status"], "todo")
        let notes = PField(id: "notes", name: "Notes", dataType: "TEXT", options: [])
        let points = PField(id: "points", name: "Points", dataType: "NUMBER", options: [])
        let sprint = PField(id: "sprint", name: "Sprint", dataType: "ITERATION", options: [],
                            iterations: [OptionNode(id: "it-1", name: "Sprint 1", color: nil)])
        XCTAssertEqual(item.displayValue(for: notes), "hello")
        XCTAssertEqual(item.displayValue(for: points), "3")
        XCTAssertEqual(item.displayValue(for: sprint), "Sprint 1")
    }

    func testProjectFieldWritePayloadsAndParsing() {
        XCTAssertEqual(ProjectFieldWrite.singleSelect("todo").graphQLValue as? [String: String],
                       ["singleSelectOptionId": "todo"])
        XCTAssertEqual(ProjectFieldWrite.date("2026-12-25").graphQLValue as? [String: String],
                       ["date": "2026-12-25"])
        XCTAssertEqual(ProjectFieldWrite.text("note").graphQLValue as? [String: String],
                       ["text": "note"])
        XCTAssertEqual(ProjectFieldWrite.iteration("it-1").graphQLValue as? [String: String],
                       ["iterationId": "it-1"])
        XCTAssertEqual((ProjectFieldWrite.number(3).graphQLValue["number"] as? NSNumber)?.doubleValue, 3)

        let priority = PField(id: "priority", name: "Priority", dataType: "SINGLE_SELECT", options: [
            OptionNode(id: "p0", name: "P0", color: nil)
        ])
        XCTAssertEqual(ProjectFieldWrite.parse(field: priority, raw: "p0"), .singleSelect("p0"))
        XCTAssertNil(ProjectFieldWrite.parse(field: priority, raw: "missing"))
        let points = PField(id: "points", name: "Points", dataType: "NUMBER", options: [])
        XCTAssertEqual(ProjectFieldWrite.parse(field: points, raw: "3.5"), .number(3.5))
        XCTAssertNil(ProjectFieldWrite.parse(field: points, raw: "abc"))
        let due = PField(id: "due", name: "Due", dataType: "DATE", options: [])
        XCTAssertEqual(ProjectFieldWrite.parse(field: due, raw: "2026-12-25"), .date("2026-12-25"))
        XCTAssertNil(ProjectFieldWrite.parse(field: due, raw: "12/25/2026"))
        let sprint = PField(id: "sprint", name: "Sprint", dataType: "ITERATION", options: [],
                            iterations: [OptionNode(id: "it-1", name: "Sprint 1", color: nil)])
        XCTAssertEqual(ProjectFieldWrite.parse(field: sprint, raw: "it-1"), .iteration("it-1"))
    }

    func testIssueCopyUpdatesMetadataWithoutDroppingIdentity() throws {
        let issue = try decodeIssue()
        let closed = issue.updating(state: "CLOSED")
        XCTAssertEqual(closed.id, issue.id)
        XCTAssertFalse(closed.open)
        XCTAssertEqual(closed.labels.list.map(\.name), issue.labels.list.map(\.name))
        let relabeled = issue.updating(labels: [IssueOption(id: "qa", name: "qa", color: "3366cc")])
        XCTAssertEqual(relabeled.labels.list.map(\.name), ["qa"])
        XCTAssertEqual(relabeled.assignees.list.map(\.name), issue.assignees.list.map(\.name))
        let cleared = issue.updating(milestone: .some(nil))
        XCTAssertNil(cleared.milestone)
    }

    private func decodeIssue() throws -> DeskIssue {
        let json: [String: Any] = [
            "id": "A", "repository": ["nameWithOwner": "demo/A", "id": "repo-A", "isArchived": false],
            "number": 12, "title": "First", "body": "Body", "url": "https://github.com/demo/A/issues/12",
            "state": "OPEN", "author": ["login": "tester"], "updatedAt": "2026-12-14T08:00:00Z",
            "labels": ["nodes": [["name": "bug", "id": "label-A", "color": "cc5533"]]],
            "assignees": ["nodes": [["id": "id-alice", "name": "alice"]]],
            "milestone": ["name": "v0.3", "id": "ms-A"], "comments": ["totalCount": 1],
            "locked": false, "viewerCanUpdate": true, "viewerCanAssign": true, "viewerCanLabel": true,
            "viewerCanSetMilestone": true, "viewerCanClose": true, "viewerCanReopen": true
        ]
        return try JSONDecoder().decode(DeskIssue.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func project(id: String, title: String, issueID: String, itemID: String,
                         fields: [PField]? = nil) throws -> Project {
        let json: [String: Any] = [
            "id": itemID, "type": "ISSUE", "isArchived": false,
            "content": ["id": issueID, "title": "카드", "kind": "Issue", "state": "OPEN",
                        "repository": ["nameWithOwner": "demo/app"], "number": 1],
            "fieldValues": ["nodes": []]
        ]
        let item = PItem(try JSONDecoder().decode(ItemNode.self, from: JSONSerialization.data(withJSONObject: json)))
        return Project(id: id, number: 1, title: title, desc: "", url: nil, closed: false, owner: "demo",
                       repos: ["demo/app"],
                       fields: fields ?? [PField(id: "status", name: "Status", dataType: "SINGLE_SELECT", options: [])],
                       items: [item], viewerCanUpdate: true, loadedAt: Date())
    }
}
