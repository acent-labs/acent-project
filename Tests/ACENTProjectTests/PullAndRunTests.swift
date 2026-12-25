import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

private actor DeveloperServer {
    enum Mode {
        case normal, selfAuthored, conflict, protection, readOnly, pending, denied, delayed, newHead, newBase
        case movedAfterApproval, missingReceipt, uncertain, responseLost, running, newAttempt, differentRun
    }
    let mode: Mode
    let gate = XCTestExpectation(description: "Preflight started")
    let resume = AsyncStream<Void>.makeStream()
    private(set) var writes = 0
    private(set) var reads = 0
    private var text: String?
    private var reviewed = false
    private var merged = false
    private var details = 0

    init(_ mode: Mode = .normal) { self.mode = mode }

    nonisolated var client: GitHubClient {
        GitHubClient(token: "") { try await self.send($0) }
    }

    private func detail() -> [String: Any] {
        let headMoved = (mode == .newHead && details > 1) || (mode == .movedAfterApproval && reviewed)
        let repo: [String: Any] = [
            "nameWithOwner":"demo/acent-project", "isArchived":false, "viewerPermission":mode == .readOnly ? "READ" : "WRITE",
            "mergeCommitAllowed":true, "squashMergeAllowed":true, "rebaseMergeAllowed":false
        ]
        var data: [String: Any] = [
            "id":"pr-42", "repository":repo, "number":42, "title":"프로젝트 홈에서 관심 업무를 바로 확인하기",
            "url":"https://github.com/demo/acent-project/pull/42", "author":["login":"demo"], "state":merged ? "MERGED" : "OPEN",
            "body":"프로젝트별 진행률과 기한 초과 카드 수를 함께 표시합니다.\n\n숫자를 선택하면 해당 프로젝트의 카드 목록을 엽니다.",
            "headRefName":"feature/project-home", "baseRefName":"main", "headRefOid":headMoved ? "bbbb1234" : "a8731d9582",
            "baseRefOid":mode == .newBase && details > 1 ? "newBase" : "oldBase", "locked":false,
            "isDraft":false, "viewerDidAuthor":mode == .selfAuthored, "isInMergeQueue":false,
            "mergeable":mode == .conflict ? "CONFLICTING" : "MERGEABLE",
            "mergeStateStatus":mode == .protection ? "BLOCKED" : "CLEAN",
            "statusCheckRollup":["state":mode == .pending ? "PENDING" : "SUCCESS"],
            "changedFiles":2, "additions":34, "deletions":8, "comments":["totalCount":text == nil ? 0 : 1]
        ]
        if reviewed { data["viewerLatestReview"] = review() }
        return data
    }

    private func review() -> [String:Any] {
        ["id":"R1", "state":"APPROVED", "commit":["oid":"a8731d9582"]]
    }

    private func comment(_ message: String) -> [String:Any] {
        ["id":"C1", "body":message, "author":["login":"tester"], "createdAt":"2026-12-14T09:00:00Z",
         "updatedAt":"2026-12-14T09:00:00Z", "viewerCanUpdate":true]
    }

    nonisolated static func run(_ attempt: Int = 1, status: String = "completed", result: String? = "failure") -> RunNode {
        RunNode(id: 67, repository: .init(full_name:"demo/acent-project"), workflow_id: 12, run_number: 48,
                run_attempt: attempt, head_sha:"a8731d9582", name:"macOS", display_title:"프로젝트 홈 빌드",
                status:status, conclusion:result, head_branch:"feature/project-home", event:"pull_request",
                html_url:"https://github.com/demo/acent-project/actions/runs/67", updated_at:"2026-12-14T09:00:00Z")
    }

    private func pause() async {
        gate.fulfill()
        for await _ in resume.stream { break }
    }

    private func send(_ request: URLRequest) async throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        func response(_ body: Any, status: Int = 200, more: Bool = false) throws -> (Data, URLResponse) {
            let headers = more ? ["Link":"<https://api.github.com/?page=2>; rel=\"next\""] : [:]
            let http = try XCTUnwrap(HTTPURLResponse(url:url, statusCode:status, httpVersion:nil, headerFields:headers))
            return (try JSONSerialization.data(withJSONObject:body), http)
        }
        if url.path == "/user" { return try response(["login":"tester"]) }
        if url.path == "/user/repos" { return try response([]) }
        if url.path == "/repos/demo/acent-project/actions/runs/67" {
            XCTAssertEqual(request.httpMethod, "GET")
            reads += 1
            if mode == .delayed && reads == 1 { await pause() }
            let advanced = mode == .newAttempt || (writes > 0 && mode != .uncertain)
            let running = mode == .running || (advanced && reads < 3)
            var row: [String:Any] = [
                "id":mode == .differentRun ? 99 : 67, "name":"macOS", "repository":["full_name":"demo/acent-project"],
                "workflow_id":12, "run_number":48, "run_attempt":advanced ? 2 : 1, "head_sha":"a8731d9582",
                "status":running ? "in_progress" : "completed", "html_url":"https://example.org"
            ]
            if !running { row["conclusion"] = advanced ? "success" : "failure" }
            return try response(row)
        }
        if url.path == "/repos/demo/acent-project/actions/runs/67/rerun-failed-jobs" {
            XCTAssertEqual(request.httpMethod, "POST")
            writes += 1
            if mode == .denied { return try response(["message":"Forbidden"], status:403) }
            if mode == .responseLost || mode == .uncertain { throw URLError(.timedOut) }
            return try response([String:String](), status:201)
        }
        if url.path == "/repos/demo/acent-project/pulls/42/files" {
            let first = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "page" }?.value == "1"
            let file: [String:Any] = ["filename":first ? "Home.swift" : "HomeTests.swift", "status":"modified",
                "additions":17, "deletions":4, "patch":"@@ -1 +1 @@\n-let count = 0\n+let count = items.count"]
            return try response([file], more:first)
        }
        XCTAssertEqual(url.path, "/graphql")
        let payload = try JSONSerialization.jsonObject(with:XCTUnwrap(request.httpBody)) as? [String:Any]
        let variables = try XCTUnwrap(payload?["variables"] as? [String:Any])
        let input = variables["input"] as? [String:Any] ?? [:]
        let query = try XCTUnwrap(payload?["query"] as? String)
        if !input.isEmpty {
            writes += 1
            if mode == .denied { return try response(["errors":[["message":"Forbidden"]]]) }
        }
        let data: [String:Any]
        switch query {
        case Q.viewer:
            data = ["viewer":["id":"tester","login":"tester","organizations":["nodes":[]]] as [String:Any]]
        case Q.projects:
            data = ["viewer":["projectsV2":["nodes":[]],"organizations":["nodes":[]]]]
        case Q.viewerRepos:
            let repo: [String:Any] = [
                "id":"repo","name":"acent-project","nameWithOwner":"demo/acent-project","owner":["login":"demo"],
                "url":"https://example.org","isPrivate":true,"isArchived":false,"isFork":false,"stargazerCount":0,
                "issues":["totalCount":0],"pullRequests":["totalCount":1],"repositoryTopics":["nodes":[]]
            ]
            data = ["viewer":["repositories":["nodes":[repo]]]]
        case Q.dashboard, Q.repoWork:
            let work: [String:Any] = ["id":"pr-42","kind":"PullRequest","title":"프로젝트 홈에서 관심 업무를 바로 확인하기",
                "number":42,"repository":["nameWithOwner":"demo/acent-project"],"author":["login":"demo"],"state":"OPEN"]
            let list: [String:Any] = ["nodes":merged ? [] : [work], "issueCount":merged ? 0 : 1,"totalCount":merged ? 0 : 1]
            let empty: [String:Any] = ["nodes":[],"issueCount":0,"totalCount":0]
            if query == Q.repoWork { data = ["repository":["pullRequests":list,"issues":empty]] }
            else { data = ["review":list, "mine":empty, "assigned":empty] }
        case PullAPI.detail:
            details += 1
            if mode == .delayed && details == 2 { await pause() }
            data = ["node":detail()]
        case PullAPI.comments:
            let nodes = text.map { [comment($0)] } ?? []
            let thread: [String:Any] = ["nodes":nodes, "pageInfo":["hasNextPage":false]]
            data = ["node":["comments":thread]]
        case IssueAPI.addComment:
            XCTAssertEqual(input["subjectId"] as? String, "pr-42")
            let body = try XCTUnwrap(input["body"] as? String)
            text = body
            data = ["result":["commentEdge":["node":comment(body)]]]
        case PullAPI.approve:
            XCTAssertEqual(input["pullRequestId"] as? String, "pr-42")
            XCTAssertEqual(input["commitOID"] as? String, "a8731d9582")
            XCTAssertEqual(input["event"] as? String, "APPROVE")
            reviewed = mode != .missingReceipt
            data = ["addPullRequestReview":["pullRequestReview":review()]]
        case PullAPI.merge:
            XCTAssertEqual(input["pullRequestId"] as? String, "pr-42")
            XCTAssertEqual(input["expectedHeadOid"] as? String, "a8731d9582")
            XCTAssertEqual(input["mergeMethod"] as? String, "SQUASH")
            merged = mode != .missingReceipt
            if mode == .responseLost { throw URLError(.networkConnectionLost) }
            data = ["mergePullRequest":["pullRequest":["id":"pr-42","merged":true] as [String:Any]]]
        default: throw URLError(.unsupportedURL)
        }
        return try response(["data":data])
    }
}

@MainActor
final class PullAndRunTests: XCTestCase {
    private let target = PullTarget(id:"pr-42", repo:"demo/acent-project", number:42)

    private func setup(_ mode: DeveloperServer.Mode) async throws -> (DeveloperServer, PullWorkspace, PullDetail) {
        let server = DeveloperServer(mode)
        let desk = PullWorkspace(target:target, client:server.client)
        await desk.refresh()
        return (server, desk, try XCTUnwrap(desk.detail))
    }

    func testCommentsAndFilesAreScopedToOnePull() async throws {
        let (server, desk, pull) = try await setup(.normal)
        await desk.loadFiles()
        await desk.loadFiles()
        XCTAssertEqual(desk.files.map(\.filename), ["Home.swift", "HomeTests.swift"])
        XCTAssertNil(desk.nextPage)
        desk.draft = " \n "
        await desk.submit(.comment, confirmed:pull)
        desk.draft = "변경 내용을 확인했습니다."
        await desk.submit(.comment, confirmed:pull)
        XCTAssertEqual(desk.comments.map(\.body), ["변경 내용을 확인했습니다."])
        XCTAssertTrue(desk.draft.isEmpty)
        XCTAssertNotNil(desk.notice)
        let wrong = PullWorkspace(target:.init(id:"pr-42",repo:"demo/other",number:42),client:server.client)
        await wrong.refresh()
        XCTAssertNil(wrong.detail)
        let count = await server.writes
        XCTAssertEqual(count, 1)
    }

    func testUnsuccessfulCommentKeepsDraftAndBlocksBlindRetry() async throws {
        let (server, desk, pull) = try await setup(.denied)
        desk.draft = "보존"
        await desk.submit(.comment, confirmed:pull)
        await desk.submit(.comment, confirmed:pull)
        XCTAssertEqual(desk.draft, "보존")
        XCTAssertNotNil(desk.problem)
        let count = await server.writes
        XCTAssertEqual(count, 1)
    }

    func testApprovalAndMergeRequireExactCurrentRevision() async throws {
        for mode in [DeveloperServer.Mode.newHead, .newBase] {
            for action in [PullAction.approve, .merge(.squash)] {
                let (server, desk, pull) = try await setup(mode)
                await desk.submit(action, confirmed:pull)
                XCTAssertTrue(desk.needsRefresh)
                XCTAssertNotNil(desk.problem)
                let count = await server.writes
                XCTAssertEqual(count, 0)
            }
        }
        let (_, changed, _) = try await setup(.newHead)
        await changed.loadFiles()
        XCTAssertTrue(changed.files.isEmpty)
        XCTAssertTrue(changed.needsRefresh)
    }

    func testSuccessfulApprovalAndMergeAreReadBack() async throws {
        let (server, desk, pull) = try await setup(.normal)
        await desk.submit(.approve, confirmed:pull)
        XCTAssertTrue(desk.detail?.approved == true)
        await desk.submit(.approve, confirmed:pull)
        XCTAssertEqual(desk.detail?.methods, [.merge, .squash])
        await desk.submit(.merge(.rebase), confirmed:pull)
        await desk.submit(.merge(.squash), confirmed:pull)
        XCTAssertEqual(desk.detail?.state,"MERGED")
        XCTAssertNotNil(desk.notice)
        await desk.submit(.merge(.squash), confirmed:pull)
        let count = await server.writes
        XCTAssertEqual(count, 2)
    }

    func testMergeRefreshesRepositoryCountAndPRList() async throws {
        let server = DeveloperServer()
        let store = AppStore(snapshotURL: URL(fileURLWithPath: "/dev/null"))
        await store.connect { _ in (server.client, "Test") }
        XCTAssertEqual(store.repos?.first?.openPRs, 1)
        let work = try await store.loadRepoWork(target.repo)
        store.openPull(try XCTUnwrap(work.prs.first), repository: target.repo)
        let desk = try XCTUnwrap(store.pull)
        await desk.refresh()
        await desk.submit(.merge(.squash), confirmed: try XCTUnwrap(desk.detail))
        XCTAssertEqual(store.pullRevision, 1)
        let after = try await store.loadRepoWork(target.repo)
        XCTAssertEqual(after.prTotal, 0)
        XCTAssertTrue(after.prs.isEmpty)
        XCTAssertEqual(store.repos?.first?.openPRs, 0)
    }

    func testBlockedActions() async throws {
        for mode in [DeveloperServer.Mode.selfAuthored, .conflict, .protection, .readOnly, .pending] {
            let (server, desk, pull) = try await setup(mode)
            await desk.submit(mode == .selfAuthored ? .approve : .merge(.squash), confirmed:pull)
            XCTAssertNotNil(desk.problem)
            let count = await server.writes
            XCTAssertEqual(count, 0)
        }
        for action in [PullAction.approve, .merge(.squash)] {
            for mode in [DeveloperServer.Mode.denied, .missingReceipt] {
                let (_, desk, pull) = try await setup(mode)
                await desk.submit(action, confirmed:pull)
                XCTAssertNil(desk.notice)
                XCTAssertNotNil(desk.problem)
            }
        }
    }

    func testNewCommitDuringApprovalAndLostMergeResponse() async throws {
        let (_, desk, pull) = try await setup(.movedAfterApproval)
        await desk.submit(.approve, confirmed:pull)
        XCTAssertNotNil(desk.problem)
        XCTAssertNil(desk.notice)
        let (_, second, before) = try await setup(.responseLost)
        await second.submit(.merge(.squash), confirmed:before)
        XCTAssertNotNil(second.notice)
        XCTAssertEqual(second.detail?.state,"MERGED")
    }

    func testPreflightDuplicateAndAccountSwitch() async throws {
        for invalidate in [false,true] {
            let (server, desk, pull) = try await setup(.delayed)
            desk.draft = "저장"
            let task = Task { await desk.submit(.comment, confirmed:pull) }
            await fulfillment(of:[server.gate], timeout:5)
            await desk.submit(.comment, confirmed:pull)
            if invalidate { desk.invalidate() }
            server.resume.continuation.yield()
            await task.value
            let count = await server.writes
            XCTAssertEqual(count, invalidate ? 0 : 1)
            if invalidate { XCTAssertNil(desk.detail) }
        }
    }

    func testRetryVerifiesRunIdentityAndStatus() async {
        let run = DeveloperServer.run()
        for mode in [DeveloperServer.Mode.running, .newAttempt, .differentRun] {
            let server = DeveloperServer(mode)
            let actions = WorkflowActions(client:server.client)
            XCTAssertFalse(actions.canRetry(run,repo:"demo/other"))
            XCTAssertFalse(actions.canRetry(DeveloperServer.run(status:"in_progress",result:nil),repo:target.repo))
            XCTAssertFalse(actions.canRetry(DeveloperServer.run(result:"success"),repo:target.repo))
            await actions.retry(run,repo:target.repo,pollDelay:.zero)
            let count = await server.writes
            XCTAssertEqual(count, 0)
            if mode == .running { XCTAssertFalse(actions.canRetry(run,repo:target.repo)) }
        }
    }

    func testRetryPermissionAndResponseLoss() async {
        let run = DeveloperServer.run()
        for mode in [DeveloperServer.Mode.normal, .denied, .responseLost, .uncertain] {
            let server = DeveloperServer(mode)
            let actions = WorkflowActions(client:server.client)
            await actions.retry(run,repo:target.repo,pollDelay:.zero)
            if mode == .denied {
                XCTAssertNotNil(actions.errors[run.id])
                XCTAssertNil(actions.messages[run.id])
            } else {
                await actions.retry(run,repo:target.repo,pollDelay:.zero)
                if mode == .uncertain {
                    XCTAssertFalse(actions.canRetry(run,repo:target.repo))
                    XCTAssertNotNil(actions.errors[run.id])
                } else {
                    XCTAssertEqual(actions.current(run).run_attempt, 2)
                    XCTAssertEqual(actions.current(run).status, "in_progress")
                    await actions.refresh(actions.current(run), repo:target.repo)
                    XCTAssertEqual(actions.current(run).conclusion, "success")
                }
            }
            let count = await server.writes
            XCTAssertEqual(count, 1)
        }
    }

    func testRetryDuringSessionChangeOrDuplicateClick() async {
        let run = DeveloperServer.run()
        for invalidate in [false,true] {
            let server = DeveloperServer(.delayed)
            let actions = WorkflowActions(client:server.client)
            let task = Task { await actions.retry(run,repo:target.repo,pollDelay:.zero) }
            await fulfillment(of:[server.gate], timeout:5)
            if invalidate { actions.invalidate() }
            else { await actions.retry(run,repo:target.repo,pollDelay:.zero) }
            server.resume.continuation.yield()
            await task.value
            let count = await server.writes
            XCTAssertEqual(count, invalidate ? 0 : 1)
        }
    }

    func testNewerRunFromListSupersedesOldPreflight() async {
        let server = DeveloperServer(.delayed)
        let actions = WorkflowActions(client: server.client)
        let run = DeveloperServer.run()
        let task = Task { await actions.retry(run, repo: target.repo, pollDelay: .zero) }
        await fulfillment(of: [server.gate], timeout: 5)
        actions.reconcile(DeveloperServer.run(2, status: "in_progress", result: nil))
        server.resume.continuation.yield()
        await task.value
        let count = await server.writes
        XCTAssertEqual(count, 0)
        XCTAssertEqual(actions.current(run).run_attempt, 2)
    }
}
