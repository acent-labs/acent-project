import Foundation
import Observation

@MainActor
@Observable
package final class WorkflowActions {
    private let client: GitHubClient
    private var active = true
    private var latest: [Int: RunNode] = [:]
    private var submitted: [Int: Int] = [:]
    package private(set) var busy = Set<Int>()
    package private(set) var messages: [Int: String] = [:]
    package private(set) var errors: [Int: String] = [:]
    package private(set) var pending: [Int: [PendingDeployment]] = [:]

    package init(client: GitHubClient) { self.client = client }

    package func jobsWorkspace(repo: String, runID: Int) -> RunJobsWorkspace {
        RunJobsWorkspace(repo: repo, runID: runID, client: client)
    }

    package func invalidate() {
        active = false
        latest = [:]
        submitted = [:]
        messages = [:]
        errors = [:]
        pending = [:]
    }

    package func loadPending(_ run: RunNode, repo: String) async {
        guard active, run.repository.full_name == repo else { return }
        do {
            pending[run.id] = try await client.pendingDeployments(repo: repo, runID: run.id)
        } catch {
            if active { errors[run.id] = error.localizedDescription }
        }
    }

    package func review(_ item: PendingApproval, approve: Bool, comment: String) async throws {
        guard active else { throw CancellationError() }
        try await client.reviewDeployments(
            repo: item.repo, runID: item.run.id, environmentIDs: [item.deployment.environment.id],
            approve: approve, comment: comment)
        pending[item.run.id] = try await client.pendingDeployments(repo: item.repo, runID: item.run.id)
    }

    package func current(_ original: RunNode) -> RunNode {
        guard let update = latest[original.id], update.repository == original.repository,
              update.workflow_id == original.workflow_id, update.head_sha == original.head_sha else { return original }
        if update.run_attempt != original.run_attempt { return update.run_attempt > original.run_attempt ? update : original }
        if let oldTime = original.updated_at, let newTime = update.updated_at, oldTime > newTime {
            return original
        }
        return update
    }

    package func canRetry(_ run: RunNode, repo: String) -> Bool {
        let shown = current(run)
        return active && shown.canRetry && shown.repository.full_name == repo &&
            shown.run_attempt == run.run_attempt && !busy.contains(run.id) &&
            (submitted[run.id] ?? 0) < run.run_attempt
    }

    private func fetch(_ run: RunNode, repo: String) async throws -> RunNode {
        let result: RunNode = try await client.get("repos/\(repo)/actions/runs/\(run.id)")
        guard result.id == run.id, result.repository.full_name == repo, result.workflow_id == run.workflow_id,
              result.head_sha == run.head_sha, result.run_attempt >= run.run_attempt else {
            throw GitHubError.graphQL(L10n.t("실행 대상이 달라졌습니다. 목록을 새로고침하세요."))
        }
        return result
    }

    package func reconcile(_ run: RunNode) {
        guard active else { return }
        if let previous = latest[run.id] {
            if previous.run_attempt > run.run_attempt { return }
            if previous.run_attempt == run.run_attempt, let now = run.updated_at,
               let old = previous.updated_at, old > now { return }
        }
        latest[run.id] = run
        if let attempt = submitted[run.id], run.run_attempt > attempt {
            submitted[run.id] = nil
            errors[run.id] = nil
            messages[run.id] = L10n.retryConfirmed(run.run_attempt)
        }
    }

    package func refresh(_ run: RunNode, repo: String) async {
        guard active, run.repository.full_name == repo, busy.insert(run.id).inserted else { return }
        defer { busy.remove(run.id) }
        do {
            let result = try await fetch(run, repo: repo)
            guard active else { return }
            if submitted[run.id] == nil { errors[run.id] = nil }
            reconcile(result)
        } catch {
            if active, !LoadCancellation.shouldIgnore(error) { errors[run.id] = error.localizedDescription }
        }
    }

    package func retry(_ run: RunNode, repo: String, pollDelay: Duration = .seconds(2)) async {
        guard canRetry(run, repo: repo) else { return }
        let id = run.id
        busy.insert(id)
        defer { busy.remove(id) }
        errors[id] = nil
        messages[id] = nil
        do {
            let before = try await fetch(run, repo: repo)
            guard active, !Task.isCancelled else { return }
            let observed = current(run)
            guard observed.run_attempt == run.run_attempt, observed.canRetry else {
                messages[id] = L10n.t("실행 목록이 갱신되어 재실행하지 않았습니다.")
                return
            }
            reconcile(before)
            guard before.run_attempt == run.run_attempt, before.canRetry else {
                messages[id] = L10n.t("실행 상태가 바뀌어 재실행하지 않았습니다.")
                return
            }
            submitted[id] = run.run_attempt
            do {
                try await client.rerunFailedJobs(repo: repo, runID: id)
                guard active else { return }
                messages[id] = L10n.t("재실행 요청 접수 · 새 실행 대기 중")
            } catch let GitHubError.http(code, message) where (400..<500).contains(code) {
                guard active else { return }
                submitted[id] = nil
                errors[id] = code == 403 || code == 401 ? L10n.t("이 워크플로를 재실행할 권한이 없습니다.") : message
                return
            } catch {
                guard active else { return }
                if LoadCancellation.shouldIgnore(error) { return }
                errors[id] = L10n.t("재실행 접수를 확인할 수 없습니다. 실행 상태를 다시 조회하세요.")
            }
            for index in 0..<4 {
                if index > 0 { try await Task.sleep(for: pollDelay) }
                guard active, !Task.isCancelled else { return }
                let next = try await fetch(run, repo: repo)
                guard active else { return }
                reconcile(next)
                if next.run_attempt > run.run_attempt { break }
            }
        } catch {
            if active, !LoadCancellation.shouldIgnore(error) { errors[id] = L10n.runStatusFailed(error.localizedDescription) }
        }
    }
}
