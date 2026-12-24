import Foundation
import Observation

struct ActionStep: Decodable, Identifiable, Equatable, Hashable {
    let name: String
    let status: String?
    let conclusion: String?
    let number: Int
    let started_at: String?
    let completed_at: String?

    var id: Int { number }
    var state: String { (conclusion ?? status ?? "").uppercased() }
    var done: Bool { status == "completed" }
}

struct ActionJob: Decodable, Identifiable, Equatable, Hashable {
    let id: Int
    let run_id: Int
    let name: String
    let status: String?
    let conclusion: String?
    let started_at: String?
    let completed_at: String?
    let html_url: String?
    let steps: [ActionStep]?

    var stepList: [ActionStep] { steps ?? [] }
    var state: String { (conclusion ?? status ?? "").uppercased() }
    var active: Bool { ["queued", "in_progress", "waiting", "requested", "pending"].contains(status ?? "") }
    var finished: Bool { status == "completed" }
    var canReadLogs: Bool { finished }

    var progress: Double {
        let steps = stepList
        if steps.isEmpty { return finished ? 1 : (active ? 0.15 : 0) }
        return Double(steps.filter(\.done).count) / Double(steps.count)
    }
}

struct JobsResponse: Decodable {
    let jobs: [ActionJob]
    let total_count: Int?
}

enum ActionLog {
    static func lines(_ text: String, matching query: String) -> [String] {
        let rows = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return rows }
        return rows.filter { $0.localizedCaseInsensitiveContains(needle) }
    }
}

enum ActionPoll {
    static let interval: Duration = .seconds(7)

    static func shouldContinue(jobs: [ActionJob], runStatus: String?) -> Bool {
        if jobs.contains(where: \.active) { return true }
        return ["queued", "in_progress", "waiting", "requested", "pending"].contains(runStatus ?? "")
    }
}

extension GitHubClient {
    func workflowRuns(repo: String, headSHA: String) async throws -> [RunNode] {
        let sha = headSHA.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? headSHA
        let response: RunsResponse = try await get("repos/\(repo)/actions/runs?head_sha=\(sha)&per_page=20")
        return response.workflow_runs.filter { $0.repository.full_name == repo && $0.head_sha == headSHA }
    }

    func workflowJobs(repo: String, runID: Int) async throws -> [ActionJob] {
        let response: JobsResponse = try await get("repos/\(repo)/actions/runs/\(runID)/jobs?per_page=100")
        return response.jobs
    }

    func jobLogs(repo: String, jobID: Int) async throws -> String {
        try await getText("repos/\(repo)/actions/jobs/\(jobID)/logs")
    }
}

@MainActor
@Observable
final class RunJobsWorkspace {
    let repo: String
    let runID: Int
    private let client: GitHubClient
    private var active = true
    private(set) var jobs: [ActionJob] = []
    private(set) var loading = false
    private(set) var problem: String?
    var expandedJob: Int?
    private(set) var logs: [Int: String] = [:]
    private(set) var logErrors: [Int: String] = [:]
    private(set) var logLoading: Int?

    init(repo: String, runID: Int, client: GitHubClient) {
        self.repo = repo
        self.runID = runID
        self.client = client
    }

    func invalidate() {
        active = false
        jobs = []
        logs = [:]
        logErrors = [:]
        expandedJob = nil
    }

    var shouldPoll: Bool { ActionPoll.shouldContinue(jobs: jobs, runStatus: nil) }

    func load() async {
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

    func loadLogs(for job: ActionJob) async {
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
final class PullChecksWorkspace {
    let target: PullTarget
    let headSHA: String
    private let client: GitHubClient
    private var active = true
    private(set) var runs: [RunNode] = []
    private(set) var jobs: [Int: [ActionJob]] = [:]
    private(set) var loading = false
    private(set) var problem: String?
    var selectedRunID: Int?
    private(set) var logs: [Int: String] = [:]
    private(set) var logErrors: [Int: String] = [:]
    private(set) var logLoading: Int?
    var expandedJob: Int?

    init(target: PullTarget, headSHA: String, client: GitHubClient) {
        self.target = target
        self.headSHA = headSHA
        self.client = client
    }

    func invalidate() {
        active = false
        runs = []
        jobs = [:]
        logs = [:]
    }

    var selectedJobs: [ActionJob] {
        guard let selectedRunID else { return jobs.values.flatMap { $0 } }
        return jobs[selectedRunID] ?? []
    }

    var shouldPoll: Bool {
        ActionPoll.shouldContinue(jobs: jobs.values.flatMap { $0 }, runStatus: runs.contains(where: {
            ["queued", "in_progress", "waiting", "requested", "pending"].contains($0.status ?? "")
        }) ? "in_progress" : "completed")
    }

    func load() async {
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

    func loadLogs(for job: ActionJob) async {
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
