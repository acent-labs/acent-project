import XCTest
@testable import ACENTProjectCore

@MainActor
final class ClaudeImplementationTests: XCTestCase {
    private let started = Date(timeIntervalSince1970: 1_800_000_000)

    override func tearDown() {
        LanguageStore.shared.pin(.korean)
        super.tearDown()
    }

    func testStatusFollowsDraftReadyMergedAndClosedPulls() {
        XCTAssertEqual(ClaudeImplementation.status(pullState: nil, isDraft: nil, hasPull: false), .awaitingStart)
        XCTAssertEqual(ClaudeImplementation.status(pullState: "OPEN", isDraft: true, hasPull: true), .inProgress)
        XCTAssertEqual(ClaudeImplementation.status(pullState: "OPEN", isDraft: false, hasPull: true), .implemented)
        XCTAssertEqual(ClaudeImplementation.status(pullState: "MERGED", isDraft: false, hasPull: true), .merged)
        XCTAssertEqual(ClaudeImplementation.status(pullState: "CLOSED", isDraft: true, hasPull: true), .closedUnmerged)
    }

    func testMatchIgnoresOlderAndUnrelatedPulls() {
        let request = makeRequest()
        let older = pull(number: 10, created: started.addingTimeInterval(-3_600),
                         body: "Closes acent-labs/acent-project#179", draft: false)
        let unrelated = pull(number: 11, created: started.addingTimeInterval(60),
                             body: "Unrelated cleanup", draft: true)
        let otherIssue = pull(number: 12, created: started.addingTimeInterval(90),
                              body: "Closes acent-labs/acent-project#12", draft: true)
        XCTAssertNil(ClaudeImplementation.match(request: request, pulls: [older, unrelated, otherIssue]))
    }

    func testMatchPrefersMarkerThenEarliestLinkedDraft() {
        let request = makeRequest()
        let later = pull(number: 21, created: started.addingTimeInterval(300),
                         body: "Closes acent-labs/acent-project#179", draft: true)
        let earlier = pull(number: 20, created: started.addingTimeInterval(30),
                           body: "Closes acent-labs/acent-project#179", draft: true)
        XCTAssertEqual(ClaudeImplementation.match(request: request, pulls: [later, earlier])?.number, 20)

        let marked = pull(number: 22, created: started.addingTimeInterval(-10_000),
                          body: "Closes acent-labs/acent-project#179\n\(request.marker)", draft: true)
        XCTAssertEqual(ClaudeImplementation.match(request: request, pulls: [later, earlier, marked])?.number, 22)
    }

    func testBoundPullKeepsTrackingEvenIfANewerPullAppears() {
        var request = makeRequest()
        request.pullNumber = 20
        let bound = pull(number: 20, created: started.addingTimeInterval(30),
                         body: "Closes acent-labs/acent-project#179", draft: false, state: "OPEN")
        let newer = pull(number: 30, created: started.addingTimeInterval(900),
                         body: "Closes acent-labs/acent-project#179\n\(request.marker)", draft: true)
        XCTAssertEqual(ClaudeImplementation.match(request: request, pulls: [newer, bound])?.number, 20)
        let applied = ClaudeImplementation.applying(bound, to: request, checkedAt: started)
        XCTAssertEqual(applied.status, .implemented)
    }

    func testApplyingPullWalksThroughTheFourStatuses() {
        var request = makeRequest()
        XCTAssertEqual(request.status, .awaitingStart)

        request = ClaudeImplementation.applying(
            pull(number: 20, created: started, body: request.marker, draft: true), to: request)
        XCTAssertEqual(request.status, .inProgress)

        request = ClaudeImplementation.applying(
            pull(number: 20, created: started, body: request.marker, draft: false), to: request)
        XCTAssertEqual(request.status, .implemented)

        request = ClaudeImplementation.applying(
            pull(number: 20, created: started, body: request.marker, draft: false, state: "MERGED"), to: request)
        XCTAssertEqual(request.status, .merged)
    }

    func testClosedUnmergedDoesNotLookLikeMerged() {
        LanguageStore.shared.pin(.korean)
        let request = ClaudeImplementation.applying(
            pull(number: 20, created: started, body: "Closes acent-labs/acent-project#179",
                 draft: false, state: "CLOSED"),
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
        XCTAssertEqual(L10n.english["PR 닫힘"], "PR closed")
    }

    private func makeRequest(login: String = "alice", issueID: String = "issue-179") -> ClaudeImplementationRequest {
        ClaudeImplementationRequest(
            id: "req-179", login: login, issueID: issueID,
            repository: "acent-labs/acent-project", issueNumber: 179, startedAt: started)
    }

    private func pull(number: Int, created: Date, body: String, draft: Bool, state: String = "OPEN") -> ClaudeImplementationPull {
        ClaudeImplementationPull(
            id: "pr-\(number)", number: number, title: "PR \(number)",
            url: URL(string: "https://github.com/acent-labs/acent-project/pull/\(number)")!,
            state: state, isDraft: draft, createdAt: created, body: body,
            repository: "acent-labs/acent-project")
    }
}
