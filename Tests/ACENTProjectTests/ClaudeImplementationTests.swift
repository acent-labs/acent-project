import XCTest
@testable import ACENTProjectCore

@MainActor
final class ClaudeImplementationTests: XCTestCase {
    private let started = Date(timeIntervalSince1970: 1_800_000_000)

    override func tearDown() {
        LanguageStore.shared.pin(.korean)
        super.tearDown()
    }

    func testStatusFollowsBranchReadyMergedAndClosedPulls() {
        XCTAssertEqual(
            ClaudeImplementation.status(pullState: nil, isDraft: nil, hasPull: false, hasBranch: false, hasSession: false),
            .awaitingStart)
        XCTAssertEqual(
            ClaudeImplementation.status(pullState: nil, isDraft: nil, hasPull: false, hasBranch: false, hasSession: true),
            .started)
        XCTAssertEqual(
            ClaudeImplementation.status(pullState: nil, isDraft: nil, hasPull: false, hasBranch: true, hasSession: true),
            .inProgress)
        XCTAssertEqual(
            ClaudeImplementation.status(pullState: "OPEN", isDraft: true, hasPull: true, hasBranch: true, hasSession: true),
            .inProgress)
        XCTAssertEqual(
            ClaudeImplementation.status(pullState: "OPEN", isDraft: false, hasPull: true, hasBranch: true, hasSession: true),
            .implemented)
        XCTAssertEqual(
            ClaudeImplementation.status(pullState: "MERGED", isDraft: false, hasPull: true, hasBranch: true, hasSession: true),
            .merged)
        XCTAssertEqual(
            ClaudeImplementation.status(pullState: "CLOSED", isDraft: false, hasPull: true, hasBranch: true, hasSession: true),
            .closedUnmerged)
    }

    func testMatchIgnoresOlderUnrelatedAndPrefixIssueNumbers() {
        let request = makeRequest()
        let older = pull(number: 10, created: started.addingTimeInterval(-3_600),
                         body: "Closes acent-labs/acent-project#179")
        let unrelated = pull(number: 11, created: started.addingTimeInterval(60),
                             body: "Unrelated cleanup")
        let mention = pull(number: 12, created: started.addingTimeInterval(90),
                           body: "See acent-labs/acent-project#179 and issues/179 for context")
        let longer = pull(number: 13, created: started.addingTimeInterval(120),
                          body: "Closes #1790 and https://github.com/acent-labs/acent-project/issues/1790")
        XCTAssertNil(ClaudeImplementation.match(request: request, pulls: [older, unrelated, mention, longer]))
    }

    func testMatchPrefersBranchThenMarkerThenExactClose() {
        let request = makeRequest()
        let later = pull(number: 21, created: started.addingTimeInterval(300),
                         body: "Closes #179")
        let earlier = pull(number: 20, created: started.addingTimeInterval(30),
                           body: "Closes acent-labs/acent-project#179")
        XCTAssertEqual(ClaudeImplementation.match(request: request, pulls: [later, earlier])?.number, 20)

        let marked = pull(number: 22, created: started.addingTimeInterval(-10_000),
                          body: "\(request.marker)")
        XCTAssertEqual(ClaudeImplementation.match(request: request, pulls: [later, earlier, marked])?.number, 22)

        let headed = pull(number: 23, created: started.addingTimeInterval(10),
                          body: "WIP", head: request.expectedBranch)
        XCTAssertEqual(ClaudeImplementation.match(request: request, pulls: [later, marked, headed])?.number, 23)
    }

    func testBoundPullKeepsTrackingEvenIfANewerPullAppears() {
        var request = makeRequest()
        request.pullNumber = 20
        let bound = pull(number: 20, created: started.addingTimeInterval(30),
                         body: "Closes #179", state: "OPEN")
        let newer = pull(number: 30, created: started.addingTimeInterval(900),
                         body: "Closes #179\n\(request.marker)")
        XCTAssertEqual(ClaudeImplementation.match(request: request, pulls: [newer, bound])?.number, 20)
        let applied = ClaudeImplementation.applying(
            ClaudeImplementationSnapshot(branchExists: true, branchName: request.expectedBranch, pulls: [bound]),
            to: request, checkedAt: started)
        XCTAssertEqual(applied.status, .implemented)
    }

    func testApplyingSnapshotWalksThroughTheFourStatuses() {
        var request = makeRequest()
        XCTAssertEqual(request.status, .awaitingStart)

        request = ClaudeImplementation.applying(
            ClaudeImplementationSnapshot(branchExists: true, branchName: request.expectedBranch, pulls: []),
            to: request)
        XCTAssertEqual(request.status, .inProgress)
        XCTAssertEqual(request.branchName, request.expectedBranch)

        request = ClaudeImplementation.applying(
            ClaudeImplementationSnapshot(
                branchExists: true, branchName: request.expectedBranch,
                pulls: [pull(number: 20, created: started, body: request.marker, head: request.expectedBranch)]),
            to: request)
        XCTAssertEqual(request.status, .implemented)

        request = ClaudeImplementation.applying(
            ClaudeImplementationSnapshot(
                branchExists: true, branchName: request.expectedBranch,
                pulls: [pull(number: 20, created: started, body: request.marker, state: "MERGED",
                             head: request.expectedBranch)]),
            to: request)
        XCTAssertEqual(request.status, .merged)
    }

    func testConfirmedSessionIsShownAsStartedUntilItsBranchAppears() {
        LanguageStore.shared.pin(.korean)
        var request = makeRequest()
        XCTAssertEqual(request.status.label, "시작 확인 전")

        request.launchUnconfirmed = true
        XCTAssertEqual(request.status, .awaitingStart)

        request.launchUnconfirmed = nil
        request.sessionURL = URL(string: "https://claude.ai/code/session_1")
        XCTAssertEqual(request.status.label, "세션 시작됨")
        XCTAssertEqual(request.status.detail, "Claude 클라우드 세션이 시작되었습니다. 요청 브랜치가 보이면 진행 중으로 바뀝니다.")
        XCTAssertTrue(ClaudeImplementation.shouldRefresh(request, now: started, force: false))

        LanguageStore.shared.pin(.english)
        XCTAssertEqual(request.status.label, "Session started")
        XCTAssertEqual(request.status.detail, "The Claude cloud session has started. Status changes to In Progress when the request branch appears.")

        request = ClaudeImplementation.applying(
            ClaudeImplementationSnapshot(branchExists: true, branchName: request.expectedBranch, pulls: []),
            to: request)
        XCTAssertEqual(request.status, .inProgress)
    }

    func testClosedUnmergedDoesNotLookLikeMerged() {
        LanguageStore.shared.pin(.korean)
        let request = ClaudeImplementation.applying(
            ClaudeImplementationSnapshot(
                branchExists: false, branchName: "unused",
                pulls: [pull(number: 20, created: started, body: "Closes #179", state: "CLOSED")]),
            to: makeRequest())
        XCTAssertEqual(request.status, .closedUnmerged)
        XCTAssertEqual(request.status.label, "PR 닫힘")
    }

    func testStoreKeepsAccountsSeparateAndSurvivesReload() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = makeRequest(login: "alice", issueID: "issue-a")
        let second = makeRequest(login: "bob", issueID: "issue-b")
        ClaudeImplementationStore.save(["issue-a": first], login: "alice", directory: directory)
        ClaudeImplementationStore.save(["issue-b": second], login: "bob", directory: directory)

        let alice = ClaudeImplementationStore.load(login: "alice", directory: directory)
        let bob = ClaudeImplementationStore.load(login: "bob", directory: directory)
        XCTAssertEqual(alice["issue-a"]?.id, first.id)
        XCTAssertNil(alice["issue-b"])
        XCTAssertEqual(bob["issue-b"]?.id, second.id)
        XCTAssertNil(bob["issue-a"])
    }

    func testRefreshThrottleAvoidsRepeatedGitHubReads() {
        var request = makeRequest()
        XCTAssertTrue(ClaudeImplementation.shouldRefresh(request, now: started, force: false))
        request.lastCheckedAt = started
        XCTAssertFalse(ClaudeImplementation.shouldRefresh(request, now: started.addingTimeInterval(5), force: false))
        XCTAssertTrue(ClaudeImplementation.shouldRefresh(request, now: started.addingTimeInterval(5), force: true))
        XCTAssertTrue(ClaudeImplementation.shouldRefresh(
            request, now: started.addingTimeInterval(ClaudeImplementation.refreshInterval), force: false))
        request.pullNumber = 20
        request.pullState = "MERGED"
        request.pullIsDraft = false
        XCTAssertFalse(ClaudeImplementation.shouldRefresh(request, now: started.addingTimeInterval(120), force: false))
    }

    func testCatalogHasClaudeStatusStrings() {
        XCTAssertEqual(L10n.english["시작 확인 전"], "Waiting to confirm start")
        XCTAssertEqual(L10n.english["구현 완료"], "Implementation complete")
        XCTAssertEqual(L10n.english["머지 완료"], "Merged")
        XCTAssertEqual(L10n.english["해당 PR 열기"], "Open this PR")
        XCTAssertEqual(L10n.english["해당 브랜치 열기"], "Open this branch")
        XCTAssertEqual(L10n.english["PR 닫힘"], "PR closed")
    }

    private func makeRequest(login: String = "alice", issueID: String = "issue-179") -> ClaudeImplementationRequest {
        ClaudeImplementationRequest(
            id: "req-179", login: login, issueID: issueID,
            repository: "acent-labs/acent-project", issueNumber: 179, startedAt: started)
    }

    private func pull(number: Int, created: Date, body: String, state: String = "OPEN",
                      head: String = "") -> ClaudeImplementationPull {
        ClaudeImplementationPull(
            id: "pr-\(number)", number: number, title: "PR \(number)",
            url: URL(string: "https://github.com/acent-labs/acent-project/pull/\(number)")!,
            state: state, isDraft: false, createdAt: created, body: body,
            repository: "acent-labs/acent-project", headRefName: head)
    }
}
