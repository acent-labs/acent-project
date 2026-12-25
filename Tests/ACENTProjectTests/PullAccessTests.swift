import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

private actor PullAccessServer {
    enum Mode {
        case normal, noCI, checks, missingNode, noPath, denied, mixed, unrelated, wrongTarget, comments, files, preflight
        case fallbackDenied, fallbackMismatch, forbiddenHTTP
        case reviewCommit, reviewOID, both, missingReviewNode, reviewMixed, reviewPreflight, secondRestriction
    }
    static let target = PullTarget(id: "fixture-388", repo: "acent-labs/acent-os", number: 388)
    private var mode: Mode
    private(set) var detailReads: [Bool] = []
    private(set) var reviewReads: [Bool] = []
    private(set) var writes = 0

    init(_ mode: Mode) { self.mode = mode }

    func restore() { mode = .normal }

    nonisolated var client: GitHubClient {
        GitHubClient(token: "") { try await self.respond($0) }
    }

    private func respond(_ request: URLRequest) throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        func reply(_ payload: Any, status: Int = 200) throws -> (Data, URLResponse) {
            let http = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
            return (try JSONSerialization.data(withJSONObject: payload), http)
        }
        if url.path == "/repos/acent-labs/acent-os/pulls/388/files" {
            XCTAssertEqual(request.httpMethod, "GET")
            if mode == .files { return try reply(["message": "Forbidden"], status: 403) }
            return try reply([["filename": "example.swift", "status": "modified", "additions": 1, "deletions": 0] as [String: Any]])
        }
        XCTAssertEqual(url.path, "/graphql")
        XCTAssertEqual(request.httpMethod, "POST")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
        let query = try XCTUnwrap(body["query"] as? String)
        let variables = try XCTUnwrap(body["variables"] as? [String: Any])
        let denied = "Resource not accessible by personal access token"
        func error(_ path: [String]) -> [String: Any] {
            ["type": "FORBIDDEN", "message": denied, "path": path]
        }
        if query == PullAPI.comments {
            if mode == .comments { return try reply(["data": ["node": NSNull()], "errors": [error(["node", "comments"])]]) }
            let comment = ["id": "c", "body": "모의 댓글", "createdAt": "2026-12-15T00:00:00Z",
                           "updatedAt": "2026-12-15T00:00:00Z", "viewerCanUpdate": false] as [String: Any]
            return try reply(["data": ["node": ["comments": ["nodes": [comment]]]]])
        }
        guard query == PullAPI.detail else {
            writes += 1
            throw URLError(.unsupportedURL)
        }
        XCTAssertEqual(variables["id"] as? String, Self.target.id)
        let checks = try XCTUnwrap(variables["withChecks"] as? Bool)
        let reviewCommit = try XCTUnwrap(variables["withReviewCommit"] as? Bool)
        detailReads.append(checks)
        reviewReads.append(reviewCommit)
        var node: [String: Any] = [
            "id": Self.target.id, "number": mode == .wrongTarget || (mode == .fallbackMismatch && !checks) ? 389 : 388,
            "title": "프로젝트 카드 조회 예시",
            "repository": ["nameWithOwner": Self.target.repo, "isArchived": false, "viewerPermission": "WRITE",
                           "mergeCommitAllowed": true, "squashMergeAllowed": true, "rebaseMergeAllowed": false] as [String: Any],
            "url": "https://example.org/pull/388", "state": "OPEN", "body": "모의 본문", "author": ["login":"demo"],
            "headRefName": "topic", "baseRefName": "main", "headRefOid": "head", "baseRefOid": "base",
            "isDraft": false, "locked": false, "viewerDidAuthor": false, "mergeable": "MERGEABLE",
            "mergeStateStatus": "CLEAN", "isInMergeQueue": false, "changedFiles": 1, "additions": 1,
            "deletions": 0, "comments": ["totalCount": 1]
        ]
        let ciError = error(["node", "statusCheckRollup"])
        var errors: [[String: Any]] = []
        if checks {
            switch mode {
            case .checks, .wrongTarget, .both: errors = [ciError]
            case .preflight where detailReads.count > 1: errors = [ciError]
            case .secondRestriction where !reviewCommit: errors = [ciError]
            case .missingNode: return try reply(["data": ["node": NSNull()], "errors": [ciError]])
            case .noPath, .fallbackDenied, .fallbackMismatch:
                return try reply(["errors": [["type": "FORBIDDEN", "message": denied]]])
            case .forbiddenHTTP: return try reply(["message": denied], status: 403)
            case .denied: return try reply(["data": ["node": NSNull()], "errors": [error(["node"])]])
            case .mixed: errors = [ciError, error(["node", "repository"])]
            case .unrelated: errors = [["message": "Unavailable", "type": "INTERNAL", "path": ["node", "statusCheckRollup"]]]
            case .noCI: break
            default: node["statusCheckRollup"] = ["state": "SUCCESS"]
            }
        } else if mode == .fallbackDenied {
            return try reply(["errors": [error(["node"])]])
        }
        if reviewCommit {
            let path = ["node", "viewerLatestReview", "commit"]
            switch mode {
            case .missingReviewNode, .secondRestriction: return try reply(["data": ["node": NSNull()], "errors": [error(path)]])
            case .reviewMixed: errors += [error(path), error(["node", "viewerLatestReview", "state"])]
            case .reviewOID: errors.append(error(path + ["oid"]))
            case .reviewCommit, .both: errors.append(error(path))
            case .reviewPreflight where detailReads.count > 1: errors.append(error(path))
            default: break
            }
        }
        if [.reviewCommit, .both, .reviewOID, .missingReviewNode, .reviewMixed, .reviewPreflight].contains(mode) {
            node["viewerLatestReview"] = ["id": "review", "state": "APPROVED", "commit": NSNull()] as [String: Any]
        }
        if mode == .reviewOID {
            node["viewerLatestReview"] = ["id": "review", "state": "APPROVED", "commit": ["oid": "head"]] as [String: Any]
        }
        return try reply(["data": ["node": node], "errors": errors])
    }
}

@MainActor
final class PullAccessTests: XCTestCase {
    func testReviewCommitDeniedRetainsBodyCommentsAndCI() async throws {
        let server = PullAccessServer(.reviewCommit)
        let desk = PullWorkspace(target: PullAccessServer.target, client: server.client)
        await desk.refresh()
        let pull = try XCTUnwrap(desk.detail)
        XCTAssertEqual(pull.target, PullAccessServer.target)
        XCTAssertEqual(pull.body, "모의 본문")
        XCTAssertEqual(desk.comments.map(\.body), ["모의 댓글"])
        XCTAssertEqual(pull.statusCheckRollup?.state, "SUCCESS")
        XCTAssertEqual(pull.viewerLatestReview?.state, "APPROVED")
        XCTAssertEqual(pull.checkRestriction, .reviewCommit)
        XCTAssertFalse(pull.approved)
        XCTAssertFalse(pull.canComment)
        XCTAssertNotNil(pull.approvalBlock)
        XCTAssertNotNil(pull.mergeBlock)
        let reads = await server.reviewReads
        XCTAssertEqual(reads, [true])
    }

    func testReviewAndCheckLimitationsAreIndependentAndBlockMutations() async throws {
        for mode in [PullAccessServer.Mode.reviewCommit, .reviewOID, .both, .missingReviewNode, .secondRestriction] {
            let server = PullAccessServer(mode)
            let desk = PullWorkspace(target: PullAccessServer.target, client: server.client)
            await desk.refresh()
            let pull = try XCTUnwrap(desk.detail)
            let both = mode == .both || mode == .secondRestriction
            XCTAssertEqual(pull.checkRestriction, both ? [.reviewCommit, .rollup] : .reviewCommit)
            XCTAssertEqual(pull.statusCheckRollup?.state, both ? nil : "SUCCESS")
            XCTAssertNil(pull.viewerLatestReview?.commit)
            XCTAssertFalse(pull.approved)
            XCTAssertEqual(desk.comments.count, 1)
            let reduced = mode == .missingReviewNode || mode == .secondRestriction
            let reviews = await server.reviewReads
            let checks = await server.detailReads
            XCTAssertEqual(reviews, reduced ? [true, false] : [true])
            XCTAssertEqual(checks, reduced ? [true, true] : [true])
            desk.draft = "모의 초안"
            for action in [PullAction.comment, .approve, .merge(.merge)] {
                await desk.submit(action, confirmed: pull)
            }
            let writes = await server.writes
            XCTAssertEqual(writes, 0)
            XCTAssertEqual(desk.draft, "모의 초안")
            await server.restore()
            await desk.refresh()
            XCTAssertNil(desk.detail?.checkRestriction)
            XCTAssertTrue(desk.detail?.canComment == true)
        }
    }

    func testOnlyRollupDeniedKeepsDetailsAndCommentsReadOnly() async throws {
        let server = PullAccessServer(.checks)
        let desk = PullWorkspace(target: PullAccessServer.target, client: server.client)
        await desk.refresh()
        let pull = try XCTUnwrap(desk.detail)
        XCTAssertEqual(pull.target, PullAccessServer.target)
        XCTAssertEqual(pull.body, "모의 본문")
        XCTAssertEqual(desk.comments.map(\.body), ["모의 댓글"])
        XCTAssertNil(pull.statusCheckRollup)
        XCTAssertEqual(pull.checkRestriction, .rollup)
        XCTAssertNotNil(pull.mergeBlock)
        XCTAssertNotNil(pull.approvalBlock)
        XCTAssertFalse(pull.canComment)
        let reads = await server.detailReads
        XCTAssertEqual(reads, [true])
    }

    func testReducedReadIsBoundedAndNeverEnablesWrites() async throws {
        for mode in [PullAccessServer.Mode.missingNode, .noPath] {
            let server = PullAccessServer(mode)
            let desk = PullWorkspace(target: PullAccessServer.target, client: server.client)
            await desk.refresh()
            let detail = try XCTUnwrap(desk.detail)
            XCTAssertEqual(detail.checkRestriction, mode == .noPath ? .unscoped : .rollup)
            XCTAssertNil(desk.problem)
            XCTAssertEqual(desk.comments.count, 1)
            desk.draft = "모의 초안"
            for action in [PullAction.comment, .approve, .merge(.merge)] {
                await desk.submit(action, confirmed: detail)
            }
            let reads = await server.detailReads
            let writes = await server.writes
            XCTAssertEqual(reads, [true, false])
            XCTAssertEqual(writes, 0)
            XCTAssertEqual(desk.draft, "모의 초안")
        }
    }

    func testNonCheckErrorsInvalidIdentityAndFailedFallbackRemainFailures() async {
        for mode in [PullAccessServer.Mode.denied, .mixed, .unrelated, .wrongTarget, .fallbackMismatch,
                     .fallbackDenied, .forbiddenHTTP, .reviewMixed] {
            let server = PullAccessServer(mode)
            let desk = PullWorkspace(target: PullAccessServer.target, client: server.client)
            await desk.refresh()
            XCTAssertNil(desk.detail)
            XCTAssertTrue(desk.needsRefresh)
            XCTAssertNotNil(desk.problem)
            let reads = await server.detailReads
            XCTAssertEqual(reads, mode == .fallbackMismatch || mode == .fallbackDenied ? [true, false] : [true])
        }
    }

    func testFilesRemainReadableAndFullRefreshClearsRestriction() async throws {
        let server = PullAccessServer(.checks)
        let desk = PullWorkspace(target: PullAccessServer.target, client: server.client)
        await desk.refresh()
        await desk.loadFiles()
        XCTAssertEqual(desk.files.map(\.filename), ["example.swift"])
        XCTAssertEqual(desk.detail?.checkRestriction, .rollup)
        await server.restore()
        await desk.refresh()
        let restored = try XCTUnwrap(desk.detail)
        XCTAssertNil(restored.checkRestriction)
        XCTAssertEqual(restored.statusCheckRollup?.state, "SUCCESS")
        XCTAssertNil(restored.mergeBlock)
        XCTAssertNil(restored.approvalBlock)
        XCTAssertTrue(restored.canComment)
    }

    func testPreflightRestrictionPreventsAllMutations() async throws {
        for mode in [PullAccessServer.Mode.preflight, .reviewPreflight] {
            for action in [PullAction.comment, .approve, .merge(.merge)] {
                let server = PullAccessServer(mode)
                let desk = PullWorkspace(target: PullAccessServer.target, client: server.client)
                await desk.refresh()
                desk.draft = "모의 초안"
                let full = try XCTUnwrap(desk.detail)
                await desk.submit(action, confirmed: full)
                let writes = await server.writes
                XCTAssertEqual(writes, 0)
                XCTAssertEqual(desk.detail?.checkRestriction, mode == .preflight ? .rollup : .reviewCommit)
                XCTAssertNotNil(desk.problem)
            }
        }
    }

    func testIndependentCommentAndFileErrorsKeepPRBody() async {
        for mode in [PullAccessServer.Mode.comments, .files] {
            let server = PullAccessServer(mode)
            let desk = PullWorkspace(target: PullAccessServer.target, client: server.client)
            await desk.refresh()
            if mode == .files { await desk.loadFiles() }
            XCTAssertEqual(desk.detail?.body, "모의 본문")
            XCTAssertNil(desk.detail?.checkRestriction)
            XCTAssertNotNil(desk.problem)
            XCTAssertEqual(desk.needsRefresh, mode == .comments)
            XCTAssertEqual(desk.comments.count, mode == .comments ? 0 : 1)
        }
    }

    func testNullRollupWithoutErrorsIsNotADenial() async throws {
        let server = PullAccessServer(.noCI)
        let desk = PullWorkspace(target: PullAccessServer.target, client: server.client)
        await desk.refresh()
        let detail = try XCTUnwrap(desk.detail)
        XCTAssertNil(detail.statusCheckRollup)
        XCTAssertNil(detail.checkRestriction)
        XCTAssertNil(desk.problem)
        XCTAssertNil(detail.mergeBlock)
    }
}
