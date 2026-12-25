import Foundation
import Observation

package enum PullAction: Equatable {
    case comment
    case approve
    case merge(MergeMethod)

    package func blocked(by pull: PullDetail) -> String? {
        switch self {
        case .comment: return pull.canComment ? nil : L10n.t("이 PR에 댓글을 남길 수 없습니다.")
        case .approve: return pull.approvalBlock
        case .merge(let method):
            return pull.mergeBlock ?? (pull.methods.contains(method) ? nil : L10n.t("허용되지 않은 병합 방식입니다."))
        }
    }
}

@MainActor
@Observable
package final class PullWorkspace: Identifiable {
    package let target: PullTarget
    private let client: GitHubClient
    private let onChange: () -> Void
    private var active = true
    package private(set) var detail: PullDetail?
    package private(set) var comments: [IssueComment] = []
    package private(set) var files: [PullFile] = []
    package private(set) var nextPage: Int? = 1
    package private(set) var working = false
    package private(set) var needsRefresh = true
    package private(set) var problem: String?
    package private(set) var notice: String?
    package var draft = ""

    package init(target: PullTarget, client: GitHubClient, onChange: @escaping () -> Void = {}) {
        self.target = target
        self.client = client
        self.onChange = onChange
    }

    package func invalidate() {
        active = false
        draft = ""
        detail = nil
        comments = []
        files = []
    }

    package func makeChecks(headSHA: String) -> PullChecksWorkspace {
        PullChecksWorkspace(target: target, headSHA: headSHA, client: client)
    }

    private func apply(_ pull: PullDetail) {
        if detail?.sameRevision(as: pull) != true {
            files = []
            nextPage = 1
        }
        detail = pull
    }

    private func readDetail() async throws -> PullDetail {
        do { return try await client.pull(target) }
        catch {
            if LoadCancellation.shouldIgnore(error) { throw error }
            throw GitHubError.graphQL(L10n.pullDetailFailed(error.localizedDescription))
        }
    }

    private func reload() async throws {
        needsRefresh = true
        let pull = try await readDetail()
        guard active else { return }
        apply(pull)
        comments = []
        let thread: [IssueComment]
        do { thread = pull.comments.totalCount > 0 ? try await client.pullComments(target) : [] }
        catch {
            if LoadCancellation.shouldIgnore(error) { throw error }
            throw GitHubError.graphQL(L10n.pullCommentsFailed(error.localizedDescription))
        }
        guard active else { return }
        comments = thread
        needsRefresh = false
    }

    package func refresh() async {
        guard active, !working else { return }
        working = true
        problem = nil
        notice = nil
        defer { working = false }
        do { try await reload() }
        catch { if active, !LoadCancellation.shouldIgnore(error) { problem = error.localizedDescription } }
    }

    package func loadFiles() async {
        guard active, !working, let detail, let page = nextPage else { return }
        working = true
        problem = nil
        defer { working = false }
        do {
            let path = "repos/\(target.repo)/pulls/\(target.number)/files?per_page=100&page=\(page)"
            let batch: [PullFile], more: Bool
            do { (batch, more) = try await client.getPage(path) }
            catch {
                if LoadCancellation.shouldIgnore(error) { throw error }
                throw GitHubError.graphQL(L10n.pullFilesFailed(repo: target.repo, number: target.number, error: error.localizedDescription))
            }
            guard active else { return }
            let latest = try await readDetail()
            guard active else { return }
            apply(latest)
            guard detail.sameRevision(as: latest) else {
                needsRefresh = true
                problem = L10n.t("커밋이나 대상 브랜치가 바뀌었습니다. 새로고침 후 변경 파일을 다시 확인하세요.")
                return
            }
            var seen = Set(files.map(\.id))
            files += batch.filter { seen.insert($0.id).inserted }
            nextPage = more && !batch.isEmpty && files.count < latest.changedFiles ? page + 1 : nil
        } catch {
            if active, !LoadCancellation.shouldIgnore(error) { problem = error.localizedDescription }
        }
    }

    package func submit(_ action: PullAction, confirmed: PullDetail) async {
        guard active, !working, !needsRefresh, confirmed.target == target,
              let detail, detail.sameRevision(as: confirmed) else { return }
        let text = draft
        if action == .comment && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return }
        if let reason = action.blocked(by: detail) { problem = reason; return }

        working = true
        notice = nil
        problem = nil
        defer { working = false }
        var sent = false
        var receipt: String?
        do {
            let fresh = try await readDetail()
            guard active, !Task.isCancelled else { return }
            apply(fresh)
            if action != .comment && !confirmed.sameRevision(as: fresh) {
                needsRefresh = true
                problem = L10n.t("커밋이나 대상 브랜치가 바뀌어 중단했습니다. 새로고침 후 다시 검토하세요.")
                return
            }
            if let reason = action.blocked(by: fresh) { problem = reason; return }
            sent = true
            switch action {
            case .comment:
                let saved = try await client.writeComment(target.id, editing: nil, body: text)
                receipt = saved.id
                if draft == text { draft = "" }
            case .approve:
                receipt = try await client.approve(fresh)
            case .merge(let method):
                try await client.merge(fresh, method: method)
            }
        } catch {
            guard active else { return }
            if LoadCancellation.shouldIgnore(error) { return }
            problem = error.localizedDescription
            if !sent { needsRefresh = true; return }
        }
        guard active else { return }
        do {
            try await reload()
            guard active, let current = self.detail else { return }
            switch action {
            case .comment:
                if let receipt, comments.contains(where: { $0.id == receipt }) {
                    notice = L10n.t("댓글을 등록했습니다.")
                } else if problem == nil {
                    problem = L10n.t("댓글 요청을 보냈지만 목록에 아직 표시되지 않습니다. 새로고침해 주세요.")
                }
            case .approve:
                if !current.sameRevision(as: confirmed) {
                    problem = L10n.t("처리 중 커밋이 바뀌었습니다. 최신 커밋의 승인을 다시 확인하세요.")
                } else if current.approved && (receipt == nil || current.viewerLatestReview?.id == receipt) {
                    notice = L10n.approvedCommit(String(current.headRefOid.prefix(8)))
                    problem = nil
                } else if problem == nil {
                    problem = L10n.t("GitHub에서 승인을 확인하지 못했습니다. 새로고침해 주세요.")
                }
            case .merge:
                if current.state == "MERGED" {
                    notice = L10n.mergedInto(current.baseRefName)
                    problem = nil
                } else if problem == nil {
                    problem = L10n.t("병합 상태를 확인하지 못했습니다. 새로고침해 주세요.")
                }
            }
            if notice == nil { needsRefresh = true }
        } catch {
            if active, !LoadCancellation.shouldIgnore(error) {
                problem = [problem, L10n.reloadFailed(error.localizedDescription), L10n.t("GitHub에서 결과를 확인한 뒤 새로고침하세요.")]
                    .compactMap { $0 }.joined(separator: "\n")
            }
        }
        if active { onChange() }
    }
}
