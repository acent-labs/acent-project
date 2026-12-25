import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class LinkedPullParsingTests: XCTestCase {
    private func pull(_ id: String, number: Int, state: String = "OPEN", draft: Bool = false,
                      ci: String? = "SUCCESS", review: String? = "APPROVED") -> LinkedPull {
        LinkedPull(
            id: id, number: number, title: "PR \(number)",
            url: URL(string: "https://github.com/demo/app/pull/\(number)")!,
            state: state, isDraft: draft, reviewDecision: review,
            statusCheckRollup: ci.map { RollupNode(state: $0) },
            repository: .init(nameWithOwner: "demo/app"))
    }

    func testMergePrefersClosingPullsAndDropsDisconnectedMentions() {
        let closing = pull("close-1", number: 10, state: "MERGED")
        let mentioned = pull("mention-2", number: 12)
        let linked = pull("link-3", number: 11, draft: true)
        let stale = pull("gone-4", number: 9, state: "CLOSED")
        let merged = LinkedPulls.merge(
            closing: [closing],
            events: [
                .referenced(mentioned),
                .connected(linked),
                .referenced(stale),
                .disconnected("gone-4"),
                .referenced(closing)
            ])
        XCTAssertEqual(merged.map(\.id), ["mention-2", "link-3", "close-1"])
        XCTAssertEqual(merged.map(\.number), [12, 11, 10])
    }

    func testDisconnectedClosingPullStaysVisible() {
        let closing = pull("close-1", number: 4, state: "CLOSED")
        let merged = LinkedPulls.merge(closing: [closing], events: [.disconnected("close-1")])
        XCTAssertEqual(merged.map(\.id), ["close-1"])
    }

    func testTimelineDecodingKeepsPullRequestsAndIgnoresIssues() throws {
        let json = """
        {"nodes":[
          {"__typename":"CrossReferencedEvent","source":{"id":"pr-7","number":7,"title":"Fix login",
            "url":"https://github.com/demo/app/pull/7","state":"OPEN","isDraft":false,
            "reviewDecision":"REVIEW_REQUIRED","statusCheckRollup":{"state":"FAILURE"},
            "repository":{"nameWithOwner":"demo/app"}}},
          {"__typename":"CrossReferencedEvent","source":{"id":"issue-3"}},
          {"__typename":"ConnectedEvent","subject":{"id":"pr-8","number":8,"title":"Docs",
            "url":"https://github.com/demo/app/pull/8","state":"OPEN","isDraft":true,
            "repository":{"nameWithOwner":"demo/app"}}},
          {"__typename":"DisconnectedEvent","subject":{"id":"pr-8"}},
          {"__typename":"IssueComment"}
        ]}
        """
        struct Page: Decodable { let nodes: [LinkedPullTimelineNode] }
        let page = try JSONDecoder().decode(Page.self, from: Data(json.utf8))
        let events = page.nodes.compactMap(\.event)
        XCTAssertEqual(events.count, 3)
        guard case .referenced(let first) = events[0] else { return XCTFail("expected mention") }
        XCTAssertEqual(first.number, 7)
        XCTAssertEqual(first.ci, "FAILURE")
        XCTAssertEqual(first.reviewDecision, "REVIEW_REQUIRED")
        XCTAssertEqual(first.stateLabel, "열림")
        guard case .connected(let draft) = events[1] else { return XCTFail("expected connection") }
        XCTAssertTrue(draft.isDraft)
        XCTAssertEqual(draft.stateLabel, "초안")
        XCTAssertEqual(events[2], .disconnected("pr-8"))
        XCTAssertTrue(LinkedPulls.merge(closing: [], events: events).map(\.id) == ["pr-7"])
    }

    func testClosingConnectionDecodingIncludesMergedStateAndChecks() throws {
        let json = """
        {"id":"pr-21","number":21,"title":"Ship it","url":"https://github.com/demo/app/pull/21",
         "state":"MERGED","isDraft":false,"reviewDecision":"APPROVED",
         "statusCheckRollup":{"state":"SUCCESS"},"repository":{"nameWithOwner":"demo/app"}}
        """
        let pull = try JSONDecoder().decode(LinkedPull.self, from: Data(json.utf8))
        XCTAssertEqual(pull.reference, "demo/app#21")
        XCTAssertEqual(pull.target, PullTarget(id: "pr-21", repo: "demo/app", number: 21))
        XCTAssertEqual(pull.stateLabel, "병합됨")
        XCTAssertEqual(pull.ci, "SUCCESS")
        XCTAssertEqual(pull.reviewDecision, "APPROVED")
    }
}

private actor LinkedPullServer {
    enum Mode { case normal, checksDenied, closingDenied, bothDenied, issueOnly }
    let mode: Mode
    private(set) var closingReads: [Bool] = []
    private(set) var timelineReads: [Bool] = []

    init(_ mode: Mode = .normal) { self.mode = mode }

    nonisolated var client: GitHubClient {
        GitHubClient(token: "") { try await self.respond($0) }
    }

    private func issue() -> [String: Any] {
        [
            "id": "issue-1", "repository": ["id": "repo", "nameWithOwner": "demo/app", "isArchived": false],
            "number": 5, "title": "Linked issue", "body": "Body",
            "url": "https://github.com/demo/app/issues/5", "state": "OPEN",
            "updatedAt": "2026-12-14T08:00:00Z", "author": ["login": "tester"],
            "labels": ["nodes": []], "assignees": ["nodes": []],
            "comments": ["totalCount": 0], "locked": false,
            "viewerCanUpdate": true, "viewerCanAssign": true, "viewerCanLabel": true,
            "viewerCanSetMilestone": true, "viewerCanClose": true, "viewerCanReopen": true
        ]
    }

    private func pull(_ id: String, number: Int, checks: Bool) -> [String: Any] {
        var row: [String: Any] = [
            "id": id, "number": number, "title": "PR \(number)",
            "url": "https://github.com/demo/app/pull/\(number)",
            "state": number == 10 ? "MERGED" : "OPEN", "isDraft": false,
            "reviewDecision": "APPROVED",
            "repository": ["nameWithOwner": "demo/app"]
        ]
        if checks { row["statusCheckRollup"] = ["state": number == 10 ? "SUCCESS" : "PENDING"] }
        return row
    }

    private func respond(_ request: URLRequest) throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        let http = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil))
        func reply(_ payload: Any) throws -> (Data, URLResponse) {
            (try JSONSerialization.data(withJSONObject: payload), http)
        }
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        let query = try XCTUnwrap(body["query"] as? String)
        let variables = try XCTUnwrap(body["variables"] as? [String: Any])
        XCTAssertEqual(variables["id"] as? String, "issue-1")
        if query == IssueAPI.detail {
            return try reply(["data": ["node": issue()]])
        }
        let checks = variables["withChecks"] as? Bool ?? true
        if query == LinkedPullAPI.closing {
            closingReads.append(checks)
            if mode == .closingDenied || mode == .bothDenied {
                return try reply(["errors": [["message": " closing unavailable"]]])
            }
            if mode == .checksDenied && checks {
                return try reply([
                    "data": ["node": ["closedByPullRequestsReferences": ["nodes": [pull("pr-10", number: 10, checks: false)],
                                                                      "pageInfo": ["hasNextPage": false]]]],
                    "errors": [["type": "FORBIDDEN", "message": "Resource not accessible by personal access token",
                                "path": ["node", "closedByPullRequestsReferences", "nodes", 0, "statusCheckRollup"]]]
                ] as [String: Any])
            }
            let nodes = mode == .issueOnly ? [] : [pull("pr-10", number: 10, checks: checks)]
            return try reply(["data": ["node": ["closedByPullRequestsReferences": ["nodes": nodes, "pageInfo": ["hasNextPage": false]]]]])
        }
        if query == LinkedPullAPI.timeline {
            timelineReads.append(checks)
            if mode == .bothDenied {
                return try reply(["errors": [["message": "timeline unavailable"]]])
            }
            let mention: [String: Any] = [
                "__typename": "CrossReferencedEvent",
                "source": pull("pr-12", number: 12, checks: checks)
            ]
            let nodes = mode == .issueOnly ? [] : [mention]
            return try reply(["data": ["node": ["timelineItems": ["nodes": nodes, "pageInfo": ["hasNextPage": false]]]]])
        }
        throw URLError(.unsupportedURL)
    }
}

@MainActor
final class LinkedPullClientTests: XCTestCase {
    func testClientMergesClosingAndMentionedPulls() async throws {
        let server = LinkedPullServer()
        let pulls = try await server.client.linkedPulls("issue-1")
        XCTAssertEqual(pulls.map(\.id), ["pr-12", "pr-10"])
        XCTAssertEqual(pulls.map(\.ci), ["PENDING", "SUCCESS"])
        XCTAssertEqual(pulls.first?.reviewDecision, "APPROVED")
    }

    func testDeniedChecksRetryWithoutRollupAndKeepPulls() async throws {
        let server = LinkedPullServer(.checksDenied)
        let pulls = try await server.client.linkedPulls("issue-1")
        XCTAssertEqual(Set(pulls.map(\.id)), ["pr-10", "pr-12"])
        XCTAssertNil(pulls.first { $0.id == "pr-10" }?.ci)
        let closing = await server.closingReads
        XCTAssertEqual(closing, [true, false])
    }

    func testClosingFailureStillReturnsTimelinePulls() async throws {
        let pulls = try await LinkedPullServer(.closingDenied).client.linkedPulls("issue-1")
        XCTAssertEqual(pulls.map(\.id), ["pr-12"])
    }

    func testBothSourcesFailingThrows() async {
        do {
            _ = try await LinkedPullServer(.bothDenied).client.linkedPulls("issue-1")
            XCTFail("expected failure")
        } catch {
            XCTAssertFalse(error.localizedDescription.isEmpty)
        }
    }
}

@MainActor
final class LinkedPullNavigationTests: XCTestCase {
    func testIssueDetailKeepsIssueWhenLinkedPullLoadFails() async throws {
        let desk = IssueWorkspace(client: LinkedPullServer(.bothDenied).client, login: "tester")
        await desk.show("issue-1")
        XCTAssertEqual(desk.selected?.id, "issue-1")
        XCTAssertNil(desk.detailErrors["issue-1"])
        XCTAssertEqual(desk.linkedPulls["issue-1"] ?? [], [])
        XCTAssertNotNil(desk.linkedPullErrors["issue-1"])
    }

    func testOpeningLinkedPullKeepsIssueContextUntilClosed() async throws {
        let desk = IssueWorkspace(client: LinkedPullServer().client, login: "tester")
        await desk.show("issue-1")
        XCTAssertEqual(desk.linkedPulls["issue-1"]?.map(\.number), [12, 10])
        let pull = try XCTUnwrap(desk.linkedPulls["issue-1"]?.first)
        desk.openLinkedPull(pull)
        XCTAssertEqual(desk.openedLinkedPull?.target, pull.target)
        XCTAssertEqual(desk.selectedID, "issue-1")
        desk.closeLinkedPull()
        XCTAssertNil(desk.openedLinkedPull)
        XCTAssertEqual(desk.selectedID, "issue-1")
        XCTAssertEqual(desk.selected?.title, "Linked issue")
    }

    func testUnknownPullAndIssueSwitchClearLinkedDetail() async throws {
        let desk = IssueWorkspace(client: LinkedPullServer().client, login: "tester")
        await desk.show("issue-1")
        let stranger = LinkedPull(
            id: "other", number: 99, title: "Other",
            url: URL(string: "https://github.com/demo/app/pull/99")!,
            state: "OPEN", isDraft: false, reviewDecision: nil, statusCheckRollup: nil,
            repository: .init(nameWithOwner: "demo/app"))
        desk.openLinkedPull(stranger)
        XCTAssertNil(desk.openedLinkedPull)
        let pull = try XCTUnwrap(desk.linkedPulls["issue-1"]?.first)
        desk.openLinkedPull(pull)
        XCTAssertNotNil(desk.openedLinkedPull)
        desk.closeDetail()
        XCTAssertNil(desk.openedLinkedPull)
        XCTAssertNil(desk.selectedID)
    }
}
