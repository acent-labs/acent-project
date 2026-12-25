import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

private actor ProjectServer {
    enum Mode { case pages, repeatedCursor, rejected, partial, noAccess, lostResponse }
    let mode: Mode
    var priority = "low"
    var date = "2026-12-13"
    var writes = 0
    var cardLoads = 0
    var issueState = "OPEN"

    init(_ mode: Mode) { self.mode = mode }

    nonisolated var client: GitHubClient {
        GitHubClient(token: "") { try await self.send($0) }
    }

    private func page(_ rows: [[String: Any]], _ next: String? = nil) -> [String: Any] {
        ["nodes": rows, "pageInfo": ["hasNextPage": next != nil, "endCursor": next ?? ""] as [String: Any]]
    }

    private func project(_ id: String) -> [String: Any] {
        ["id": id, "number": 1, "title": "Project " + id, "url": "https://example.org", "closed": false,
         "repositories": page([]), "items": ["totalCount": 1]]
    }

    private func send(_ request: URLRequest) throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: ["X-OAuth-Scopes": "project"]))
        if url.path == "/user" { return (Data(#"{"login":"tester"}"#.utf8), response) }
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any]
        let variables = try XCTUnwrap(body?["variables"] as? [String: Any])
        let after = variables["after"] as? String
        let data: [String: Any]
        switch body?["query"] as? String {
        case Q.viewer:
            data = ["viewer": ["id": "tester", "login": "tester", "organizations": page([])]]
        case Q.viewerRepos:
            data = ["viewer": ["repositories": page([])]]
        case Q.dashboard:
            let empty = ["issueCount": 0]
            let first = page([["kind": "PullRequest", "id": "A", "title": "First"]], "review")
            data = ["review": first.merging(["issueCount": 2]) { a, _ in a }, "mine": empty, "assigned": empty]
        case Q.moreSearch:
            XCTAssertEqual(after, "review")
            let next = page([["kind": "PullRequest", "id": "A", "title": "First"],
                             ["kind": "PullRequest", "id": "B", "title": "Second"]])
            data = ["search": next.merging(["issueCount": 2]) { a, _ in a }]
        case Q.projects:
            if mode == .pages {
                let org: [String: Any] = ["id": "ORG", "login": "demo", "projectsV2": page([project("C")], "next")]
                let viewer = after == nil ? page([project("A")], "second") : page([project("A"), project("B")])
                let orgs = variables["orgAfter"] is String ? page([["id":"O2", "login":"other", "projectsV2":page([project("E")])]]) : page([org], "org")
                data = ["viewer": ["organizations": orgs, "projectsV2": viewer]]
            } else {
                data = ["viewer": ["organizations": page([]), "projectsV2": page([project("A")])]]
            }
        case Q.moreOrgProjects:
            XCTAssertEqual(variables["id"] as? String, "ORG")
            XCTAssertEqual(after, "next")
            data = ["node": ["id":"ORG", "login":"demo", "projectsV2":page([project("D")])]]
        case Q.projectDetail:
            let id = try XCTUnwrap(variables["id"] as? String)
            var node = project(id)
            let fields: [[String: Any]] = [
                ["id":"priority","name":"Priority","dataType":"SINGLE_SELECT",
                 "options":[["id":"high","name":"P1"], ["id":"low","name":"P2"]]],
                ["id":"due","name":"Target date","dataType":"DATE"]
            ]
            let index = Int(after ?? "0") ?? 0
            let target = id == "A" && index == 0
            let values: [[String: Any]] = [
                ["field":["id":"priority"], "optionId":target ? priority : "low"],
                ["field":["id":"due"], "date":target ? date : "2026-12-13"]
            ]
            let content = ["id":"work", "kind":"Issue", "title":"Shared issue", "state":issueState]
            let item: [String: Any] = ["id":"card-\(index)", "type":"ISSUE", "isArchived":false, "fieldValues":page(values), "content":content]
            let next = mode == .pages && id == "A" && index < 11 ? "\(index + 1)" : nil
            node["fields"] = page(fields)
            node["viewerCanUpdate"] = mode != .noAccess
            node["items"] = page([item], mode == .repeatedCursor ? "same" : next)
            if mode == .partial { node["items"] = ["nodes":[item,NSNull()] as [Any]] }
            cardLoads += 1
            data = ["node":node]
        case LinkedPullAPI.closing:
            data = ["node": ["closedByPullRequestsReferences": ["nodes": [], "pageInfo": ["hasNextPage": false]]]]
        case LinkedPullAPI.timeline:
            data = ["node": ["timelineItems": ["nodes": [], "pageInfo": ["hasNextPage": false]]]]
        case IssueAPI.detail, IssueAPI.update:
            if variables["input"] != nil {
                let input = try XCTUnwrap(variables["input"] as? [String: Any])
                XCTAssertEqual(input["id"] as? String, "work")
                issueState = try XCTUnwrap(input["state"] as? String)
            }
            let row: [String: Any] = [
                "id":"work", "title":"Shared issue", "number":42, "state":issueState,
                "repository":["id":"repo", "nameWithOwner":"demo/app", "isArchived":false] as [String:Any],
                "url":"https://example.org/issues/42", "updatedAt":"2026-12-14T12:00:00Z",
                "labels":page([]), "assignees":page([]), "comments":["totalCount":0],
                "locked":false, "viewerCanUpdate":true, "viewerCanAssign":true, "viewerCanLabel":true,
                "viewerCanSetMilestone":true, "viewerCanClose":true, "viewerCanReopen":true
            ]
            data = variables["input"] != nil ? ["result":["issue":row]] : ["node":row]
        case Q.updateStatus:
            let input = try XCTUnwrap(variables["input"] as? [String: Any])
            XCTAssertEqual(input["projectId"] as? String, "A")
            XCTAssertEqual(input["itemId"] as? String, "card-0")
            let value = try XCTUnwrap(input["value"] as? [String: String])
            writes += 1
            if mode == .rejected { throw GitHubError.http(403, "Denied") }
            switch input["fieldId"] as? String {
            case "priority": priority = try XCTUnwrap(value["singleSelectOptionId"])
            case "due": date = try XCTUnwrap(value["date"])
            default: XCTFail()
            }
            if mode == .lostResponse { throw URLError(.timedOut) }
            data = ["updateProjectV2ItemFieldValue": ["projectV2Item":["id":"card-0"]]]
        default: throw URLError(.badURL)
        }
        return (try JSONSerialization.data(withJSONObject: ["data":data]), response)
    }
}

@MainActor
final class ProjectHomeTests: XCTestCase {
    private func setup(_ mode: ProjectServer.Mode) async -> (AppStore, ProjectServer) {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        let server = ProjectServer(mode)
        let store = AppStore(snapshotURL: url)
        await store.connect { _ in (server.client, "fixture") }
        return (store, server)
    }

    func testMultipleOwnersSearchAndMoreThanTenCardPages() async {
        let (store, _) = await setup(.pages)
        XCTAssertEqual(store.section, .home)
        XCTAssertEqual(store.projects?.count, 5)
        XCTAssertEqual(store.projects?.first { $0.id == "D" }?.owner, "demo")
        XCTAssertEqual(store.projects?.first { $0.id == "E" }?.owner, "other")
        XCTAssertEqual(store.projectCache["A"]?.items.count, 12)
        XCTAssertEqual(store.dash?.review.items.map(\.id), ["A", "B"])
        let cards = store.homeProjects.flatMap(\.cards)
        XCTAssertEqual(cards.count, 16)
        XCTAssertEqual(Set(cards.map(\.id)).count, cards.count)
        XCTAssertTrue(store.homeWarnings.isEmpty)
    }

    func testIncompleteAndLoopingPagesCannotBecomeHealthyZeros() async {
        for mode in [ProjectServer.Mode.repeatedCursor, .partial] {
            let (store, server) = await setup(mode)
            XCTAssertTrue(store.homeProjects.isEmpty)
            XCTAssertFalse(store.homeWarnings.isEmpty)
            XCTAssertNil(store.snapshots["A"])
            let loads = await server.cardLoads
            XCTAssertLessThanOrEqual(loads, 2)
        }
    }

    func testClosingLinkedIssueRefreshesHomeWithoutManualReload() async throws {
        let (store, _) = await setup(.noAccess)
        let desk = try XCTUnwrap(store.issues)
        await desk.show("work")
        XCTAssertEqual(store.homeProjects.first?.count(.open), 1)
        await desk.toggleState(try XCTUnwrap(desk.selected))
        XCTAssertEqual(desk.selected?.state, "CLOSED")
        for _ in 0..<100 where store.homeProjects.first?.count(.done) != 1 {
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTAssertEqual(store.homeProjects.first?.count(.done), 1)
        XCTAssertEqual(store.homeProjects.first?.count(.open), 0)
    }

    func testFieldWritesAreVerifiedEvenAfterLostResponse() async throws {
        for mode in [ProjectServer.Mode.pages, .lostResponse, .rejected, .noAccess] {
            let (store, server) = await setup(mode)
            let p = try XCTUnwrap(store.projectCache["A"])
            let priority = try XCTUnwrap(p.priorityField)
            let date = try XCTUnwrap(p.dateFields.first)
            if mode == .noAccess {
                XCTAssertNil(store.fieldTarget(p, p.items[0], priority))
                XCTAssertNil(store.fieldTarget(p, p.items[0], date))
                continue
            }
            let first = try XCTUnwrap(store.fieldTarget(p, p.items[0], priority))
            let second = try XCTUnwrap(store.fieldTarget(p, p.items[0], date))
            await store.changeField(first, to: "unknown")
            await store.changeField(second, to: "2026-02-30")
            await store.changeStatus(first, to: "high")
            let invalid = await server.writes
            XCTAssertEqual(invalid, 0)
            await store.changeField(first, to: "high")
            await store.changeField(second, to: "2026-12-20")
            let updated = try XCTUnwrap(store.homeProjects.first { $0.id == "A" }?.cards.first)
            XCTAssertEqual(updated.priority, mode == .rejected ? "P2" : "P1")
            XCTAssertEqual(updated.due, Fmt.day(mode == .rejected ? "2026-12-13" : "2026-12-20"))
            if mode == .pages {
                XCTAssertEqual(store.homeProjects.flatMap(\.cards).filter { $0.priority == "P1" }.count, 1)
                XCTAssertEqual(store.homeProjects.flatMap(\.cards).filter { $0.due == Fmt.day("2026-12-20") }.count, 1)
            }
            XCTAssertEqual(store.statusErrors["A"] != nil, mode == .rejected)
            if mode != .rejected { await store.changeField(first, to: "low") }
            let writes = await server.writes
            XCTAssertEqual(writes, 2)
        }
    }

    func testSavedViewsAndCheckpointsAreAccountScoped() async throws {
        let key = "Test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName:key))
        defer { defaults.removePersistentDomain(forName:key) }
        let (store, _) = await setup(.pages)
        let first = HomePreferences(account:"alice", defaults:defaults)
        first.togglePin("A")
        first.filter = HomeFilter(projectID:"A", metric:.open, priority:"P2", search:"Shared", pinnedOnly:true)
        first.save(name:"  Watch  ")
        first.save(name:"Watch")
        first.review(store.homeProjects)
        let restored = HomePreferences(account:"Alice", defaults:defaults)
        let view = try XCTUnwrap(restored.views.first)
        XCTAssertEqual(restored.views.count, 1)
        XCTAssertEqual(view.filter, first.filter)
        XCTAssertEqual(restored.checked.count, 5)
        let matches = store.homeProjects.flatMap(\.cards).filter { view.filter.matches($0, pins: restored.pins) }
        XCTAssertEqual(matches.count, 12)
        XCTAssertTrue(matches.allSatisfy { $0.ref.project.id == "A" })
        let other = HomePreferences(account:"bob", defaults:defaults)
        XCTAssertTrue(other.pins.isEmpty && other.views.isEmpty && other.checked.isEmpty)
        restored.remove(view.id)
        XCTAssertTrue(restored.views.isEmpty)
    }

    func testMetricsAndDrillDownUseSameCards() throws {
        let today = try XCTUnwrap(Fmt.day("2026-12-14"))
        let status = PField(id: "s", name: "Status", dataType: "SINGLE_SELECT", options:
            ["Blocked", "In Progress", "Done", "미완료"].map { OptionNode(id: $0, name: $0, color: nil) })
        let priority = PField(id: "p", name: "우선순위", dataType: "SINGLE_SELECT",
                              options: [OptionNode(id: "p1", name: "P1", color: nil)])
        let start = PField(id: "a", name: "Start date", dataType: "DATE", options: [])
        let end = PField(id: "b", name: "Target date", dataType: "DATE", options: [])
        func item(_ id: String, _ state: String, _ due: String?, blocked: Int = 0, pr: Bool = false) throws -> PItem {
            var values: [[String: Any]] = [
                ["field":["id":"s"], "optionId":state], ["field":["id":"p"], "optionId":"p1"],
                ["field":["id":"a"], "date":"2026-12-01"]
            ]
            if let due { values.append(["field":["id":"b"], "date":due]) }
            let content: [String: Any] = ["id":id, "title":"Title", "kind":pr ? "PullRequest" : "Issue",
                "state":"OPEN", "issueDependenciesSummary":["blockedBy": blocked],
                "assignees":["nodes":[["login":"lee"]]], "repository":["nameWithOwner":"demo/app"],
                "reviewDecision":pr ? "REVIEW_REQUIRED" : "", "updatedAt":"2026-11-01T00:00:00Z"]
            let json: [String:Any] = ["id":id, "type":pr ? "PULL_REQUEST" : "ISSUE", "isArchived":false,
                "updatedAt":"2026-12-13T04:00:00Z", "content":content, "fieldValues":["nodes":values]]
            return PItem(try JSONDecoder().decode(ItemNode.self, from: JSONSerialization.data(withJSONObject:json)))
        }
        let cards = try [
            item("A", "Blocked", "2026-12-13", blocked: 1),
            item("B", "In Progress", "2026-12-14", blocked: 1),
            item("C", "Done", "2026-12-01"),
            item("D", "미완료", nil),
            item("E", "In Progress", "2026-12-21", pr: true)
        ]
        let project = Project(id: "demo", number: 1, title: "Demo", desc: "", url: nil, closed: false, owner: "lee",
                              repos: [], fields: [priority, status, start, end], items: cards, viewerCanUpdate: true, loadedAt: today)
        let report = HomeProject(project, config: project.spanConfig(nil), checked: Day.add(today, -3), today: today)
        XCTAssertEqual(report.count(.open), 4)
        XCTAssertEqual(report.count(.active), 2)
        XCTAssertEqual(report.count(.blocked), 2)
        XCTAssertEqual(report.count(.late), 1)
        XCTAssertEqual(report.count(.soon), 2)
        XCTAssertEqual(report.count(.review), 1)
        XCTAssertEqual(report.count(.changed), 5)
        XCTAssertEqual(report.count(.high), 4)
        XCTAssertEqual(report.count(.stale), 0)
        for metric in HomeMetric.allCases {
            let filter = HomeFilter(projectID:"demo", metric:metric, repo:"demo/app", assignee:"lee")
            XCTAssertEqual(report.cards.filter { filter.matches($0, pins: []) }.count, report.count(metric))
        }
    }
}
