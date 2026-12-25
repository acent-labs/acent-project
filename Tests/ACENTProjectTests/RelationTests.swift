import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

private actor RelationServer {
    enum Mode { case normal, empty, readOnly, archived, unsupported, denied, partial, repeated, lost, noChange, unavailable, full, deep }
    let mode: Mode
    let entered = XCTestExpectation(description: "Relationship preflight")
    let resume = AsyncStream<Void>.makeStream()
    private var tree = ["A": ["B", "C"], "B": ["D"]]
    private var dependencies = ["A": ["E", "C"], "F": ["A"]]
    private var closed: Set<String> = ["C"]
    private let numbers = ["A": 41, "B": 42, "C": 43, "D": 44, "E": 45, "F": 46, "G": 41, "H": 48]
    private let titles = [
        "A": "프로젝트별 마감 현황 표시", "B": "기한 초과 필터 연결",
        "C": "날짜 필드 조회", "D": "시간대 경계 테스트", "E": "프로젝트 읽기 권한 확인",
        "F": "주간 보고서에 진행률 반영", "G": "다른 저장소의 이슈", "H": "추가 작업"
    ]
    private var pause = false
    private(set) var writes = 0
    private(set) var lastInput: [String: String] = [:]
    private(set) var replaceParent: Bool?
    private(set) var calls = 0

    init(_ mode: Mode = .normal) {
        self.mode = mode
        if mode == .empty { tree = [:]; dependencies = [:] }
        if mode == .full { tree["A"] = (0..<100).map { "child-\($0)" } }
        if mode == .deep {
            for n in 1...8 { tree["level-\(n)"] = [n == 1 ? "A" : "level-\(n - 1)"] }
        }
    }

    func pauseNextRead() { pause = true }

    nonisolated var client: GitHubClient {
        GitHubClient(token: "") { try await self.respond($0) }
    }

    private func parent(_ id: String) -> String? { tree.first { $0.value.contains(id) }?.key }

    private func blocking(_ id: String) -> [String] {
        dependencies.filter { $0.value.contains(id) }.keys.sorted()
    }

    private func row(_ id: String) -> [String:Any] {
        let repo = id == "G" ? "demo/api" : "demo/desk"
        let editable = mode != .readOnly && mode != .archived
        let children = tree[id] ?? []
        let done = children.filter(closed.contains).count
        let before = dependencies[id] ?? []
        let after = blocking(id)
        let summary = ["completed": done, "total": children.count, "percentCompleted": children.isEmpty ? 0 : done * 100 / children.count]
        let counts = ["blockedBy": before.filter { !closed.contains($0) }.count,
                      "blocking": after.filter { !closed.contains($0) }.count,
                      "totalBlockedBy": before.count, "totalBlocking": after.count]
        let repository: [String:Any] = ["id":repo, "nameWithOwner":repo, "isArchived":mode == .archived,
                                        "viewerPermission": mode == .readOnly ? "READ" : "TRIAGE"]
        return [
            "id":id, "title":titles[id] ?? id, "number":numbers[id] ?? 49, "repository":repository,
            "state":closed.contains(id) ? "CLOSED" : "OPEN", "updatedAt":"2026-12-14T14:00:00Z",
            "body":"상세 내용", "url":"https://github.com/\(repo)/issues/\(numbers[id] ?? 49)",
            "labels":["nodes":[]], "assignees":["nodes":[]], "comments":["totalCount":0], "locked":false,
            "viewerCanUpdate":editable, "viewerCanLabel":editable, "viewerCanAssign":editable,
            "viewerCanSetMilestone":editable, "viewerCanClose":editable, "viewerCanReopen":editable,
            "viewerCanUpdateMetadata":editable, "subIssuesSummary":summary, "issueDependenciesSummary":counts
        ]
    }

    private func respond(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        func reply(_ body: Any, status: Int = 200) throws -> (Data, URLResponse) {
            let http = try XCTUnwrap(HTTPURLResponse(url:url, statusCode:status, httpVersion:nil, headerFields:nil))
            return (try JSONSerialization.data(withJSONObject:body), http)
        }
        if request.httpMethod == "GET" {
            return try reply(["A","B","C","D","E","F","G"].map { ["node_id":$0] })
        }
        let body = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String:Any]
        let query = try XCTUnwrap(body?["query"] as? String)
        let variables = try XCTUnwrap(body?["variables"] as? [String:Any])
        let id = variables["id"] as? String ?? ""
        if query == IssueAPI.list || query == RelationAPI.summaries {
            if mode == .unsupported && query == RelationAPI.summaries {
                return try reply(["errors":[["message":"Field 'issueDependenciesSummary' doesn't exist"]]])
            }
            let ids = try XCTUnwrap(variables["ids"] as? [String])
            return try reply(["data":["nodes":ids.map { id -> [String:Any] in
                var result = row(id)
                if let parent = parent(id) { result["parent"] = row(parent) }
                return result
            }]])
        }
        if query == RelationAPI.ancestor {
            var node: [String:Any] = ["id":id]
            node["parent"] = parent(id).map { ["id":$0] as Any } ?? NSNull()
            return try reply(["data":["node":node]])
        }
        if query == IssueAPI.detail {
            return try reply(["data":["node":row(id)]])
        }
        if query == LinkedPullAPI.closing {
            return try reply(["data":["node":["closedByPullRequestsReferences":["nodes":[], "pageInfo":["hasNextPage":false]]]]])
        }
        if query == LinkedPullAPI.timeline {
            return try reply(["data":["node":["timelineItems":["nodes":[], "pageInfo":["hasNextPage":false]]]]])
        }
        if query == RelationAPI.lookup {
            let n = try XCTUnwrap(variables["number"] as? Int)
            let repo = try XCTUnwrap(variables["repo"] as? String)
            let target = numbers.first { $0.value == n && ($0.key == "G" ? repo == "api" : repo == "desk") }?.key
            let result: [String:Any] = ["issue": target.map { row($0) as Any } ?? NSNull()]
            return try reply(["data":["repository":result]])
        }
        if let kind = [RelationKind.child, .blockedBy, .blocking].first(where: { query == RelationAPI.page($0) }) {
            calls += 1
            if pause {
                pause = false
                entered.fulfill()
                for await _ in resume.stream { break }
            }
            if kind == .blockedBy && mode == .unsupported {
                return try reply(["errors":[["message":"Cannot query field blockedBy"]]])
            }
            if mode == .unavailable && writes > 0 { throw URLError(.notConnectedToInternet) }
            var node = row(id)
            node["parent"] = parent(id).map { row($0) as Any } ?? NSNull()
            let links = kind == .child ? tree[id] ?? [] : kind == .blockedBy ? dependencies[id] ?? [] : blocking(id)
            let start = Int(variables["cursor"] as? String ?? "0") ?? 0
            let end = min(start + 1, links.count)
            let page: [String:Any] = ["hasNextPage":mode == .repeated || end < links.count, "endCursor":mode == .repeated ? "1" : "\(end)"]
            var items: [Any] = links.dropFirst(start).prefix(1).map(row)
            if mode == .partial && kind == .child && start == 1 { items = [NSNull()] }
            node["links"] = ["pageInfo":page, "totalCount":links.count, "nodes":items] as [String:Any]
            return try reply(["data":["node":node]])
        }
        let input = try XCTUnwrap(variables["input"] as? [String:Any])
        writes += 1
        lastInput = input.compactMapValues { $0 as? String }
        replaceParent = input["replaceParent"] as? Bool
        if mode == .denied { return try reply(["message":"Forbidden"], status:403) }
        if query == IssueAPI.createChild {
            let parent = try XCTUnwrap(input["parentIssueId"] as? String)
            tree[parent,default:[]].append("H")
            var created = row("H")
            created["createdParent"] = ["id":parent]
            return try reply(["data":["result":["issue":created]]])
        }
        let main = try XCTUnwrap(input["issueId"] as? String)
        let other = try XCTUnwrap((input["subIssueId"] ?? input["blockingIssueId"]) as? String)
        if mode != .noChange {
            switch query {
            case RelationAPI.write(.reprioritizeSubIssue):
                tree[main]?.removeAll { $0 == other }
                let anchor = try XCTUnwrap((input["beforeId"] ?? input["afterId"]) as? String)
                let index = try XCTUnwrap(tree[main]?.firstIndex(of: anchor))
                tree[main]?.insert(other, at: index + (input["afterId"] == nil ? 0 : 1))
            case RelationAPI.write(.addSubIssue): tree[main, default: []].append(other)
            case RelationAPI.write(.removeSubIssue): tree[main]?.removeAll { $0 == other }
            case RelationAPI.write(.addBlockedBy): dependencies[main, default: []].append(other)
            case RelationAPI.write(.removeBlockedBy): dependencies[main]?.removeAll { $0 == other }
            default: throw URLError(.unsupportedURL)
            }
        }
        if mode == .lost { throw URLError(.timedOut) }
        var receipt = ["issue":["id":main]]
        if query != RelationAPI.write(.reprioritizeSubIssue) { receipt["other"] = ["id":other] }
        return try reply(["data":["result":receipt]])
    }
}

@MainActor
final class RelationTests: XCTestCase {
    private func setup(_ mode: RelationServer.Mode = .normal, id: String = "A") async -> (RelationServer, IssueWorkspace) {
        let server = RelationServer(mode)
        let desk = IssueWorkspace(client:server.client, login:"tester")
        await desk.show(id)
        await desk.relations.load(id)
        return (server, desk)
    }

    func testSummaryProgressDirectionsAndNavigation() async throws {
        let (_, desk) = await setup()
        await desk.load()
        let links = desk.relations
        await links.loadSummaries(desk.rows.map(\.id))
        XCTAssertEqual(desk.blockedRows.map(\.id), ["A","F"])
        XCTAssertEqual(links.summaries["B"]?.parent?.number, 41)
        XCTAssertEqual(links.summaries["A"]?.subIssuesSummary, ChildProgress(completed:1,total:2,percentCompleted:50))
        XCTAssertEqual(links.groups[.blockedBy]?.dependencies?.blockedBy, 1)
        XCTAssertEqual(links.groups[.blockedBy]?.items.map(\.id), ["E","C"])
        XCTAssertEqual(links.groups[.blocking]?.items.map(\.id), ["F"])
        let children = try XCTUnwrap(links.groups[.child])
        XCTAssertEqual(children.items.map(\.id), ["B","C"])
        XCTAssertEqual(children.items.first?.subIssuesSummary?.total, 1)
        let nested = try await links.children("B")
        XCTAssertEqual(nested.items.map(\.id), ["D"])
        await desk.follow(children.items[0])
        await links.load("B")
        XCTAssertEqual(links.groups[.child]?.parent?.id, "A")
        XCTAssertEqual(desk.selectedID, "B")
        await desk.previousIssue()
        XCTAssertEqual(desk.selectedID, "A")
        XCTAssertTrue(desk.showingRelations)
    }

    func testEmptyIsDifferentFromPartialOrUnsupported() async throws {
        let (_, empty) = await setup(.empty)
        XCTAssertEqual(empty.relations.groups.count, 3)
        XCTAssertTrue(empty.relations.groups.values.allSatisfy { $0.warning == nil && $0.items.isEmpty })
        let (_, partial) = await setup(.partial)
        XCTAssertNotNil(partial.relations.groups[.child]?.warning)
        XCTAssertFalse(partial.relations.canEdit(.child))
        XCTAssertTrue(partial.relations.canEdit(.blockedBy))
        let (_, unavailable) = await setup(.unsupported)
        await unavailable.load()
        await unavailable.relations.loadSummaries(["A"])
        XCTAssertNotNil(unavailable.relations.summaryWarning)
        XCTAssertNotNil(unavailable.relations.errors[.blockedBy])
        XCTAssertNotNil(unavailable.relations.groups[.child])
        XCTAssertNil(unavailable.detailErrors["A"])
        XCTAssertFalse(unavailable.rows.isEmpty)
        let (loop, stuck) = await setup(.repeated)
        XCTAssertEqual(stuck.relations.errors.count, 3)
        let count = await loop.calls
        XCTAssertLessThanOrEqual(count, 6)
    }

    func testCrossRepositoryLookupAndInvalidAddresses() async throws {
        let (_, desk) = await setup()
        let source = try XCTUnwrap(desk.relations.groups[.child]?.issue)
        let address = try XCTUnwrap(IssueAddress("demo/api#41", defaultRepo:"demo/desk"))
        XCTAssertEqual(address, IssueAddress("https://github.com/demo/api/issues/41", defaultRepo:"demo/desk"))
        let target = try await desk.relations.find(address, source:source)
        XCTAssertEqual(target.id, "G")
        XCTAssertEqual(source.number, target.number)
        for value in ["#0", "-1", "https://example.com/demo/api/issues/41", "https://github.com/demo/api/pull/41", "../api#41", "not-an-issue"] {
            XCTAssertNil(IssueAddress(value, defaultRepo:"demo/desk"))
        }
        do {
            _ = try await desk.relations.find(try XCTUnwrap(IssueAddress("#41", defaultRepo:"demo/desk")), source:source)
            XCTFail()
        } catch { XCTAssertTrue(error is RelationError) }
    }

    func testAllFourAddAndRemoveDirections() async throws {
        for kind in RelationKind.allCases {
            let (server, desk) = await setup(.empty)
            let links = desk.relations
            let a = try XCTUnwrap(links.groups[kind.section]?.issue)
            let g = try await links.find(try XCTUnwrap(IssueAddress("demo/api#41", defaultRepo:"demo/desk")), source:a)
            let add = RelationChange(source:a, target:g, kind:kind, action:.add)
            await links.submit(add)
            XCTAssertNil(links.problem)
            XCTAssertNotNil(links.notice)
            XCTAssertEqual(links.groups[kind.section]?.links(kind).map(\.id), ["G"])
            let payload = await server.lastInput
            let reverse = kind == .parent || kind == .blocking
            XCTAssertEqual(payload["issueId"], reverse ? "G" : "A")
            XCTAssertEqual(payload[kind.hierarchy ? "subIssueId" : "blockingIssueId"], reverse ? "A" : "G")
            if kind.hierarchy {
                let replace = await server.replaceParent
                XCTAssertEqual(replace, false)
            }
            await links.submit(add)
            let added = await server.writes
            XCTAssertEqual(added, 1)
            await links.submit(RelationChange(source:a, target:g, kind:kind, action:.remove))
            XCTAssertNil(links.problem)
            XCTAssertEqual(links.groups[kind.section]?.links(kind).count, 0)
            let writes = await server.writes
            XCTAssertEqual(writes, 2)
        }
    }

    func testMoveAndPreventUnintendedReparentOrCycle() async throws {
        let (server, desk) = await setup()
        let links = desk.relations
        let initial = try XCTUnwrap(links.groups[.child])
        let c = initial.items[1]
        let a = initial.issue
        let change = RelationChange(source:a, target:c, kind:.child, action:.before("B"))
        await links.submit(change)
        XCTAssertEqual(links.groups[.child]?.items.map(\.id), ["C","B"])
        await links.submit(change)
        let other = try await links.children("D")
        await links.submit(RelationChange(source:a, target:other.issue, kind:.child, action:.add))
        await links.submit(RelationChange(source:a, target:a, kind:.child, action:.add))
        let blocker = try XCTUnwrap(links.groups[.blocking]?.items.first)
        await links.submit(RelationChange(source:a, target:blocker, kind:.blockedBy, action:.add))
        let writes = await server.writes
        XCTAssertEqual(writes, 1)
    }

    func testReadOnlyArchivedAndRejectedMutation() async throws {
        for mode in [RelationServer.Mode.readOnly, .archived, .denied] {
            let (server, desk) = await setup(mode)
            let group = try XCTUnwrap(desk.relations.groups[.child])
            let change = RelationChange(source:group.issue, target:group.items[0], kind:.child, action:.remove)
            await desk.relations.submit(change)
            let writes = await server.writes
            XCTAssertEqual(writes, mode == .denied ? 1 : 0)
            XCTAssertEqual(desk.relations.groups[.child]?.items.count, 2)
            XCTAssertNil(desk.relations.notice)
            if mode == .denied { XCTAssertNotNil(desk.relations.problem) }
        }
    }

    func testLostResponseAndUnverifiedSave() async throws {
        for mode in [RelationServer.Mode.lost, .unavailable, .noChange] {
            let (server, desk) = await setup(mode)
            let group = try XCTUnwrap(desk.relations.groups[.blockedBy])
            let change = RelationChange(source:group.issue, target:group.items[0], kind:.blockedBy, action:.remove)
            await desk.relations.submit(change)
            if mode == .lost {
                XCTAssertNotNil(desk.relations.notice)
                XCTAssertEqual(desk.relations.groups[.blockedBy]?.dependencies?.blockedBy, 0)
            } else {
                XCTAssertNil(desk.relations.notice)
                XCTAssertNotNil(desk.relations.problem)
            }
            let writes = await server.writes
            XCTAssertEqual(writes, 1)
        }
    }

    func testDuplicateClicksAndSessionInvalidation() async throws {
        for invalidate in [false,true] {
            let (server, desk) = await setup()
            let links = desk.relations
            let group = try XCTUnwrap(links.groups[.child])
            let change = RelationChange(source:group.issue, target:group.items[0], kind:.child, action:.remove)
            await server.pauseNextRead()
            let first = Task { await links.submit(change) }
            await fulfillment(of:[server.entered], timeout:5)
            if invalidate { desk.invalidate() }
            else { await links.submit(change) }
            server.resume.continuation.yield()
            await first.value
            let count = await server.writes
            XCTAssertEqual(count, invalidate ? 0 : 1)
            if invalidate { XCTAssertTrue(links.groups.isEmpty) }
        }
    }

    func testNestedCycleDepthAndChildCountLimits() async throws {
        for (mode, id, address) in [(RelationServer.Mode.normal,"D","#41"), (.full,"A","#48"), (.deep,"A","#48")] {
            let (server, desk) = await setup(mode, id:id)
            let links = desk.relations
            let source = try XCTUnwrap(links.groups[.child]?.issue)
            let target = try await links.find(try XCTUnwrap(IssueAddress(address, defaultRepo:"demo/desk")), source:source)
            await links.submit(RelationChange(source:source, target:target, kind:.child, action:.add))
            XCTAssertNotNil(links.problem)
            let count = await server.writes
            XCTAssertEqual(count, 0)
        }
    }

    func testCreateChildUsesParentInOneWriteAndPreservesRejectedDraft() async throws {
        let repoData = Data("""
        {"id":"demo/desk","name":"desk","nameWithOwner":"demo/desk","owner":{"login":"demo"},
         "url":"https://github.com/demo/desk","isPrivate":true,"isArchived":false,"isFork":false,
         "stargazerCount":0,"hasIssuesEnabled":true,"viewerCanCreateIssues":true,
         "issues":{"totalCount":7},"pullRequests":{"totalCount":0},"repositoryTopics":{"nodes":[]}}
        """.utf8)
        let repo = try Repo(JSONDecoder().decode(RepoNode.self, from:repoData))
        for mode in [RelationServer.Mode.normal, .denied, .readOnly] {
            let (server, desk) = await setup(mode)
            let source = try XCTUnwrap(desk.relations.groups[.child]?.issue)
            desk.newRepository = repo.nwo
            desk.newIssue = IssueText(title:"추가 작업", body:"상세 내용")
            desk.filter.blockedOnly = true
            let ok = await desk.create(in:repo, parent:source)
            let input = await server.lastInput
            let writes = await server.writes
            XCTAssertEqual(writes, mode == .readOnly ? 0 : 1)
            if mode == .normal {
                XCTAssertTrue(ok)
                XCTAssertEqual(input["parentIssueId"], "A")
                XCTAssertEqual(input["repositoryId"], "demo/desk")
                XCTAssertEqual(desk.selectedID, "H")
                XCTAssertFalse(desk.filter.blockedOnly)
                await desk.relations.load("H")
                XCTAssertEqual(desk.relations.groups[.child]?.parent?.id, "A")
                XCTAssertNil(desk.saveError)
            } else {
                XCTAssertFalse(ok)
                XCTAssertNotNil(desk.saveError)
                XCTAssertTrue(desk.newIssue.valid)
            }
        }
    }

    func testCannotSubmitForPreviousSelection() async throws {
        let (server, desk) = await setup()
        let links = desk.relations
        let initial = try XCTUnwrap(links.groups[.child])
        let change = RelationChange(source:initial.issue, target:initial.items[0], kind:.child, action:.remove)
        await server.pauseNextRead()
        let task = Task { await links.submit(change) }
        await fulfillment(of:[server.entered], timeout:5)
        await desk.show("E")
        server.resume.continuation.yield()
        await task.value
        await links.load("E")
        XCTAssertEqual(links.groups[.child]?.issue.id, "E")
        let writes = await server.writes
        XCTAssertEqual(writes, 0)
    }

    func testLatePageCannotReplaceNextIssue() async throws {
        let (server, desk) = await setup()
        await server.pauseNextRead()
        let original = Task { await desk.relations.load("A") }
        await fulfillment(of: [server.entered], timeout: 5)
        await desk.show("B", viaRelation: true)
        await desk.relations.load("B")
        server.resume.continuation.yield()
        await original.value
        XCTAssertTrue(desk.showingRelations)
        XCTAssertEqual(desk.relations.groups.count, 3)
        XCTAssertTrue(desk.relations.groups.values.allSatisfy { $0.issue.id == "B" })
        XCTAssertEqual(desk.relations.groups[.child]?.items.map(\.id), ["D"])
    }

    func testReorderedChildrenAndReconciliationUpdateSummaries() async throws {
        let (_, desk) = await setup()
        await desk.load()
        let links = desk.relations
        let initial = try XCTUnwrap(links.groups[.child])
        await links.submit(RelationChange(source:initial.issue, target:initial.items[0], kind:.child, action:.after("C")))
        XCTAssertEqual(links.groups[.child]?.items.map(\.id), ["C", "B"])
        await links.submit(RelationChange(source:initial.issue, target:initial.items[0], kind:.child, action:.remove))
        let blockers = try XCTUnwrap(links.groups[.blockedBy])
        await links.submit(RelationChange(source:blockers.issue, target:blockers.items[0], kind:.blockedBy, action:.remove))
        await links.loadSummaries(desk.rows.map(\.id))
        XCTAssertEqual(links.summaries["A"]?.subIssuesSummary.percentCompleted, 100)
        XCTAssertEqual(links.summaries["A"]?.issueDependenciesSummary.blockedBy, 0)
        XCTAssertEqual(links.summaries["A"]?.issueDependenciesSummary.totalBlockedBy, 1)
        XCTAssertEqual(desk.blockedRows.map(\.id), ["F"])
    }
}
