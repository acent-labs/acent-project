import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class ContextMenuTests: XCTestCase {
    private let status = PField(id: "status", name: "Status", dataType: "SINGLE_SELECT", options: [
        OptionNode(id: "todo", name: "Todo", color: "GRAY"),
        OptionNode(id: "doing", name: "In Progress", color: "YELLOW")
    ])
    private let priority = PField(id: "priority", name: "Priority", dataType: "SINGLE_SELECT", options: [
        OptionNode(id: "high", name: "High", color: nil),
        OptionNode(id: "low", name: "Low", color: nil)
    ])

    func testWorkAndFollowRowsKeepReadOrderAndCopyReference() throws {
        var issue = Work(placeholder: "issue-1", title: "이슈", kind: .issue)
        issue.repo = "acent-labs/acent-project"
        issue.number = 99
        issue.url = URL(string: "https://github.com/acent-labs/acent-project/issues/99")
        XCTAssertEqual(titles(ContextMenus.workRow(work: issue, repository: nil)),
                       ["열기", "GitHub에서 열기", "링크 복사", "acent-labs/acent-project#99 복사"])
        XCTAssertFalse(ContextMenus.opensPullDetail(issue))

        var pull = Work(placeholder: "pr-12", title: "PR", kind: .pr)
        pull.number = 12
        pull.url = URL(string: "https://github.com/demo/app/pull/12")
        XCTAssertEqual(titles(ContextMenus.workRow(work: pull, repository: "demo/app")),
                       ["열기", "GitHub에서 열기", "링크 복사", "demo/app#12 복사"])
        XCTAssertTrue(ContextMenus.opensPullDetail(pull, repository: "demo/app"))
        XCTAssertEqual(ContextMenus.workReference(pull, repository: "demo/app"), "demo/app#12")

        let project = try project(items: [try item("card", kind: "PullRequest", number: 12, repo: "demo/app")])
        let ref = FollowRef(project: project, item: project.items[0], span: nil)
        XCTAssertEqual(titles(ContextMenus.followRow(ref: ref)),
                       ["열기", "GitHub에서 열기", "링크 복사", "demo/app#12 복사"])
        XCTAssertTrue(ContextMenus.opensPullDetail(ref.item.work))
        XCTAssertEqual(ProjectCardOpen.destination(ref.item.work), .pull)
    }

    func testIssueRowAddsMembershipSubmenusAndHonorsPermissions() throws {
        let writable = try issue()
        let entries = ContextMenus.issueRow(issue: writable, saving: false)
        XCTAssertEqual(titles(entries), [
            "열기", "GitHub에서 열기", "링크 복사", "demo/A#12 복사",
            "담당자", "라벨", "마일스톤", "속성…", "하위 이슈 추가", "닫기"
        ])
        XCTAssertEqual(entries.first { $0.action == .assignee }?.enabled, true)
        XCTAssertEqual(entries.first { $0.action == .toggleIssueState }?.enabled, true)

        let denied = try issue(canAssign: false, canLabel: false, canMilestone: false, canClose: false)
        let blocked = ContextMenus.issueRow(issue: denied, saving: false)
        XCTAssertEqual(blocked.first { $0.action == .assignee }?.enabled, false)
        XCTAssertEqual(blocked.first { $0.action == .label }?.help, "이 이슈의 라벨을 변경할 권한이 없습니다.")
        XCTAssertEqual(blocked.first { $0.action == .milestone }?.enabled, false)
        XCTAssertEqual(blocked.first { $0.action == .toggleIssueState }?.enabled, false)

        let archived = try issue(archived: true)
        XCTAssertEqual(ContextMenus.issueWriteBlock(archived, field: .assignees, saving: false), .archived)
        XCTAssertEqual(ContextMenus.issueRow(issue: archived, saving: false).first { $0.action == .assignee }?.enabled, false)

        let saving = ContextMenus.issueRow(issue: writable, saving: true)
        XCTAssertEqual(saving.first { $0.action == .assignee }?.help, "이슈를 저장하는 중입니다.")
        XCTAssertEqual(saving.first { $0.action == .toggleIssueState }?.enabled, false)
    }

    func testIssueFieldChoicesToggleAndClear() throws {
        let row = try issue(assignees: ["alice"], labels: ["bug"], milestone: "v1")
        let people = [
            IssueOption(id: "id-alice", name: "alice", color: nil),
            IssueOption(id: "id-bob", name: "bob", color: nil)
        ]
        let assignees = ContextMenus.issueFieldChoices(field: .assignees, issue: row, options: people, writable: true)
        XCTAssertEqual(assignees.map(\.title), ["@alice", "@bob", "담당자 없음"])
        XCTAssertEqual(assignees.first { $0.optionID == "id-alice" }?.selected, true)
        XCTAssertEqual(assignees.last?.optionID, nil)
        XCTAssertEqual(assignees.last?.enabled, true)

        let labels = ContextMenus.issueFieldChoices(
            field: .labels, issue: row,
            options: [IssueOption(id: "label-qa", name: "qa", color: nil)], writable: true)
        XCTAssertEqual(labels.map(\.title), ["bug", "qa", "라벨 모두 해제"])

        let milestones = ContextMenus.issueFieldChoices(
            field: .milestone, issue: row,
            options: [IssueOption(id: "ms-v1", name: "v1", color: nil),
                      IssueOption(id: "ms-v2", name: "v2", color: nil)],
            writable: true)
        XCTAssertEqual(milestones.map(\.title), ["v1", "v2", "마일스톤 해제"])
        XCTAssertEqual(milestones.first { $0.optionID == "ms-v1" }?.enabled, false)
        XCTAssertEqual(milestones.first { $0.optionID == "ms-v2" }?.enabled, true)

        let locked = ContextMenus.issueFieldChoices(field: .assignees, issue: row, options: people, writable: false)
        XCTAssertTrue(locked.allSatisfy { !$0.enabled })
    }

    func testProjectMenusAddStatusPriorityAndClearOnEverySurface() throws {
        let card = try item("card", status: "todo", priority: "high")
        let project = try project(items: [card])
        for surface in [ContextMenuSurface.boardCard, .tableRow, .ganttBar, .ganttUndated] {
            let entries = ContextMenus.projectItem(surface: surface, project: project, item: card,
                                                   canEditFields: true, saving: false, projectError: false)
            XCTAssertEqual(titles(entries), ["상세 열기", "GitHub에서 열기", "링크 복사", "상태 이동", "우선순위", "속성 편집"])
            let statusMenu = try XCTUnwrap(entries.first { $0.action == .status })
            XCTAssertEqual(statusMenu.children.map(\.title), ["Todo", "In Progress", "미지정"])
            XCTAssertEqual(statusMenu.children.first { $0.optionID == "todo" }?.selected, true)
            XCTAssertEqual(statusMenu.children.first { $0.optionID == "todo" }?.enabled, false)
            XCTAssertEqual(statusMenu.children.first { $0.optionID == "doing" }?.enabled, true)
            XCTAssertEqual(statusMenu.children.last?.optionID, nil)
            XCTAssertEqual(statusMenu.children.last?.enabled, true)

            let priorityMenu = try XCTUnwrap(entries.first { $0.action == .priority })
            XCTAssertEqual(priorityMenu.children.map(\.title), ["High", "Low", "미지정"])
            XCTAssertEqual(priorityMenu.children.first { $0.optionID == "high" }?.selected, true)
        }
    }

    func testProjectWriteMenusDisableWithoutPermissionPartialHiddenOrSaving() throws {
        let card = try item("card", status: "todo", priority: "high")
        let hidden = try hiddenItem()
        let open = try project(items: [card, hidden])

        let noPermission = ContextMenus.projectItem(surface: .boardCard, project: open, item: card,
                                                    canEditFields: false, saving: false, projectError: false)
        XCTAssertEqual(noPermission.first { $0.action == .status }?.enabled, false)
        XCTAssertEqual(noPermission.first { $0.action == .priority }?.help, "프로젝트 쓰기 권한이 없어 값을 바꿀 수 없습니다.")
        XCTAssertTrue(noPermission.first { $0.action == .status }?.children.allSatisfy { !$0.enabled } ?? false)

        var partial = open
        partial.cardAccess = try partialAccess()
        XCTAssertEqual(ContextMenus.projectWriteBlock(project: partial, item: card, canEditFields: true,
                                                      saving: false, projectError: false), .partial)
        XCTAssertEqual(ContextMenus.projectItem(surface: .tableRow, project: partial, item: card,
                                                canEditFields: false, saving: false, projectError: false)
                        .first { $0.action == .status }?.help, "부분 조회 중에는 값을 바꿀 수 없습니다.")

        XCTAssertEqual(ContextMenus.projectWriteBlock(project: open, item: hidden, canEditFields: true,
                                                      saving: false, projectError: false), .hidden)
        let hiddenMenu = ContextMenus.projectItem(surface: .ganttBar, project: open, item: hidden,
                                                  canEditFields: true, saving: false, projectError: false)
        XCTAssertEqual(hiddenMenu.first { $0.action == .status }?.enabled, false)
        XCTAssertNil(hiddenMenu.first { $0.action == .editProperties })

        let saving = ContextMenus.projectItem(surface: .ganttUndated, project: open, item: card,
                                              canEditFields: true, saving: true, projectError: false)
        XCTAssertEqual(saving.first { $0.action == .priority }?.help, "값을 저장하는 중입니다.")

        let closed = try project(items: [card], closed: true)
        XCTAssertEqual(ContextMenus.projectWriteBlock(project: closed, item: card, canEditFields: false,
                                                      saving: false, projectError: false), .closed)
    }

    func testFieldChoicesOmitClearWhenAlreadyUnset() {
        let choices = ContextMenus.fieldChoices(field: status, current: nil, writable: true)
        XCTAssertEqual(choices.map(\.title), ["Todo", "In Progress"])
        XCTAssertTrue(choices.allSatisfy { !$0.selected && $0.enabled })
    }

    func testCIRunMenuOffersRetryOnlyForFailedRuns() throws {
        let failed = try run(conclusion: "failure")
        XCTAssertEqual(titles(ContextMenus.ciRun(run: failed, canRetry: true, busy: false)),
                       ["GitHub에서 열기", "링크 복사", "실패한 작업 재실행"])
        XCTAssertEqual(ContextMenus.ciRun(run: failed, canRetry: true, busy: false).last?.enabled, true)

        let blocked = ContextMenus.ciRun(run: failed, canRetry: false, busy: false)
        XCTAssertEqual(blocked.last?.enabled, false)
        XCTAssertEqual(blocked.last?.help, "지금은 실패한 작업을 재실행할 수 없습니다.")

        let busy = ContextMenus.ciRun(run: failed, canRetry: false, busy: true)
        XCTAssertEqual(busy.last?.help, "재실행을 처리하는 중입니다.")

        let passed = try run(conclusion: "success")
        XCTAssertEqual(titles(ContextMenus.ciRun(run: passed, canRetry: false, busy: false)),
                       ["GitHub에서 열기", "링크 복사"])
    }

    func testSavedViewMenuRenameAndOrderBounds() {
        XCTAssertEqual(titles(ContextMenus.savedView(index: 0, count: 3)),
                       ["이름 바꾸기", "위로", "아래로", "보기 삭제"])
        XCTAssertEqual(ContextMenus.savedView(index: 0, count: 3).first { $0.action == .moveSavedViewUp }?.enabled, false)
        XCTAssertEqual(ContextMenus.savedView(index: 0, count: 3).first { $0.action == .moveSavedViewDown }?.enabled, true)
        XCTAssertEqual(ContextMenus.savedView(index: 2, count: 3).first { $0.action == .moveSavedViewDown }?.enabled, false)
        XCTAssertEqual(ContextMenus.savedView(index: 1, count: 3).first { $0.action == .moveSavedViewUp }?.enabled, true)
    }

    func testSidebarProjectMenuKeepsReadOrderAndLocalActions() {
        let entries = ContextMenus.sidebarProject(
            hasURL: true, index: 1, count: 3, hidden: false,
            canRefresh: true, canAddItem: true)
        XCTAssertEqual(titles(entries), [
            "보드로 열기", "표로 열기", "간트로 열기", "인사이트로 열기",
            "GitHub에서 열기", "링크 복사",
            "이 프로젝트 새로고침", "새 항목 추가",
            "위로 이동", "아래로 이동", "사이드바에서 숨기기"
        ])
        XCTAssertEqual(entries.first { $0.action == .openGitHub }?.dividerBefore, true)
        XCTAssertEqual(entries.first { $0.action == .refreshProject }?.dividerBefore, true)
        XCTAssertEqual(entries.first { $0.action == .moveSidebarProjectUp }?.enabled, true)
        XCTAssertEqual(entries.first { $0.action == .moveSidebarProjectDown }?.enabled, true)
        XCTAssertNil(entries.first { $0.action == .hideSidebarProject && $0.title.contains("삭제") })
        XCTAssertFalse(titles(entries).contains("프로젝트 삭제"))
        XCTAssertFalse(titles(entries).contains("프로젝트 닫기"))
    }

    func testSidebarProjectMenuDisablesMoveRefreshAndAddAtBounds() {
        let top = ContextMenus.sidebarProject(
            hasURL: false, index: 0, count: 2, hidden: false,
            canRefresh: false, refreshHelp: "GitHub에 연결된 뒤에 새로고침할 수 있습니다.",
            canAddItem: false, addItemHelp: "이슈를 만들 수 있는 저장소가 없습니다.")
        XCTAssertEqual(titles(top), [
            "보드로 열기", "표로 열기", "간트로 열기", "인사이트로 열기",
            "이 프로젝트 새로고침", "새 항목 추가",
            "위로 이동", "아래로 이동", "사이드바에서 숨기기"
        ])
        XCTAssertEqual(top.first { $0.action == .moveSidebarProjectUp }?.enabled, false)
        XCTAssertEqual(top.first { $0.action == .moveSidebarProjectUp }?.help, "이미 맨 위입니다.")
        XCTAssertEqual(top.first { $0.action == .moveSidebarProjectDown }?.enabled, true)
        XCTAssertEqual(top.first { $0.action == .refreshProject }?.enabled, false)
        XCTAssertEqual(top.first { $0.action == .refreshProject }?.help, "GitHub에 연결된 뒤에 새로고침할 수 있습니다.")
        XCTAssertEqual(top.first { $0.action == .addProjectItem }?.enabled, false)
        XCTAssertEqual(top.first { $0.action == .addProjectItem }?.help, "이슈를 만들 수 있는 저장소가 없습니다.")

        let bottom = ContextMenus.sidebarProject(
            hasURL: true, index: 1, count: 2, hidden: true,
            canRefresh: true, canAddItem: true)
        XCTAssertEqual(bottom.first { $0.action == .moveSidebarProjectDown }?.enabled, false)
        XCTAssertEqual(bottom.first { $0.action == .moveSidebarProjectDown }?.help, "이미 맨 아래입니다.")
        XCTAssertEqual(bottom.last?.action, .unhideSidebarProject)
        XCTAssertEqual(bottom.last?.title, "사이드바에 다시 표시")
        XCTAssertNil(bottom.first { $0.action == .hideSidebarProject })
    }

    @MainActor
    func testSavedViewRenameAndStepMoveStayLocal() throws {
        let suite = "SavedViewMenu-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let home = HomePreferences(account: "alice", defaults: defaults)
        home.save(name: "One")
        home.save(name: "Two")
        home.save(name: "Three")
        home.rename(home.views[1].id, to: "  Two renamed  ")
        XCTAssertEqual(home.views.map(\.name), ["One", "Two renamed", "Three"])
        home.rename(home.views[1].id, to: "One")
        XCTAssertEqual(home.views.map(\.name), ["One", "Two renamed", "Three"])
        home.moveView(home.views[2].id, by: -1)
        XCTAssertEqual(home.views.map(\.name), ["One", "Three", "Two renamed"])
        home.moveView(home.views[0].id, by: -1)
        XCTAssertEqual(home.views.map(\.name), ["One", "Three", "Two renamed"])

        let restored = HomePreferences(account: "alice", defaults: defaults)
        XCTAssertEqual(restored.views.map(\.name), ["One", "Three", "Two renamed"])
    }

    @MainActor
    func testProjectFieldTargetStillGuardsWritesUsedByMenus() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let store = AppStore(snapshotURL: url)
        let server = MenuGuardServer(mode: .noAccess)
        await store.connect { _ in (server.client, "Test") }
        await store.loadProject("project", force: true)
        XCTAssertEqual(store.auth, .ready)
        let project = try XCTUnwrap(store.displayedProject("project"))
        let item = try XCTUnwrap(project.items.first)
        XCTAssertNil(store.fieldTarget(project, item, try XCTUnwrap(project.explicitStatus)))
        XCTAssertNil(store.fieldTarget(project, item, try XCTUnwrap(project.priorityField)))
        let writes = await server.writes
        XCTAssertEqual(writes, 0)
    }

    private func titles(_ entries: [ContextMenuEntry]) -> [String] { entries.map(\.title) }

    private func project(items: [PItem], closed: Bool = false, canUpdate: Bool = true) throws -> Project {
        Project(id: "project", number: 1, title: "Demo", desc: "",
                url: URL(string: "https://github.com/orgs/demo/projects/1"),
                closed: closed, owner: "demo", repos: ["demo/app"],
                fields: [status, priority], items: items, viewerCanUpdate: canUpdate, loadedAt: Date())
    }

    private func item(_ id: String, kind: String = "Issue", number: Int = 1, repo: String = "demo/app",
                      status: String? = nil, priority: String? = nil) throws -> PItem {
        var values: [[String: Any]] = []
        if let status { values.append(["field": ["id": "status"], "optionId": status]) }
        if let priority { values.append(["field": ["id": "priority"], "optionId": priority]) }
        let json: [String: Any] = [
            "id": id, "type": kind == "PullRequest" ? "PULL_REQUEST" : "ISSUE", "isArchived": false,
            "content": ["id": id, "title": "카드", "kind": kind, "state": "OPEN",
                        "url": "https://github.com/\(repo)/\(kind == "PullRequest" ? "pull" : "issues")/\(number)",
                        "repository": ["nameWithOwner": repo], "number": number],
            "fieldValues": ["nodes": values]
        ]
        return PItem(try JSONDecoder().decode(ItemNode.self, from: JSONSerialization.data(withJSONObject: json)))
    }

    private func hiddenItem() throws -> PItem {
        let json: [String: Any] = [
            "id": "hidden", "type": "REDACTED", "isArchived": false,
            "content": NSNull(), "fieldValues": ["nodes": []]
        ]
        return PItem(try JSONDecoder().decode(ItemNode.self, from: JSONSerialization.data(withJSONObject: json)))
    }

    private func partialAccess() throws -> ProjectCardAccess {
        var access = ProjectCardAccess()
        let pageJSON: [String: Any] = [
            "nodes": [[
                "id": "hidden", "type": "REDACTED", "isArchived": false,
                "content": NSNull(), "fieldValues": ["nodes": []]
            ]],
            "pageInfo": ["hasNextPage": false, "endCursor": ""]
        ]
        let page = try JSONDecoder().decode(Conn<ItemNode>.self, from: JSONSerialization.data(withJSONObject: pageJSON))
        _ = access.inspect(page, errors: [])
        return access
    }

    private func issue(assignees: [String] = ["alice"], labels: [String] = ["bug"], milestone: String? = "v1",
                       archived: Bool = false, canAssign: Bool = true, canLabel: Bool = true,
                       canMilestone: Bool = true, canClose: Bool = true) throws -> DeskIssue {
        let users = assignees.map { ["id": "id-" + $0, "name": $0] }
        let labelNodes = labels.map { ["id": $0 == "bug" ? "label-bug" : "label-" + $0, "name": $0, "color": "cc5533"] }
        var json: [String: Any] = [
            "id": "A",
            "repository": ["id": "repo-A", "nameWithOwner": "demo/A", "isArchived": archived, "viewerPermission": "WRITE"],
            "number": 12, "title": "Title", "body": "Body",
            "url": "https://github.com/demo/A/issues/12",
            "state": "OPEN", "updatedAt": "2026-12-14T08:00:00Z",
            "author": ["login": "tester"],
            "labels": ["nodes": labelNodes],
            "assignees": ["nodes": users],
            "comments": ["totalCount": 0],
            "locked": false,
            "viewerCanUpdate": true, "viewerCanAssign": canAssign, "viewerCanLabel": canLabel,
            "viewerCanSetMilestone": canMilestone, "viewerCanClose": canClose, "viewerCanReopen": true
        ]
        if let milestone {
            json["milestone"] = ["id": milestone == "v1" ? "ms-v1" : "ms-" + milestone, "name": milestone]
        } else {
            json["milestone"] = NSNull()
        }
        return try JSONDecoder().decode(DeskIssue.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func run(conclusion: String) throws -> RunNode {
        let json: [String: Any] = [
            "id": 11, "repository": ["full_name": "demo/app"], "workflow_id": 2,
            "run_number": 4, "run_attempt": 1, "head_sha": "abc12345",
            "name": "CI", "display_title": "test", "status": "completed",
            "conclusion": conclusion, "head_branch": "main", "event": "push",
            "html_url": "https://github.com/demo/app/actions/runs/11",
            "updated_at": "2026-12-22T00:00:00Z"
        ]
        return try JSONDecoder().decode(RunNode.self, from: JSONSerialization.data(withJSONObject: json))
    }
}

private actor MenuGuardServer {
    enum Mode { case noAccess }
    let mode: Mode
    private(set) var writes = 0

    init(mode: Mode) { self.mode = mode }

    nonisolated var client: GitHubClient {
        GitHubClient(token: "") { try await self.respond($0) }
    }

    private func respond(_ request: URLRequest) throws -> (Data, URLResponse) {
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
            data = ["viewer": ["organizations": empty, "projectsV2": ["nodes": [[
                "id": "project", "number": 1, "title": "Demo", "url": "https://example.org", "closed": false,
                "repositories": empty, "items": ["totalCount": 1]
            ]]]]]
        case Q.projectDetail:
            data = ["node": [
                "id": "project", "number": 1, "title": "Demo", "url": "https://example.org", "closed": false,
                "viewerCanUpdate": mode != .noAccess,
                "owner": ["login": "demo"],
                "repositories": empty,
                "fields": ["nodes": [
                    ["id": "status", "name": "Status", "dataType": "SINGLE_SELECT",
                     "options": [["id": "todo", "name": "Todo"], ["id": "doing", "name": "Doing"]]],
                    ["id": "priority", "name": "Priority", "dataType": "SINGLE_SELECT",
                     "options": [["id": "high", "name": "High"], ["id": "low", "name": "Low"]]]
                ], "pageInfo": ["hasNextPage": false, "endCursor": ""]],
                "items": ["nodes": [[
                    "id": "card", "type": "ISSUE", "isArchived": false,
                    "content": ["id": "card", "title": "카드", "kind": "Issue", "state": "OPEN",
                                "repository": ["nameWithOwner": "demo/app"], "number": 1],
                    "fieldValues": ["nodes": [
                        ["field": ["id": "status"], "optionId": "todo"],
                        ["field": ["id": "priority"], "optionId": "high"]
                    ], "pageInfo": ["hasNextPage": false, "endCursor": ""]]
                ]], "pageInfo": ["hasNextPage": false, "endCursor": ""]]
            ]]
        case Q.updateStatus, Q.clearField:
            writes += 1
            data = [:]
        default:
            throw URLError(.badURL)
        }
        return (try JSONSerialization.data(withJSONObject: ["data": data, "errors": []]), response)
    }
}
