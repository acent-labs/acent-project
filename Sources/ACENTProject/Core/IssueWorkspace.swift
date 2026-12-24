import Foundation
import Observation

struct IssueText: Equatable {
    var title = ""
    var body = ""
    var valid: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}

struct IssueChoices {
    let field: IssueField
    let repositoryID: String
    let values: [IssueOption]
}

@MainActor
@Observable
final class IssueWorkspace {
    let login: String
    private let client: GitHubClient
    private let onIssueSaved: ((String) -> Void)?
    let relations: RelationWorkspace
    var showingRelations = false
    private(set) var relationHistory: [String] = []
    private(set) var relationRevision = 0
    private var active = true
    var filter = IssueFilter()
    /// 사이드바에서 고른 조직. nil이면 모든 조직.
    var organization: String?
    private(set) var rows: [DeskIssue] = []
    private(set) var more = false
    private(set) var loading = false
    private(set) var loaded = false
    private(set) var error: String?
    private(set) var warnings: [String] = []
    private(set) var selectedID: String?
    private(set) var details: [String: DeskIssue] = [:]
    private(set) var threads: [String: [IssueComment]] = [:]
    private(set) var linkedPulls: [String: [LinkedPull]] = [:]
    private(set) var linkedPullErrors: [String: String] = [:]
    private(set) var detailErrors: [String: String] = [:]
    var openedLinkedPull: PullWorkspace?
    private(set) var busyID: String?
    private(set) var saving = false
    var saveError: String?
    var drafts: [String: String] = [:]
    var newIssue = IssueText()
    var newRepository = ""
    var scrollID: String?
    private var listRequest = UUID()
    private var detailRequest = UUID()
    private var nextPage = 1
    private var loadedRepo: String?
    private var loadedState: IssueStateFilter?
    private var loadedOrganization: String?
    private(set) var retryPage = false

    init(client: GitHubClient, login: String, onIssueSaved: ((String) -> Void)? = nil) {
        self.client = client
        self.relations = RelationWorkspace(client: client, onIssueSaved: onIssueSaved)
        self.login = login
        self.onIssueSaved = onIssueSaved
    }

    private func visible(_ issue: DeskIssue) -> Bool {
        guard filter.includes(issue) else { return false }
        guard let organization else { return true }
        return OrganizationFilter.owner(of: issue.repo) == organization
    }

    var selected: DeskIssue? { selectedID.flatMap { details[$0] } }
    var hasUnsavedDrafts: Bool {
        drafts.values.contains { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }
    var blockedRows: [DeskIssue] {
        rows.filter { $0.open && (relations.summaries[$0.id]?.issueDependenciesSummary.blockedBy ?? 0) > 0 }
    }

    func loadIfNeeded() async {
        if !loaded || loadedRepo != filter.repo || loadedState != filter.state {
            await load()
        }
    }

    func invalidate() {
        active = false
        relations.invalidate()
        relationHistory = []
        listRequest = UUID()
        detailRequest = UUID()
        rows.removeAll()
        details.removeAll()
        threads.removeAll()
        linkedPulls.removeAll()
        linkedPullErrors.removeAll()
        drafts.removeAll()
        newIssue = IssueText()
        selectedID = nil
        closeLinkedPull()
    }

    func load(reset: Bool = true) async {
        guard active else { return }
        let repo = filter.repo, state = filter.state, org = organization
        let changed = repo != loadedRepo || state != loadedState || org != loadedOrganization
        if !reset && (loading || !more || changed) { return }
        if changed {
            rows = []
            more = false
            loaded = false
            warnings = []
            scrollID = nil
            loadedRepo = repo
            loadedState = state
            loadedOrganization = org
            relations.refreshSummaries()
        }
        let request = UUID()
        listRequest = request
        loading = true
        error = nil
        retryPage = false
        defer { if listRequest == request { loading = false } }
        var page = reset ? 1 : nextPage
        var result = reset ? [] : rows
        var seen = Set(result.map(\.id))
        var alerts = reset ? [] : warnings
        do {
            for _ in 0..<4 {
                let batch = try await client.issuePage(repo: repo, state: state, page: page)
                guard request == listRequest, filter.repo == repo, filter.state == state, organization == org else { return }
                alerts += batch.warnings
                let incoming = batch.rows.filter { visible($0) && seen.insert($0.id).inserted }
                result += incoming.map { row in
                    if let newer = details[row.id], newer.updatedAt > row.updatedAt { return newer }
                    return row
                }
                page += 1
                rows = result.filter(visible)
                relations.refreshSummaries()
                warnings = Array(Set(alerts)).sorted()
                nextPage = page
                more = batch.more
                loaded = true
                if !batch.more || !incoming.isEmpty { break }
            }
        } catch {
            if request == listRequest && !LoadCancellation.shouldIgnore(error) {
                retryPage = !reset || page > 1
                self.error = error.localizedDescription
            }
        }
    }

    func refresh() async {
        guard active, !saving, !relations.saving else { return }
        async let list: Void = load()
        if let id = selectedID { await show(id) }
        await list
    }

    func closeDetail() {
        showingRelations = false
        relationHistory = []
        relations.focus(nil)
        selectedID = nil
        busyID = nil
        detailRequest = UUID()
        closeLinkedPull()
    }

    func openLinkedPull(_ pull: LinkedPull) {
        guard let selectedID, linkedPulls[selectedID]?.contains(where: { $0.id == pull.id }) == true else { return }
        closeLinkedPull()
        openedLinkedPull = PullWorkspace(target: pull.target, client: client)
    }

    func closeLinkedPull() {
        openedLinkedPull?.invalidate()
        openedLinkedPull = nil
    }

    func follow(_ issue: RelatedIssue) async {
        guard let selectedID, selectedID != issue.id, !relations.saving else { return }
        relationHistory.append(selectedID)
        await show(issue.id, viaRelation: true)
    }

    func previousIssue() async {
        guard !relations.saving, let id = relationHistory.popLast() else { return }
        await show(id, viaRelation: true)
    }

    func show(_ id: String, viaRelation: Bool = false) async {
        guard active else { return }
        if selectedID != id {
            if !viaRelation { relationHistory = [] }
            showingRelations = viaRelation
            relations.focus(id)
            closeLinkedPull()
        }
        let request = UUID()
        selectedID = id
        detailRequest = request
        busyID = id
        detailErrors[id] = nil
        defer { if detailRequest == request { busyID = nil } }
        do {
            let issue = try await client.issue(id)
            guard detailRequest == request else { return }
            apply(issue)
            relationRevision += 1
            if issue.comments.totalCount > 0 {
                let comments = try await client.issueComments(id)
                guard detailRequest == request else { return }
                threads[id] = comments
            } else {
                threads[id] = []
            }
            await loadLinkedPulls(id, request: request)
        } catch {
            guard detailRequest == request else { return }
            if !LoadCancellation.shouldIgnore(error) { detailErrors[id] = error.localizedDescription }
        }
    }

    private func loadLinkedPulls(_ id: String, request: UUID) async {
        linkedPullErrors[id] = nil
        do {
            let pulls = try await client.linkedPulls(id)
            guard detailRequest == request else { return }
            linkedPulls[id] = pulls
        } catch {
            guard detailRequest == request else { return }
            if !Task.isCancelled {
                linkedPulls[id] = linkedPulls[id] ?? []
                linkedPullErrors[id] = error.localizedDescription
            }
        }
    }

    private func apply(_ issue: DeskIssue) {
        details[issue.id] = issue
        if let index = rows.firstIndex(where: { $0.id == issue.id }) {
            if filter.includes(issue) { rows[index] = issue }
            else { rows.remove(at: index) }
        } else if filter.includes(issue) {
            rows.insert(issue, at: 0)
            if !saving { relations.refreshSummaries() }
        }
    }

    func choices(_ field: IssueField, for issue: DeskIssue) async throws -> IssueChoices {
        guard active, issue.canEdit(field) else { throw GitHubError.graphQL(L10n.t("수정 권한이 없습니다.")) }
        let values = try await client.options(field, repositoryID: issue.repository.id)
        guard active else { throw CancellationError() }
        return IssueChoices(field: field, repositoryID: issue.repository.id, values: values)
    }

    /// 담당자·라벨을 모두 빼거나 마일스톤을 비운다. 쓰기는 기존 `changeMembership`·`set`을 쓴다.
    func clearAll(_ field: IssueField, on issue: DeskIssue) async {
        guard issue.canEdit(field) else { return }
        if field == .milestone {
            await set(nil, from: IssueChoices(field: .milestone, repositoryID: issue.repository.id,
                                              values: issue.milestone.map { [$0] } ?? []), on: issue)
            return
        }
        let current = issue.values(field)
        guard !current.isEmpty else { return }
        _ = await save(issue.id) {
            var latest = try await client.issue(issue.id)
            guard active else { throw CancellationError() }
            guard latest.canEdit(field) else { throw GitHubError.graphQL(L10n.t("수정 권한이 없습니다.")) }
            for option in latest.values(field) {
                latest = try await client.changeMembership(latest.id, field: field, option: option.id, remove: true)
                guard active else { throw CancellationError() }
            }
            return latest
        }
    }

    private func save(_ id: String?, operation: () async throws -> DeskIssue) async -> Bool {
        guard active, !saving, !relations.saving else { return false }
        saving = true
        saveError = nil
        defer { saving = false }
        do {
            let changed = try await operation()
            guard active else { return false }
            guard id == nil || changed.id == id else { throw GitHubError.graphQL(L10n.t("응답의 이슈가 다릅니다.")) }
            let reloadList = loading
            listRequest = UUID()
            loading = false
            if id == nil {
                if !filter.includes(changed) { filter.repo = changed.repo; filter.state = .open }
                filter.blockedOnly = false
                filter.search = ""
                filter.person = ""
                filter.label = ""
                filter.milestone = ""
            }
            apply(changed)
            relations.refreshSummaries()
            onIssueSaved?(changed.id)
            if id == nil || selectedID == changed.id {
                await show(changed.id)
            }
            if reloadList && active { await load() }
            return true
        } catch {
            guard active else { return false }
            if LoadCancellation.shouldIgnore(error) { return false }
            saveError = error.localizedDescription + L10n.t(" GitHub에서 반영 여부를 확인한 뒤 다시 시도하세요.")
            if let id, id == selectedID { await show(id) }
            return false
        }
    }

    func create(in repo: Repo, parent: RelatedIssue? = nil) async -> Bool {
        let text = newIssue
        guard text.valid, !repo.isArchived, repo.canCreateIssue, newRepository == repo.nwo else { return false }
        if let parent {
            guard parent.id == selectedID, relations.canEdit(.child),
                  let group = relations.groups[.child], group.items.count < 100 else {
                saveError = L10n.t("상위 이슈, 하위 이슈 개수와 변경 권한을 다시 확인하세요.")
                return false
            }
        }
        var parentConfirmed = true
        let ok = await save(nil) {
            var input: [String: Any] = [
                "repositoryId": repo.id, "title": text.title, "body": text.body
            ]
            if let parent {
                try await relations.checkNewChild(parent)
                guard active, selectedID == parent.id, !Task.isCancelled else { throw CancellationError() }
                input["parentIssueId"] = parent.id
            }
            let row: DeskIssue
            do {
                row = try await client.writeIssue(parent == nil ? IssueAPI.create : IssueAPI.createChild, input)
            } catch {
                if LoadCancellation.shouldIgnore(error) { throw error }
                if parent != nil { throw RelationError.message(RelationError.explain(error)) }
                throw error
            }
            guard row.repository.id == repo.id else { throw GitHubError.graphQL(L10n.t("대상 저장소를 확인해 주세요.")) }
            if let parent {
                parentConfirmed = row.createdParent?.id == parent.id
                if active { onIssueSaved?(parent.id) }
            }
            return row
        }
        if ok { newIssue = IssueText() }
        if ok && !parentConfirmed { saveError = L10n.t("이슈가 생성됐지만 상위 연결은 확인되지 않았습니다. 관계 탭을 확인하세요.") }
        return ok
    }

    func edit(_ issue: DeskIssue, text: IssueText) async -> Bool {
        guard issue.editable, text.valid else { return false }
        return await save(issue.id) {
            let fresh = try await client.issue(issue.id)
            guard active, fresh.editable, fresh.title == issue.title, fresh.body == issue.body else {
                throw GitHubError.graphQL(L10n.t("편집 중 원본이 바뀌었습니다. 새 내용을 확인해 주세요."))
            }
            return try await client.writeIssue(IssueAPI.update, ["id": issue.id, "title": text.title, "body": text.body])
        }
    }

    func toggleState(_ issue: DeskIssue) async {
        guard issue.canSetState else { return }
        _ = await save(issue.id) {
            let fresh = try await client.issue(issue.id)
            guard active, fresh.open == issue.open else { return fresh }
            guard fresh.canSetState else { throw GitHubError.graphQL(L10n.t("상태 변경 권한이 없습니다.")) }
            return try await client.writeIssue(IssueAPI.update, ["id": issue.id, "state": issue.open ? "CLOSED" : "OPEN"])
        }
    }

    func set(_ choice: IssueOption?, from options: IssueChoices, on issue: DeskIssue) async {
        let field = options.field
        guard issue.canEdit(field), issue.repository.id == options.repositoryID else { return }
        let values = issue.values(field)
        let hasValue = values.contains { $0.id == choice?.id }
        if let choice, !options.values.contains(choice) && !hasValue { return }
        if field == .milestone {
            if issue.milestone?.id == choice?.id { return }
            _ = await save(issue.id) {
                let fresh = try await client.issue(issue.id)
                guard active, fresh.milestone?.id == issue.milestone?.id else {
                    throw GitHubError.graphQL(L10n.t("마일스톤이 변경되었습니다. 다시 확인해 주세요."))
                }
                let value: Any = choice.map { $0.id as Any } ?? NSNull()
                return try await client.writeIssue(IssueAPI.update, ["id": issue.id, "milestoneId": value])
            }
        } else if let choice {
            _ = await save(issue.id) {
                try await client.changeMembership(issue.id, field: field, option: choice.id, remove: hasValue)
            }
        }
    }

    /// 담당자 그룹에 놓으면 그 그룹의 담당자 집합으로 바꾼다. 쓰기는 기존 `changeMembership`을 쓴다.
    func moveToAssigneeGroup(_ issue: DeskIssue, group: String) async {
        guard IssueAssigneeDrop.logins(in: group) != nil else { return }
        if let reason = IssueAssigneeDrop.dragDeniedReason(issue) {
            saveError = reason
            return
        }
        guard issue.canEdit(.assignees) else { return }
        if IssueAssigneeDrop.isUnchanged(current: issue.assignees.list, droppingOn: group) { return }
        let target = IssueAssigneeDrop.resultingLogins(current: issue.assignees.list, droppingOn: group) ?? []
        let ok = await save(issue.id) {
            var current = try await client.issue(issue.id)
            guard active else { throw CancellationError() }
            guard current.canEdit(.assignees) else {
                throw GitHubError.graphQL(IssueAssigneeDrop.dragDeniedReason(current) ?? L10n.t("담당자를 변경할 권한이 없습니다."))
            }
            if IssueAssigneeDrop.isUnchanged(current: current.assignees.list, droppingOn: group) { return current }
            let options = try await client.options(.assignees, repositoryID: current.repository.id)
            guard active else { throw CancellationError() }
            var byLogin: [String: IssueOption] = [:]
            for person in current.assignees.list + options {
                byLogin[person.name.lowercased()] = person
            }
            var targetPeople: [IssueOption] = []
            for login in target {
                guard let person = byLogin[login.lowercased()] else {
                    throw GitHubError.graphQL(L10n.assignFailed(login))
                }
                targetPeople.append(person)
            }
            let targetIDs = Set(targetPeople.map(\.id))
            for person in current.assignees.list where !targetIDs.contains(person.id) {
                current = try await client.changeMembership(current.id, field: .assignees, option: person.id, remove: true)
                guard active else { throw CancellationError() }
            }
            let present = Set(current.assignees.list.map(\.id))
            for person in targetPeople where !present.contains(person.id) {
                current = try await client.changeMembership(current.id, field: .assignees, option: person.id, remove: false)
                guard active else { throw CancellationError() }
            }
            return current
        }
        if !ok, active, selectedID != issue.id {
            if let fresh = try? await client.issue(issue.id) { apply(fresh) }
        }
    }

    func canEditComment(_ comment: IssueComment, on issue: DeskIssue) -> Bool {
        !issue.repository.isArchived && comment.viewerCanUpdate && comment.author?.login == login &&
            threads[issue.id]?.contains(where: { $0.id == comment.id }) == true
    }

    func submitComment(_ issue: DeskIssue, editing: IssueComment? = nil) async -> Bool {
        let key = editing?.id ?? issue.id
        let body = drafts[key] ?? ""
        guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              editing.map({ canEditComment($0, on: issue) }) ?? issue.canComment else { return false }
        let ok = await save(issue.id) {
            let saved = try await client.writeComment(issue.id, editing: editing?.id, body: body)
            guard active else { throw CancellationError() }
            if let editing {
                if let i = threads[issue.id]?.firstIndex(where: { $0.id == editing.id }) {
                    threads[issue.id]?[i] = saved
                }
            } else {
                threads[issue.id, default: []].append(saved)
            }
            return details[issue.id] ?? issue
        }
        if ok && drafts[key] == body { drafts[key] = nil }
        return ok
    }
}
