import Foundation
import Observation

package struct ActionStep: Decodable, Identifiable, Equatable, Hashable {

    package init(name: String, status: String?, conclusion: String?, number: Int, started_at: String?, completed_at: String?) {
        self.name = name

        self.status = status

        self.conclusion = conclusion

        self.number = number

        self.started_at = started_at

        self.completed_at = completed_at

    }

    package let name: String
    package let status: String?
    package let conclusion: String?
    package let number: Int
    package let started_at: String?
    package let completed_at: String?

    package var id: Int { number }
    package var state: String { (conclusion ?? status ?? "").uppercased() }
    package var done: Bool { status == "completed" }
}

package struct ActionJob: Decodable, Identifiable, Equatable, Hashable {

    package init(id: Int, run_id: Int, name: String, status: String?, conclusion: String?, started_at: String?, completed_at: String?, html_url: String?, steps: [ActionStep]?) {
        self.id = id

        self.run_id = run_id

        self.name = name

        self.status = status

        self.conclusion = conclusion

        self.started_at = started_at

        self.completed_at = completed_at

        self.html_url = html_url

        self.steps = steps

    }

    package let id: Int
    package let run_id: Int
    package let name: String
    package let status: String?
    package let conclusion: String?
    package let started_at: String?
    package let completed_at: String?
    package let html_url: String?
    package let steps: [ActionStep]?

    package var stepList: [ActionStep] { steps ?? [] }
    package var state: String { (conclusion ?? status ?? "").uppercased() }
    package var active: Bool { ["queued", "in_progress", "waiting", "requested", "pending"].contains(status ?? "") }
    package var finished: Bool { status == "completed" }
    package var canReadLogs: Bool { finished }

    package var progress: Double {
        let steps = stepList
        if steps.isEmpty { return finished ? 1 : (active ? 0.15 : 0) }
        return Double(steps.filter(\.done).count) / Double(steps.count)
    }
}

package struct JobsResponse: Decodable {

    package init(jobs: [ActionJob], total_count: Int?) {
        self.jobs = jobs

        self.total_count = total_count

    }

    package let jobs: [ActionJob]
    package let total_count: Int?
}

package enum ActionLog {
    package static func lines(_ text: String, matching query: String) -> [String] {
        let rows = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return rows }
        return rows.filter { $0.localizedCaseInsensitiveContains(needle) }
    }
}

package enum ActionPoll {
    package static let interval: Duration = .seconds(7)

    package static func shouldContinue(jobs: [ActionJob], runStatus: String?) -> Bool {
        if jobs.contains(where: \.active) { return true }
        return ["queued", "in_progress", "waiting", "requested", "pending"].contains(runStatus ?? "")
    }
}

package extension GitHubClient {
    package func workflowRuns(repo: String, headSHA: String) async throws -> [RunNode] {
        let sha = headSHA.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? headSHA
        let response: RunsResponse = try await get("repos/\(repo)/actions/runs?head_sha=\(sha)&per_page=20")
        return response.workflow_runs.filter { $0.repository.full_name == repo && $0.head_sha == headSHA }
    }

    package func workflowJobs(repo: String, runID: Int) async throws -> [ActionJob] {
        let response: JobsResponse = try await get("repos/\(repo)/actions/runs/\(runID)/jobs?per_page=100")
        return response.jobs
    }

    package func jobLogs(repo: String, jobID: Int) async throws -> String {
        try await getText("repos/\(repo)/actions/jobs/\(jobID)/logs")
    }
}

@MainActor
@Observable
package final class RunJobsWorkspace {
    package let repo: String
    package let runID: Int
    private let client: GitHubClient
    private var active = true
    package private(set) var jobs: [ActionJob] = []
    package private(set) var loading = false
    package private(set) var problem: String?
    package var expandedJob: Int?
    package private(set) var logs: [Int: String] = [:]
    package private(set) var logErrors: [Int: String] = [:]
    package private(set) var logLoading: Int?

    package init(repo: String, runID: Int, client: GitHubClient) {
        self.repo = repo
        self.runID = runID
        self.client = client
    }

    package func invalidate() {
        active = false
        jobs = []
        logs = [:]
        logErrors = [:]
        expandedJob = nil
    }

    package var shouldPoll: Bool { ActionPoll.shouldContinue(jobs: jobs, runStatus: nil) }

    package func load() async {
        guard active else { return }
        loading = jobs.isEmpty
        defer { loading = false }
        do {
            let next = try await client.workflowJobs(repo: repo, runID: runID)
            guard active else { return }
            jobs = next
            problem = nil
        } catch {
            if active { problem = error.localizedDescription }
        }
    }

    package func loadLogs(for job: ActionJob) async {
        guard active, job.canReadLogs else { return }
        expandedJob = job.id
        if logs[job.id] != nil { return }
        logLoading = job.id
        logErrors[job.id] = nil
        defer { if logLoading == job.id { logLoading = nil } }
        do {
            let text = try await client.jobLogs(repo: repo, jobID: job.id)
            guard active else { return }
            logs[job.id] = text
        } catch {
            if active { logErrors[job.id] = error.localizedDescription }
        }
    }
}

@MainActor
@Observable
package final class PullChecksWorkspace {
    package let target: PullTarget
    package let headSHA: String
    private let client: GitHubClient
    private var active = true
    package private(set) var runs: [RunNode] = []
    package private(set) var jobs: [Int: [ActionJob]] = [:]
    package private(set) var loading = false
    package private(set) var problem: String?
    package var selectedRunID: Int?
    package private(set) var logs: [Int: String] = [:]
    package private(set) var logErrors: [Int: String] = [:]
    package private(set) var logLoading: Int?
    package var expandedJob: Int?

    package init(target: PullTarget, headSHA: String, client: GitHubClient) {
        self.target = target
        self.headSHA = headSHA
        self.client = client
    }

    package func invalidate() {
        active = false
        runs = []
        jobs = [:]
        logs = [:]
    }

    package var selectedJobs: [ActionJob] {
        guard let selectedRunID else { return jobs.values.flatMap { $0 } }
        return jobs[selectedRunID] ?? []
    }

    package var shouldPoll: Bool {
        ActionPoll.shouldContinue(jobs: jobs.values.flatMap { $0 }, runStatus: runs.contains(where: {
            ["queued", "in_progress", "waiting", "requested", "pending"].contains($0.status ?? "")
        }) ? "in_progress" : "completed")
    }

    package func load() async {
        guard active else { return }
        loading = runs.isEmpty
        defer { loading = false }
        do {
            let next = try await client.workflowRuns(repo: target.repo, headSHA: headSHA)
            guard active else { return }
            runs = next
            if selectedRunID == nil { selectedRunID = next.first?.id }
            var collected: [Int: [ActionJob]] = [:]
            for run in next {
                collected[run.id] = try await client.workflowJobs(repo: target.repo, runID: run.id)
                guard active else { return }
            }
            jobs = collected
            problem = nil
        } catch {
            if active { problem = error.localizedDescription }
        }
    }

    package func loadLogs(for job: ActionJob) async {
        guard active, job.canReadLogs else { return }
        expandedJob = job.id
        if logs[job.id] != nil { return }
        logLoading = job.id
        logErrors[job.id] = nil
        defer { if logLoading == job.id { logLoading = nil } }
        do {
            let text = try await client.jobLogs(repo: target.repo, jobID: job.id)
            guard active else { return }
            logs[job.id] = text
        } catch {
            if active { logErrors[job.id] = error.localizedDescription }
        }
    }
}
