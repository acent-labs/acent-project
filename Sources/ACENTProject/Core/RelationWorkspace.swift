import Foundation
import Observation

@MainActor
@Observable
package final class RelationWorkspace {
    private let client: GitHubClient
    private let onIssueSaved: ((String) -> Void)?
    private var active = true
    private var selectedID: String?
    private var request = UUID()
    private var summaryRequest = UUID()
    package private(set) var groups: [RelationKind: RelationGroup] = [:]
    package private(set) var errors: [RelationKind: String] = [:]
    package private(set) var loading = false
    package private(set) var saving = false
    package private(set) var problem: String?
    package private(set) var notice: String?
    package private(set) var summaries: [String: RelationSummary] = [:]
    package private(set) var summaryWarning: String?
    package private(set) var fetchingSummaries = false
    package private(set) var summaryRevision = 0
    package private(set) var treeRevision = 0

    package init(client: GitHubClient, onIssueSaved: ((String) -> Void)?) {
        self.client = client
        self.onIssueSaved = onIssueSaved
    }

    package func focus(_ id: String?) {
        guard selectedID != id else { return }
        selectedID = id
        request = UUID()
        groups = [:]
        errors = [:]
        problem = nil
        notice = nil
        loading = false
    }

    package func invalidate() {
        active = false
        focus(nil)
        refreshSummaries()
        summaries = [:]
        summaryWarning = nil
    }

    package func refreshSummaries() {
        summaryRequest = UUID()
        fetchingSummaries = false
        summaryRevision += 1
    }

    package func loadSummaries(_ ids: [String]) async {
        guard active else { return }
        let token = UUID()
        summaryRequest = token
        fetchingSummaries = true
        defer { if summaryRequest == token { fetchingSummaries = false } }
        var result: [String: RelationSummary] = [:]
        var warning: String?
        for offset in stride(from: 0, to: ids.count, by: 100) {
            let chunk = Array(ids[offset..<min(ids.count, offset + 100)])
            do {
                try Task.checkCancellation()
                let (rows, messages) = try await client.relationSummaries(chunk)
                guard active, summaryRequest == token else { return }
                if let first = messages.first { warning = RelationError.explain(GitHubError.graphQL(first)) }
                for row in rows where chunk.contains(row.id) { result[row.id] = row }
            } catch {
                if LoadCancellation.shouldIgnore(error) { return }
                warning = RelationError.explain(error)
                break
            }
        }
        guard active, summaryRequest == token, !Task.isCancelled else { return }
        summaries = result
        summaryWarning = warning ?? (result.count == ids.count ? nil : L10n.t("일부 이슈의 관계 요약을 확인할 수 없습니다."))
    }

    package func load(_ id: String) async {
        guard !saving, active, selectedID == id else { return }
        let token = UUID()
        request = token
        loading = true
        groups = [:]
        errors = [:]
        problem = nil
        notice = nil
        async let children: Void = read(id, .child, token: token)
        async let upstream: Void = read(id, .blockedBy, token: token)
        async let downstream: Void = read(id, .blocking, token: token)
        _ = await (children, upstream, downstream)
        guard active, token == request else { return }
        treeRevision += 1
        loading = false
    }

    private func read(_ id: String, _ kind: RelationKind, token: UUID) async {
        do {
            let group = try await client.relations(for: id, kind: kind)
            guard active, request == token else { return }
            groups[kind] = group
            errors[kind] = nil
        } catch {
            guard active, request == token else { return }
            if LoadCancellation.shouldIgnore(error) { return }
            groups[kind] = nil
            errors[kind] = RelationError.explain(error)
        }
    }

    package func children(_ id: String) async throws -> RelationGroup {
        guard active else { throw CancellationError() }
        let token = request
        let result = try await client.relations(for: id, kind: .child)
        guard active, request == token else { throw CancellationError() }
        return result
    }

    package func find(_ address: IssueAddress, source: RelatedIssue) async throws -> RelatedIssue {
        guard active, selectedID == source.id else { throw CancellationError() }
        let token = request
        let issue = try await client.resolveIssue(address)
        guard active, request == token else { throw CancellationError() }
        guard issue.id != source.id else { throw RelationError.message(L10n.t("자기 자신과 연결할 수 없습니다.")) }
        return issue
    }

    package func canEdit(_ kind: RelationKind) -> Bool {
        guard active, !loading, !saving, let group = groups[kind.section],
              group.warning == nil, group.issue.canManage, group.issue.id == selectedID else { return false }
        return true
    }

    package func checkNewChild(_ parent: RelatedIssue) async throws {
        guard canEdit(.child), selectedID == parent.id else {
            throw RelationError.message(L10n.t("상위 이슈와 편집 권한을 확인하세요."))
        }
        let token = request
        let fresh = try await client.relations(for: parent.id, kind: .child)
        guard active, token == request else { throw CancellationError() }
        guard fresh.issue.sameIssue(as: parent), fresh.warning == nil, fresh.issue.canManage else {
            throw RelationError.message(L10n.t("상위 이슈의 정보나 권한이 바뀌었습니다. 다시 조회하세요."))
        }
        guard fresh.items.count < 100 else { throw RelationError.message(L10n.t("하위 이슈 100개 제한에 도달했습니다.")) }
        try await client.checkAncestry(parent: fresh, childID: nil)
        guard active, token == request else { throw CancellationError() }
    }

    private func validate(_ change: RelationChange, in group: RelationGroup) throws {
        guard group.issue.sameIssue(as: change.source), change.source.id != change.target.id else {
            throw RelationError.message(L10n.t("같은 이슈를 연결하거나 다른 이슈의 관계를 바꿀 수 없습니다."))
        }
        guard group.issue.canManage, change.primary.canManage, !change.secondary.repository.isArchived else {
            throw RelationError.message(L10n.t("관계를 관리하려면 저장소의 Triage 이상 권한이 필요합니다. 보관된 저장소는 변경할 수 없습니다."))
        }
        if let warning = group.warning { throw RelationError.message(warning) }
        let links = group.links(change.kind)
        if let existing = links.first(where: { $0.id == change.target.id }),
           !existing.sameIssue(as: change.target) || existing.repository.isArchived {
            throw RelationError.message(L10n.t("대상 이슈가 변경되었거나 보관된 저장소에 있습니다. 다시 조회하세요."))
        }
        let ids = links.map(\.id)
        switch change.action {
        case .add:
            guard !ids.contains(change.target.id) else { throw RelationError.message(L10n.t("이미 연결된 이슈입니다.")) }
            if change.kind == .parent && group.parent != nil {
                throw RelationError.message(L10n.t("이미 상위 이슈가 있습니다. 기존 연결을 먼저 해제하세요."))
            }
            if change.kind == .child && group.items.count >= 100 {
                throw RelationError.message(L10n.t("하위 이슈는 한 이슈에 최대 100개까지 연결할 수 있습니다."))
            }
        case .remove:
            guard ids.contains(change.target.id) else { throw RelationError.message(L10n.t("이미 해제된 관계입니다. 다시 조회하세요.")) }
        case .before(let neighbor), .after(let neighbor):
            guard change.kind == .child, let index = ids.firstIndex(of: change.target.id),
                  let other = ids.firstIndex(of: neighbor),
                  other - index == (change.action == .before(neighbor) ? -1 : 1) else {
                throw RelationError.message(L10n.t("하위 이슈 순서가 바뀌었습니다. 다시 조회하세요."))
            }
        }
    }

    private func preflight(_ change: RelationChange) async throws {
        let source = try await client.relations(for: change.source.id, kind: change.kind.section)
        try validate(change, in: source)
        guard active, selectedID == change.source.id else { throw CancellationError() }
        if change.action != .add && !change.kind.reversed { return }
        let peer = try await client.relations(for: change.target.id, kind: change.kind.section)
        if let warning = peer.warning { throw RelationError.message(warning) }
        guard active, selectedID == change.source.id else { throw CancellationError() }
        guard peer.issue.sameIssue(as: change.target) else {
            throw RelationError.message(L10n.t("대상 이슈의 저장소 또는 번호가 달라졌습니다. 다시 조회하세요."))
        }
        guard !peer.issue.repository.isArchived, !change.kind.reversed || peer.issue.canManage else {
            throw RelationError.message(L10n.t("상대 저장소에서 관계를 변경할 권한이 없습니다."))
        }
        guard change.action == .add else { return }
        if change.kind.hierarchy {
            let parent = change.kind == .parent ? peer : source
            let child = change.kind == .parent ? source : peer
            guard parent.items.count < 100 else { throw RelationError.message(L10n.t("하위 이슈 100개 제한에 도달했습니다.")) }
            guard child.parent == nil else { throw RelationError.message(L10n.t("이미 상위 이슈가 있습니다. 기존 연결은 유지했습니다.")) }
            try await client.checkAncestry(parent: parent, childID: child.issue.id)
        } else if peer.items.contains(where: { $0.id == source.issue.id }) {
            throw RelationError.message(L10n.t("반대 방향의 의존성이 이미 있습니다."))
        }
    }

    package func submit(_ change: RelationChange) async {
        let kind = change.kind.section
        let id = change.source.id
        guard canEdit(kind), selectedID == id, let group = groups[kind] else { return }
        let token = request
        saving = true
        notice = nil
        problem = nil
        defer { saving = false }
        do {
            try validate(change, in: group)
            try await preflight(change)
        } catch {
            if active && token == request, !LoadCancellation.shouldIgnore(error) {
                problem = RelationError.explain(error)
            }
            return
        }
        guard active, request == token, !Task.isCancelled else { return }
        var failure: String?
        do {
            try await client.writeRelation(change)
        } catch {
            if LoadCancellation.shouldIgnore(error) { return }
            failure = RelationError.explain(error)
        }
        guard active else { return }
        refreshSummaries()
        onIssueSaved?(id)
        onIssueSaved?(change.target.id)
        guard token == request else { return }
        await read(id, kind, token: token)
        guard active, token == request else { return }
        treeRevision += 1
        if let updated = groups[kind], change.matches(updated) {
            notice = L10n.t("GitHub에서 변경된 관계를 확인했습니다.")
        } else {
            problem = [failure, L10n.t("변경을 확인하지 못했습니다. 다시 조회한 뒤 GitHub 원본을 확인하세요.")]
                .compactMap { $0 }.joined(separator: "\n")
        }
    }
}
