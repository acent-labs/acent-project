import Foundation

package struct PendingEnvironment: Decodable, Equatable, Hashable {

    package init(id: Int, name: String, html_url: String?) {
        self.id = id

        self.name = name

        self.html_url = html_url

    }

    package let id: Int
    package let name: String
    package let html_url: String?
}

package struct PendingDeployment: Decodable, Equatable, Identifiable {

    package init(environment: PendingEnvironment, wait_timer: Int?, current_user_can_approve: Bool) {
        self.environment = environment

        self.wait_timer = wait_timer

        self.current_user_can_approve = current_user_can_approve

    }

    package let environment: PendingEnvironment
    package let wait_timer: Int?
    package let current_user_can_approve: Bool
    package var id: Int { environment.id }
}

package struct PendingApproval: Identifiable, Equatable {

    package init(repo: String, run: RunNode, deployment: PendingDeployment) {
        self.repo = repo

        self.run = run

        self.deployment = deployment

    }

    package let repo: String
    package let run: RunNode
    package let deployment: PendingDeployment

    package var id: String { "\(repo)#\(run.id)#\(deployment.environment.id)" }
    package var canApprove: Bool { deployment.current_user_can_approve }
    package var githubURL: URL? {
        URL(string: deployment.environment.html_url ?? run.html_url)
    }
}

package enum DeploymentReview {
    package static func body(environmentIDs: [Int], approve: Bool, comment: String) -> [String: Any] {
        var payload: [String: Any] = [
            "environment_ids": environmentIDs,
            "state": approve ? "approved" : "rejected"
        ]
        let text = comment.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { payload["comment"] = text }
        return payload
    }
}

package extension GitHubClient {
    package func waitingRuns(repo: String) async throws -> [RunNode] {
        let response: RunsResponse = try await get("repos/\(repo)/actions/runs?status=waiting&per_page=10")
        return response.workflow_runs.filter { $0.repository.full_name == repo }
    }

    package func pendingDeployments(repo: String, runID: Int) async throws -> [PendingDeployment] {
        try await get("repos/\(repo)/actions/runs/\(runID)/pending_deployments")
    }

    package func reviewDeployments(repo: String, runID: Int, environmentIDs: [Int], approve: Bool, comment: String) async throws {
        let path = "repos/\(repo)/actions/runs/\(runID)/pending_deployments"
        let body = try JSONSerialization.data(withJSONObject: DeploymentReview.body(
            environmentIDs: environmentIDs, approve: approve, comment: comment))
        try await post(path, body: body)
    }
}
