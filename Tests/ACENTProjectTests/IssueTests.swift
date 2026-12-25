import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

private actor IssueServer {
    enum Scenario { case usual, slowList, slowDetail, lost, delayedComment, restricted, stale, denied, partial }
    let scenario: Scenario
    let started = XCTestExpectation(description: "Request received")
    let resume = AsyncStream<Void>.makeStream()
    private(set) var writes = 0
    private(set) var selectedIssue = ""
    private var title = "First"
    private var state = "OPEN"
    private var comment = "Existing"
    private var posted: String?
    private var extraLabels: [String] = []
    private var assignees = ["alice", "bob"]
    private var milestone: [String: String]? = ["name": "v0.3", "id": "ms-A"]

    init(_ scenario: Scenario = .usual) { self.scenario = scenario }

    nonisolated var client: GitHubClient {
        GitHubClient(token: "") { try await self.respond($0) }
    }

    nonisolated static func repo() throws -> Repo {
        let json = """
        {"id":"repo-A","name":"A","nameWithOwner":"demo/A","owner":{"login":"demo"},
         "url":"https://github.com/demo/A","isPrivate":true,"isArchived":false,"isFork":false,
         "stargazerCount":0,"hasIssuesEnabled":true,"viewerCanCreateIssues":true,
         "issues":{"totalCount":1},"pullRequests":{"totalCount":0},"repositoryTopics":{"nodes":[]}}
        """
        return try Repo(JSONDecoder().decode(RepoNode.self, from: Data(json.utf8)))
    }

    private func row(_ id: String) -> [String: Any] {
        let can = scenario != .restricted
        let names = id == "A" ? assignees : []
        let users = names.map { ["id": "id-" + $0, "name": $0] }
        var labels = [["name": "bug", "id": "label-" + id, "color": "cc5533"]]
        if id == "A" { labels += extraLabels.map { ["name": $0, "id": $0] } }
        let repo: [String: Any] = ["nameWithOwner": "demo/" + id, "id": "repo-" + id, "isArchived": !can]
        return [
            "id": id, "repository": repo, "number": 12, "title": id == "A" ? title : "Second",
            "body": "Body", "url": "https://github.com/demo/\(id)/issues/12",
            "state": id == "A" ? state : "OPEN", "author": ["login": "tester"],
            "updatedAt": id == "A" ? "2026-12-14T08:00:00Z" : "2026-12-12T07:00:00Z",
            "labels": ["nodes": labels], "assignees": ["nodes": users],
            "milestone": id == "A" ? (milestone as Any? ?? NSNull()) : ["name": "v0.3", "id": "ms-" + id],
            "comments": ["totalCount": posted == nil ? 2 : 3],
            "locked": false, "viewerCanUpdate": can, "viewerCanAssign": can, "viewerCanLabel": can,
            "viewerCanSetMilestone": can, "viewerCanClose": can, "viewerCanReopen": can
        ]
    }

    private func message(_ id: String, _ text: String) -> [String: Any] {
        ["id": id, "author": ["login": id == "other" ? "other" : "tester"], "body": text,
         "createdAt": "2026-12-14T07:00:00Z", "updatedAt": "2026-12-14T07:00:00Z", "viewerCanUpdate": true]
    }

    private func pause() async {
        started.fulfill()
        for await _ in resume.stream { break }
    }

    private func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        func response(_ json: Any, more: Bool = false, status: Int = 200) throws -> (Data, URLResponse) {
            let headers = more ? ["Link": "<https://api.github.com/issues?page=2>; rel=\"next\""] : [:]
            let http = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers))
            return (try JSONSerialization.data(withJSONObject: json), http)
        }
        if request.httpMethod == "GET" {
            if url.path == "/issues" {
                let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
                XCTAssertEqual(query.first { $0.name == "filter" }?.value, "all")
                if query.first(where: { $0.name == "page" })?.value == "2" {
                    return try response([["node_id": "A"], ["node_id": "B"]])
                }
                if scenario == .slowList { await pause() }
                return try response([["node_id": "A"], ["node_id": "pr", "pull_request": [:]]] as [[String: Any]], more: true)
            }
            XCTAssertEqual(url.path, "/repos/demo/B/issues")
            return try response([["node_id": "B"]])
        }
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any]
        let variables = try XCTUnwrap(body?["variables"] as? [String: Any])
        let id = variables["id"] as? String ?? ""
        let input = variables["input"] as? [String: Any] ?? [:]
        let query = try XCTUnwrap(body?["query"] as? String)
        if !input.isEmpty {
            writes += 1
            if scenario == .denied { return try response(["message": "Forbidden"], status: 403) }
            if scenario == .lost { throw URLError(.timedOut) }
        }
        switch query {
        case IssueAPI.list:
            let ids = try XCTUnwrap(variables["ids"] as? [String])
            XCTAssertFalse(ids.contains("pr"))
            if scenario == .partial {
                return try response(["data": ["nodes": [row("A"), NSNull()] as [Any]], "errors": [["message": "Partial"]]] as [String: Any])
            }
            return try response(["data": ["nodes": ids.map(row)]])
        case IssueAPI.detail:
            let old = row(id)
            if scenario == .slowDetail && id == "A" { await pause() }
            if scenario == .stale { title = "Remote title" }
            return try response(["data": ["node": old]])
        case LinkedPullAPI.closing:
            return try response(["data": ["node": ["closedByPullRequestsReferences": ["nodes": [], "pageInfo": ["hasNextPage": false]]]]])
        case LinkedPullAPI.timeline:
            return try response(["data": ["node": ["timelineItems": ["nodes": [], "pageInfo": ["hasNextPage": false]]]]])
        case IssueAPI.comments:
            let first = variables["cursor"] is NSNull
            var nodes = first ? [message("other", "Other")] : [message("mine", comment)]
            if !first, let posted { nodes.append(message("posted", posted)) }
            let info: [String: Any] = ["hasNextPage": first, "endCursor": "more"]
            let thread: [String: Any] = ["nodes": nodes, "pageInfo": info]
            return try response(["data": ["node": ["comments": thread]]])
        case IssueAPI.create:
            XCTAssertEqual(input["repositoryId"] as? String, "repo-A")
            title = try XCTUnwrap(input["title"] as? String)
            return try response(["data": ["result": ["issue": row("A")]]])
        case IssueAPI.update:
            selectedIssue = try XCTUnwrap(input["id"] as? String)
            title = input["title"] as? String ?? title
            state = input["state"] as? String ?? state
            if input["milestoneId"] is NSNull {
                milestone = nil
            } else if let milestoneID = input["milestoneId"] as? String {
                milestone = ["name": milestoneID == "ms-A" ? "v0.3" : milestoneID, "id": milestoneID]
            }
            return try response(["data": ["result": ["issue": row(selectedIssue)]]])
        case IssueAPI.addComment:
            if scenario == .delayedComment { await pause() }
            selectedIssue = try XCTUnwrap(input["subjectId"] as? String)
            let value = try XCTUnwrap(input["body"] as? String)
            posted = value
            return try response(["data": ["result": ["commentEdge": ["node": message("posted", value)]]]])
        case IssueAPI.editComment:
            XCTAssertEqual(input["id"] as? String, "mine")
            comment = try XCTUnwrap(input["body"] as? String)
            return try response(["data": ["result": ["issueComment": message("mine", comment)]]])
        default:
            if input["labelableId"] as? String == "A" {
                let ids = try XCTUnwrap(input["labelIds"] as? [String])
                if query.contains("removeLabels") {
                    extraLabels.removeAll { ids.contains($0) }
                } else {
                    for id in ids where !extraLabels.contains(id) { extraLabels.append(id) }
                }
                return try response(["data": ["result": ["issue": row("A")]]])
            }
            if input["assignableId"] as? String == "A" {
                let ids = try XCTUnwrap(input["assigneeIds"] as? [String])
                if query.contains("removeAssignees") {
                    assignees.removeAll { ids.contains("id-" + $0) }
                } else {
                    for id in ids {
                        let login = id.hasPrefix("id-") ? String(id.dropFirst(3)) : id
                        if !assignees.contains(login) { assignees.append(login) }
                    }
                }
                return try response(["data": ["result": ["issue": row("A")]]])
            }
            if query.contains("IssueOptions") {
                let nodes: [[String: String]]
                if query.contains("labels(") {
                    nodes = [["id": "label-A", "name": "bug", "color": "cc5533"],
                             ["id": "qa", "name": "qa", "color": "3366cc"]]
                } else if query.contains("milestones(") {
                    nodes = [["id": "ms-A", "name": "v0.3"], ["id": "ms-next", "name": "v0.4"]]
                } else {
                    nodes = ["alice", "bob", "carol"].map { ["id": "id-" + $0, "name": $0] }
                }
                let choices: [String: Any] = ["nodes": nodes, "pageInfo": ["hasNextPage": false, "endCursor": ""]]
                return try response(["data": ["node": ["choices": choices]]])
            }
            throw URLError(.unsupportedURL)
        }
    }
}

@MainActor
final class IssueTests: XCTestCase {
    private func workspace(_ server: IssueServer) -> IssueWorkspace {
        IssueWorkspace(client: server.client, login: "tester")
    }

    func testPagingIdentityFilteringSortingAndGrouping() async throws {
        let desk = workspace(IssueServer())
        await desk.load()
        XCTAssertTrue(desk.more)
        XCTAssertEqual(desk.rows.map(\.id), ["A"])
        await desk.load(reset: false)
        XCTAssertFalse(desk.more)
        XCTAssertEqual(desk.rows.map(\.reference), ["demo/A#12", "demo/B#12"])
        var f = IssueFilter(search: "#12", person: "bob", label: "bug", milestone: "v0.3", grouping: .repo)
        XCTAssertEqual(f.groups(desk.rows).map(\.name), ["demo/A"])
        f.person = "-"
        XCTAssertEqual(f.groups(desk.rows).map(\.name), ["demo/B"])
        f.person = ""
        f.grouping = .assignee
        XCTAssertEqual(f.groups(desk.rows).flatMap(\.rows).count, 2)
        f.grouping = .none
        f.newest = false
        XCTAssertEqual(f.groups(desk.rows).flatMap(\.rows).map(\.id), ["B", "A"])
        f.state = .closed
        XCTAssertTrue(f.groups(desk.rows).flatMap(\.rows).isEmpty)
    }

    func testSwitchRepoDuringLoadAndPartialWarnings() async {
        let server = IssueServer(.slowList)
        let desk = workspace(server)
        let first = Task { await desk.load() }
        await fulfillment(of: [server.started], timeout: 5)
        desk.filter.repo = "demo/B"
        await desk.load()
        server.resume.continuation.yield()
        await first.value
        XCTAssertEqual(desk.rows.map(\.id), ["B"])
        let partial = workspace(IssueServer(.partial))
        await partial.load()
        XCTAssertEqual(partial.rows.count, 1)
        XCTAssertFalse(partial.warnings.isEmpty)
    }

    func testLateDetailAndSessionInvalidation() async {
        for invalidate in [false, true] {
            let server = IssueServer(.slowDetail)
            let desk = workspace(server)
            let first = Task { await desk.show("A") }
            await fulfillment(of: [server.started], timeout: 5)
            desk.drafts["A"] = "Private"
            if invalidate { desk.invalidate() } else { await desk.show("B") }
            server.resume.continuation.yield()
            await first.value
            XCTAssertEqual(desk.selected?.id, invalidate ? nil : "B")
            XCTAssertNil(desk.details["A"])
            if invalidate {
                XCTAssertTrue(desk.rows.isEmpty)
                XCTAssertTrue(desk.drafts.isEmpty)
            }
        }
    }

    func testCreateEditCloseReopenAndReload() async throws {
        let server = IssueServer()
        let desk = workspace(server)
        let repo = try IssueServer.repo()
        desk.newRepository = repo.nwo
        desk.newIssue = IssueText(title: "  ", body: "Body")
        let invalid = await desk.create(in: repo)
        XCTAssertFalse(invalid)
        desk.newIssue.title = "New"
        let made = await desk.create(in: repo)
        XCTAssertTrue(made)
        let created = try XCTUnwrap(desk.selected)
        XCTAssertEqual(created.title, "New")
        let edited = await desk.edit(created, text: IssueText(title: "Edited", body: "Body"))
        XCTAssertTrue(edited)
        XCTAssertEqual(desk.rows.first?.title, "Edited")
        await desk.toggleState(try XCTUnwrap(desk.selected))
        XCTAssertTrue(desk.rows.isEmpty)
        XCTAssertFalse(try XCTUnwrap(desk.selected).open)
        await desk.toggleState(try XCTUnwrap(desk.selected))
        XCTAssertEqual(desk.rows.first?.title, "Edited")
        let cold = workspace(server)
        await cold.show("A")
        XCTAssertTrue(try XCTUnwrap(cold.selected).open)
        XCTAssertEqual(cold.selected?.title, "Edited")
    }

    func testDraftsSurviveFailureAndRemoteEditsAreNotOverwritten() async throws {
        let server = IssueServer(.lost)
        let desk = workspace(server)
        desk.newRepository = "demo/A"
        desk.newIssue.title = "Keep"
        let made = try await desk.create(in: IssueServer.repo())
        XCTAssertFalse(made)
        XCTAssertEqual(desk.newIssue.title, "Keep")
        let writes = await server.writes
        XCTAssertEqual(writes, 1)
        let stale = IssueServer(.stale)
        let second = workspace(stale)
        await second.show("A")
        let edited = await second.edit(try XCTUnwrap(second.selected), text: IssueText(title: "Local"))
        XCTAssertFalse(edited)
        XCTAssertEqual(second.selected?.title, "Remote title")
        let total = await stale.writes
        XCTAssertEqual(total, 0)
    }

    func testCommentsAcrossPagesAndSelectionChange() async throws {
        let server = IssueServer(.delayedComment)
        let desk = workspace(server)
        await desk.show("A")
        let issue = try XCTUnwrap(desk.selected)
        let comments = try XCTUnwrap(desk.threads["A"])
        XCTAssertEqual(comments.map(\.id), ["other", "mine"])
        XCTAssertFalse(desk.canEditComment(comments[0], on: issue))
        desk.drafts["mine"] = "Modified"
        let ok = await desk.submitComment(issue, editing: comments[1])
        XCTAssertTrue(ok)
        XCTAssertEqual(desk.threads["A"]?.last?.body, "Modified")
        desk.drafts["A"] = "   "
        let blank = await desk.submitComment(issue)
        XCTAssertFalse(blank)
        desk.drafts["A"] = "Reply"
        let first = Task { await desk.submitComment(issue) }
        await fulfillment(of: [server.started], timeout: 5)
        await desk.show("B")
        desk.drafts["B"] = "Second draft"
        let duplicate = await desk.submitComment(issue)
        XCTAssertFalse(duplicate)
        server.resume.continuation.yield()
        let sent = await first.value
        XCTAssertTrue(sent)
        XCTAssertEqual(desk.selected?.id, "B")
        XCTAssertEqual(desk.drafts["B"], "Second draft")
        XCTAssertNil(desk.drafts["A"])
        let submitted = await server.selectedIssue
        XCTAssertEqual(submitted, "A")
        let writes = await server.writes
        XCTAssertEqual(writes, 2)
    }

    func testDeniedWritesAndRepositoryBoundChoices() async throws {
        for mode in [IssueServer.Scenario.restricted, .denied] {
            let server = IssueServer(mode)
            let desk = workspace(server)
            await desk.show("A")
            let row = try XCTUnwrap(desk.selected)
            let label = IssueOption(id: "label-B", name: "bug", color: nil)
            await desk.set(label, from: IssueChoices(field: .labels, repositoryID: "repo-B", values: [label]), on: row)
            desk.drafts["A"] = "Draft"
            let result = await desk.submitComment(row)
            XCTAssertFalse(result)
            XCTAssertEqual(desk.drafts["A"], "Draft")
            await desk.toggleState(row)
            XCTAssertEqual(desk.selected?.state, "OPEN")
            let total = await server.writes
            XCTAssertEqual(total, mode == .denied ? 2 : 0)
        }
    }

    func testFieldDeltasPreserveUnrelatedValues() async throws {
        let server = IssueServer()
        let desk = workspace(server)
        await desk.show("A")
        let original = try XCTUnwrap(desk.selected)
        let qa = IssueOption(id: "qa", name: "qa", color: nil)
        let labels = IssueChoices(field: .labels, repositoryID: "repo-A", values: [qa])
        await desk.set(qa, from: labels, on: original)
        let labeled = try XCTUnwrap(desk.selected)
        XCTAssertEqual(labeled.labels.list.map(\.name), ["bug", "qa"])
        XCTAssertEqual(labeled.assignees.list.count, 2)
        let people = IssueChoices(field: .assignees, repositoryID: "repo-A", values: labeled.assignees.list)
        await desk.set(labeled.assignees.list.first, from: people, on: labeled)
        XCTAssertEqual(desk.selected?.assignees.list.map(\.name), ["bob"])
        XCTAssertEqual(desk.rows.first?.labels.list.map(\.name), ["bug", "qa"])
        XCTAssertEqual(desk.rows.first?.milestone?.id, "ms-A")
    }

    func testDropOnAssigneeGroupReplacesAssigneesAndUnassignClearsThem() async throws {
        let server = IssueServer()
        let desk = workspace(server)
        await desk.load()
        await desk.load(reset: false)
        let original = try XCTUnwrap(desk.rows.first { $0.id == "A" })
        XCTAssertEqual(Set(original.assignees.list.map(\.name)), ["alice", "bob"])
        await desk.moveToAssigneeGroup(original, group: "@carol")
        XCTAssertEqual(desk.rows.first { $0.id == "A" }?.assignees.list.map(\.name), ["carol"])
        let moved = try XCTUnwrap(desk.rows.first { $0.id == "A" })
        await desk.moveToAssigneeGroup(moved, group: "@alice, @bob")
        XCTAssertEqual(Set(desk.rows.first { $0.id == "A" }?.assignees.list.map(\.name) ?? []), ["alice", "bob"])
        let multi = try XCTUnwrap(desk.rows.first { $0.id == "A" })
        await desk.moveToAssigneeGroup(multi, group: "담당자 없음")
        XCTAssertEqual(desk.rows.first { $0.id == "A" }?.assignees.list.map(\.name), [])
        let writes = await server.writes
        XCTAssertGreaterThan(writes, 0)
    }

    func testClearAllAssigneesUsesExistingMembershipWrites() async throws {
        let server = IssueServer()
        let desk = workspace(server)
        await desk.show("A")
        let original = try XCTUnwrap(desk.selected)
        XCTAssertEqual(Set(original.assignees.list.map(\.name)), ["alice", "bob"])
        await desk.clearAll(.assignees, on: original)
        XCTAssertEqual(desk.selected?.assignees.list.map(\.name), [])
        let writes = await server.writes
        XCTAssertEqual(writes, 2)
    }

    func testClearAllWithoutPermissionDoesNotWrite() async throws {
        let server = IssueServer(.restricted)
        let desk = workspace(server)
        await desk.show("A")
        let row = try XCTUnwrap(desk.selected)
        await desk.clearAll(.assignees, on: row)
        let writes = await server.writes
        XCTAssertEqual(writes, 0)
    }

    func testDropWithoutAssignPermissionShowsReasonAndDoesNotWrite() async throws {
        let server = IssueServer(.restricted)
        let desk = workspace(server)
        await desk.show("A")
        let row = try XCTUnwrap(desk.selected)
        await desk.moveToAssigneeGroup(row, group: "@carol")
        XCTAssertEqual(desk.saveError, "보관된 저장소의 이슈는 담당자를 바꿀 수 없습니다.")
        let writes = await server.writes
        XCTAssertEqual(writes, 0)
    }

    func testSetMembershipReplacesAssigneesAndLabels() async throws {
        let server = IssueServer()
        let desk = workspace(server)
        await desk.show("A")
        let original = try XCTUnwrap(desk.selected)
        await desk.setMembership(.assignees, to: [IssueOption(id: "id-carol", name: "carol", color: nil)], on: original)
        XCTAssertEqual(desk.selected?.assignees.list.map(\.name), ["carol"])
        XCTAssertEqual(desk.rows.first?.assignees.list.map(\.name), ["carol"])
        let labeled = try XCTUnwrap(desk.selected)
        await desk.setMembership(.labels, to: [
            IssueOption(id: "label-A", name: "bug", color: "cc5533"),
            IssueOption(id: "qa", name: "qa", color: "3366cc")
        ], on: labeled)
        XCTAssertEqual(desk.selected?.labels.list.map(\.name), ["bug", "qa"])
        let milestone = try XCTUnwrap(desk.selected)
        await desk.set(nil, from: IssueChoices(field: .milestone, repositoryID: "repo-A",
                                               values: milestone.milestone.map { [$0] } ?? []), on: milestone)
        XCTAssertNil(desk.selected?.milestone)
    }

    func testFailedStateChangeRollsBackOptimisticClose() async throws {
        let server = IssueServer(.denied)
        let desk = workspace(server)
        await desk.show("A")
        let row = try XCTUnwrap(desk.selected)
        await desk.toggleState(row)
        XCTAssertEqual(desk.selected?.state, "OPEN")
        XCTAssertNotNil(desk.saveError)
        XCTAssertTrue(desk.rows.contains { $0.id == "A" && $0.open })
    }
}
