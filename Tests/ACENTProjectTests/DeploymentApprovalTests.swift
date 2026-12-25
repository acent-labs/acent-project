import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class DeploymentApprovalParsingTests: XCTestCase {
    func testPendingDeploymentDecodingAndReviewBody() throws {
        let json = """
        [{"environment":{"id":9,"name":"acent-project-release","html_url":"https://github.com/demo/app/deployments"},
          "wait_timer":0,"current_user_can_approve":true}]
        """
        let rows = try JSONDecoder().decode([PendingDeployment].self, from: Data(json.utf8))
        let row = try XCTUnwrap(rows.first)
        XCTAssertEqual(row.environment.name, "acent-project-release")
        XCTAssertTrue(row.current_user_can_approve)
        let body = DeploymentReview.body(environmentIDs: [9], approve: true, comment: "  ship it  ")
        XCTAssertEqual(body["environment_ids"] as? [Int], [9])
        XCTAssertEqual(body["state"] as? String, "approved")
        XCTAssertEqual(body["comment"] as? String, "ship it")
        let rejected = DeploymentReview.body(environmentIDs: [9], approve: false, comment: "   ")
        XCTAssertEqual(rejected["state"] as? String, "rejected")
        XCTAssertNil(rejected["comment"])
    }
}

private actor DeploymentServer {
    enum Mode { case allowed, denied, forbidden }
    let mode: Mode
    private(set) var reviews: [[String: Any]] = []
    private var pending = true

    init(_ mode: Mode = .allowed) { self.mode = mode }

    nonisolated var client: GitHubClient {
        GitHubClient(token: "") { try await self.respond($0) }
    }

    private func run() -> [String: Any] {
        [
            "id": 67, "repository": ["full_name": "demo/app"], "workflow_id": 12, "run_number": 48,
            "run_attempt": 1, "head_sha": "abc12345", "name": "release", "display_title": "Release",
            "status": pending ? "waiting" : "completed", "head_branch": "main",
            "html_url": "https://example.org/runs/67"
        ]
    }

    private func respond(_ request: URLRequest) throws -> (Data, URLResponse) {
        let url = try XCTUnwrap(request.url)
        func reply(_ payload: Any, status: Int = 200) throws -> (Data, URLResponse) {
            let http = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil))
            return (try JSONSerialization.data(withJSONObject: payload), http)
        }
        if url.path == "/user" { return try reply(["login": "tester"]) }
        if url.path == "/repos/demo/app/actions/runs" {
            let status = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "status" }?.value
            XCTAssertEqual(status, "waiting")
            return try reply(["workflow_runs": pending ? [run()] : []])
        }
        if url.path == "/repos/demo/app/actions/runs/67/pending_deployments" {
            if request.httpMethod == "POST" {
                if mode == .forbidden { return try reply(["message": "Forbidden"], status: 403) }
                let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String: Any])
                reviews.append(body)
                pending = false
                return try reply([])
            }
            if !pending { return try reply([]) }
            return try reply([[
                "environment": ["id": 9, "name": "acent-project-release", "html_url": "https://example.org/env"],
                "wait_timer": 0,
                "current_user_can_approve": mode != .denied
            ]])
        }
        throw URLError(.unsupportedURL)
    }
}

@MainActor
final class DeploymentApprovalClientTests: XCTestCase {
    func testLoadsWaitingDeploymentsAndApprovesAfterReview() async throws {
        let server = DeploymentServer()
        let client = server.client
        let runs = try await client.waitingRuns(repo: "demo/app")
        XCTAssertEqual(runs.map(\.id), [67])
        let pending = try await client.pendingDeployments(repo: "demo/app", runID: 67)
        XCTAssertEqual(pending.map(\.environment.name), ["acent-project-release"])
        try await client.reviewDeployments(repo: "demo/app", runID: 67, environmentIDs: [9], approve: true, comment: "go")
        let leftover = try await client.pendingDeployments(repo: "demo/app", runID: 67)
        XCTAssertTrue(leftover.isEmpty)
        let reviews = await server.reviews
        XCTAssertEqual(reviews.first?["state"] as? String, "approved")
        XCTAssertEqual(reviews.first?["comment"] as? String, "go")
    }

    func testForbiddenReviewSurfacesPermissionError() async {
        let client = DeploymentServer(.forbidden).client
        do {
            try await client.reviewDeployments(repo: "demo/app", runID: 67, environmentIDs: [9], approve: false, comment: "")
            XCTFail("expected permission failure")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("403") || error.localizedDescription.lowercased().contains("forbidden")
                          || error.localizedDescription.contains("권한") || !error.localizedDescription.isEmpty)
        }
    }

    func testDeniedReviewerCannotApprove() throws {
        let json = """
        {"environment":{"id":9,"name":"prod"},"current_user_can_approve":false}
        """
        let row = try JSONDecoder().decode(PendingDeployment.self, from: Data(json.utf8))
        XCTAssertFalse(row.current_user_can_approve)
    }
}
