import Foundation

struct PendingEnvironment: Decodable, Equatable, Hashable {
    let id: Int
    let name: String
    let html_url: String?
}

struct PendingDeployment: Decodable, Equatable, Identifiable {
    let environment: PendingEnvironment
    let wait_timer: Int?
    let current_user_can_approve: Bool
    var id: Int { environment.id }
}

struct PendingApproval: Identifiable, Equatable {
    let repo: String
    let run: RunNode
    let deployment: PendingDeployment

    var id: String { "\(repo)#\(run.id)#\(deployment.environment.id)" }
    var canApprove: Bool { deployment.current_user_can_approve }
    var githubURL: URL? {
        URL(string: deployment.environment.html_url ?? run.html_url)
    }
}

enum DeploymentReview {
    static func body(environmentIDs: [Int], approve: Bool, comment: String) -> [String: Any] {
        var payload: [String: Any] = [
            "environment_ids": environmentIDs,
            "state": approve ? "approved" : "rejected"
        ]
        let text = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { payload["comment"] = text }
        return payload
    }
}

extension GitHubClient {
    func waitingRuns(repo: String) async throws -> [RunNode] {
        let response: RunsResponse = try await get("repos/\(repo)/actions/runs?status=waiting&per_page=10")
        return response.workflow_runs.filter { $0.repository.full_name == repo }
    }

    func pendingDeployments(repo: String, runID: Int) async throws -> [PendingDeployment] {
        try await get("repos/\(repo)/actions/runs/\(runID)/pending_deployments")
    }

    func reviewDeployments(repo: String, runID: Int, environmentIDs: [Int], approve: Bool, comment: String) async throws {
        let path = "repos/\(repo)/actions/runs/\(runID)/pending_deployments"
        let body = try JSONSerialization.data(withJSONObject: DeploymentReview.body(
            environmentIDs: environmentIDs, approve: approve, comment: comment))
        try await post(path, body: body)
    }
}
