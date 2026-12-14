import Foundation
import Observation
import AppKit

enum AppSection: Hashable {
    case dashboard
    case issues
    case repos
    case project(String)
}

enum AuthState: Equatable {
    case checking
    case missing(String)
    case ready
}

@MainActor
@Observable
final class AppStore {
    // 화면 이동
    var section: AppSection? = .dashboard {
        didSet {
            if section == .issues, oldValue != .issues { issueOrigin = oldValue ?? .dashboard }
        }
    }
    private(set) var issueOrigin: AppSection = .dashboard
    private(set) var issues: IssueWorkspace?

    func openIssues(repo: String, issueID: String? = nil) {
        guard let issues else { return }
        issues.filter = IssueFilter(repo: repo)
        issues.closeDetail()
        section = .issues
        if let issueID { Task { await issues.show(issueID) } }
    }

    var selectedRepo: String?
    var openItem: FollowRef?

    // 인증
    var auth: AuthState = .checking
    var authLabel = ""
    var scopes: [String]?
    var login = ""
    var orgs: [OrgNode] = []

    // 데이터
    var repos: [Repo]?
    var reposError: String?
    var dash: Dashboard?
    var dashError: String?
    var projects: [ProjectSummary]?
    var projectsError: String?
    var projectCache: [String: Project] = [:]
    var projectErrors: [String: String] = [:]
    @ObservationIgnored private var projectLoads: [String: UUID] = [:]
    private var pendingStatus: [String: (card: StatusCard, option: String)] = [:]
    private(set) var statusErrors: [String: String] = [:]
    var warnings: [String] = []
    var isRefreshing = false
    var lastRefresh: Date?
    var snapshots: [String: [Snapshot]]
    private let snapshotURL: URL

    init(snapshotURL: URL = SnapshotStore.url) {
        self.snapshotURL = snapshotURL
        snapshots = SnapshotStore.load(from: snapshotURL)
    }

    // 사용자 설정 (이 Mac 에만 저장)
    var authSource: AuthSource = AuthSource(rawValue: UserDefaults.standard.string(forKey: "authSource") ?? "") ?? .auto {
        didSet { UserDefaults.standard.set(authSource.rawValue, forKey: "authSource") }
    }
    var favorites: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "favorites") ?? []) {
        didSet { UserDefaults.standard.set(Array(favorites), forKey: "favorites") }
    }
    var spanPrefs: [String: String] = (UserDefaults.standard.dictionary(forKey: "spanPrefs") as? [String: String]) ?? [:] {
        didSet { UserDefaults.standard.set(spanPrefs, forKey: "spanPrefs") }
    }
    var groupPrefs: [String: String] = (UserDefaults.standard.dictionary(forKey: "groupPrefs") as? [String: String]) ?? [:] {
        didSet { UserDefaults.standard.set(groupPrefs, forKey: "groupPrefs") }
    }

    @ObservationIgnored private var connectionID = UUID()
    @ObservationIgnored private var client: GitHubClient?
    /// 팔로업 계산에 미리 불러오는 프로젝트 수
    static let warmLimit = 10

    // MARK: 인증

    var hasProjectScope: Bool {
        guard let scopes else { return true } // fine-grained 토큰: 헤더가 없어 알 수 없음
        return scopes.contains { $0 == "project" || $0 == "read:project" }
    }

    func connect(resolve: (AuthSource) async -> (GitHubClient, String)? = { source in
        await Task.detached { Auth.resolve(source) }.value.map { (GitHubClient(token: $0.token), $0.label) }
    }) async {
        let id = UUID()
        connectionID = id
        issues?.invalidate()
        issues = nil
        pendingStatus = [:]
        statusErrors = [:]
        projectLoads = [:]
        client = nil
        isRefreshing = false
        auth = .checking
        let src = authSource
        let resolved = await resolve(src)
        guard id == connectionID else { return }
        guard let (c, label) = resolved else {
            resetAccountData()
            auth = .missing(src == .pat
                ? "저장한 토큰이 없습니다. 아래에 GitHub 개인 토큰을 넣어 주세요."
                : "gh 로그인을 찾지 못했습니다. 터미널에서 gh auth login 을 하거나 개인 토큰을 넣어 주세요.")
            return
        }
        do {
            let who = try await c.whoami()
            guard id == connectionID else { return }
            if who.login != login { resetAccountData() }
            client = c
            login = who.login
            scopes = who.scopes
            authLabel = label
            issues = IssueWorkspace(client: c, login: who.login)
            auth = .ready
            await refreshAll()
        } catch {
            guard id == connectionID else { return }
            resetAccountData()
            auth = .missing(error.localizedDescription)
        }
    }

    func savePATAndConnect(_ token: String) async {
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        Auth.savePAT(t)
        // 방금 넣은 토큰을 실제로 쓰도록 (자동이면 gh 로그인이 먼저 잡힌다)
        authSource = .pat
        await connect()
    }

    /// 계정이 바뀌면 앞 계정의 데이터와 화면 선택을 모두 비운다.
    private func resetAccountData() {
        login = ""
        authLabel = ""
        scopes = nil
        repos = nil
        reposError = nil
        dash = nil
        dashError = nil
        projects = nil
        projectsError = nil
        projectCache = [:]
        projectErrors = [:]
        orgs = []
        warnings = []
        selectedRepo = nil
        openItem = nil
        section = .dashboard
        lastRefresh = nil
    }

    // MARK: 불러오기

    func refreshAll() async {
        guard let c = client, !isRefreshing else { return }
        isRefreshing = true
        let id = connectionID
        defer { if id == connectionID { isRefreshing = false } }
        warnings = []
        do {
            let (d, w): (ViewerData, [String]) = try await c.graphQL(Q.viewer)
            guard id == connectionID else { return }
            login = d.viewer.login
            orgs = d.viewer.organizations.list
            warnings += w
        } catch {
            guard id == connectionID else { return }
            warnings.append(error.localizedDescription)
        }
        async let a: Void = loadDashboard(id)
        async let b: Void = loadProjects(id)
        async let r: Void = loadRepos(id)
        async let i: Void = refreshIssues(id)
        _ = await (a, b, r, i)
        if id == connectionID { lastRefresh = Date() }
    }

    private func refreshIssues(_ id: UUID) async {
        guard id == connectionID, section == .issues, let issues, !issues.loading else { return }
        await issues.refresh()
    }

    private func loadDashboard(_ id: UUID) async {
        guard id == connectionID else { return }
        guard let c = client else { return }
        dashError = nil
        let me = login
        do {
            let (d, _): (DashData, [String]) = try await c.graphQL(Q.dashboard, [
                "a": "is:open is:pr review-requested:\(me) archived:false sort:updated-desc",
                "b": "is:open is:pr author:\(me) archived:false sort:updated-desc",
                "c": "is:open is:issue assignee:\(me) archived:false sort:updated-desc",
            ])
            guard id == connectionID else { return }
            func m(_ s: SearchConn) -> SearchResult {
                SearchResult(count: s.issueCount, items: (s.nodes ?? []).compactMap { node in node.flatMap { Work($0) } })
            }
            dash = Dashboard(review: m(d.review), mine: m(d.mine), assigned: m(d.assigned))
        } catch {
            guard id == connectionID else { return }
            dashError = error.localizedDescription
            if dash == nil { dash = Dashboard(review: .init(count: 0, items: []), mine: .init(count: 0, items: []), assigned: .init(count: 0, items: [])) }
        }
    }

    private func pageAll<T: Decodable & Sendable>(_ query: String, _ vars: [String: Any], _ pick: (T) -> Conn<RepoNode>?) async throws -> [RepoNode] {
        guard let c = client else { return [] }
        let id = connectionID
        var out: [RepoNode] = []
        var after: Any = NSNull()
        for _ in 0..<15 {
            var v = vars
            v["after"] = after
            let (d, _): (T, [String]) = try await c.graphQL(query, v)
            guard id == connectionID else { return [] }
            guard let conn = pick(d) else { break }
            out += conn.list
            guard let pi = conn.pageInfo, pi.hasNextPage, let cur = pi.endCursor else { break }
            after = cur
        }
        return out
    }

    private func loadRepos(_ id: UUID) async {
        guard id == connectionID else { return }
        reposError = nil
        do {
            let mine: [RepoNode] = try await pageAll(Q.viewerRepos, [:]) { (d: ViewerReposData) in d.viewer.repositories }
            guard id == connectionID else { return }
            var seen: [String: RepoNode] = [:]
            for r in mine { seen[r.nameWithOwner] = r }
            for o in orgs {
                do {
                    let list: [RepoNode] = try await pageAll(Q.orgRepos, ["o": o.login]) { (d: OrgReposData) in d.organization?.repositories }
                    guard id == connectionID else { return }
                    for r in list { seen[r.nameWithOwner] = r }
                } catch {
                    guard id == connectionID else { return }
                    warnings.append("\(o.login) 조직 저장소: \(error.localizedDescription)")
                }
            }
            repos = seen.values.map(Repo.init).sorted { ($0.pushed ?? .distantPast) > ($1.pushed ?? .distantPast) }
        } catch {
            guard id == connectionID else { return }
            reposError = error.localizedDescription
            if repos == nil { repos = [] }
        }
    }

    private func loadProjects(_ id: UUID) async {
        guard id == connectionID else { return }
        guard let c = client else { return }
        projectsError = nil
        do {
            let (d, w): (ProjectListData, [String]) = try await c.graphQL(Q.projects)
            guard id == connectionID else { return }
            if !w.isEmpty { warnings.append(contentsOf: w.prefix(3).map { "프로젝트: \($0)" }) }
            var list = (d.viewer.projectsV2?.list ?? []).map { ProjectSummary($0, owner: login) }
            for o in d.viewer.organizations.list {
                list += (o.projectsV2?.list ?? []).map { ProjectSummary($0, owner: o.login) }
            }
            projects = list
        } catch {
            guard id == connectionID else { return }
            let ge = error as? GitHubError
            projectsError = error.localizedDescription + ((ge?.isScopeProblem ?? false) ? " 프로젝트 읽기 권한(read:project)이 필요합니다." : "")
            if projects == nil { projects = [] }
        }
        await warmProjects(id)
    }

    /// 팔로업 계산용으로 최근 열린 프로젝트를 미리 불러온다.
    private func warmProjects(_ id: UUID) async {
        let open = (projects ?? []).filter { !$0.closed }
        var ids = open.prefix(Self.warmLimit).map(\.id)
        if case let .project(selected) = section,
           !ids.contains(selected), open.contains(where: { $0.id == selected }) {
            ids.insert(selected, at: 0)
        }
        for projectID in ids {
            guard id == connectionID else { return }
            _ = await loadProject(projectID, force: true)
        }
    }

    @discardableResult
    func loadProject(_ id: String, force: Bool = false) async -> Project? {
        if pendingStatus[id] != nil { return projectCache[id] }
        if !force, let p = projectCache[id] { return p }
        return await reloadProject(id)
    }

    private func reloadProject(_ id: String) async -> Project? {
        guard let c = client else { return nil }
        let request = UUID()
        projectLoads[id] = request
        defer { if projectLoads[id] == request { projectLoads[id] = nil } }
        do {
            var warning: String?
            var first: ProjectDetailNode?
            var items: [ItemNode] = []
            var after: Any = NSNull()
            for _ in 0..<10 {
                let (d, errors): (NodeData<ProjectDetailNode>, [String]) = try await c.graphQL(Q.projectDetail, ["id": id, "after": after])
                guard projectLoads[id] == request else { return nil }
                warning = warning ?? errors.first
                guard let p = d.node, p.id == id else { throw GitHubError.graphQL("프로젝트를 찾지 못했습니다") }
                if first == nil { first = p }
                items += p.items.list
                guard let pi = p.items.pageInfo, pi.hasNextPage, let cur = pi.endCursor else { break }
                after = cur
            }
            guard let f = first else { throw GitHubError.graphQL("프로젝트를 찾지 못했습니다") }
            let fields = f.fields.list.compactMap { n -> PField? in
                guard let id = n.id, let name = n.name else { return nil }
                return PField(id: id, name: name, dataType: n.dataType ?? "", options: n.options ?? [])
            }
            let p = Project(id: f.id, number: f.number, title: f.title, desc: f.shortDescription ?? "",
                            url: URL(string: f.url), closed: f.closed, owner: f.owner?.login ?? "",
                            repos: f.repositories.list.map(\.nameWithOwner), fields: fields,
                            items: items.filter { !$0.isArchived }.map(PItem.init), viewerCanUpdate: f.viewerCanUpdate == true, loadedAt: Date())
            if let warning, pendingStatus[id] != nil { throw GitHubError.graphQL(warning) }
            projectCache[id] = p
            projectErrors[id] = warning
            statusErrors[id] = nil
            if warning == nil { recordSnapshot(p) }
            return p
        } catch {
            guard projectLoads[id] == request else { return nil }
            projectErrors[id] = error.localizedDescription
            return nil
        }
    }

    func canEditStatus(_ project: Project) -> Bool {
        auth == .ready && !project.closed && project.viewerCanUpdate &&
            (scopes?.contains("project") ?? true) && project.explicitStatus != nil
    }

    func isSavingStatus(_ id: String) -> Bool { pendingStatus[id] != nil }

    func displayedProject(_ id: String) -> Project? {
        guard var project = projectCache[id] else { return nil }
        if let pending = pendingStatus[id],
           let index = project.items.firstIndex(where: { $0.id == pending.card.itemID }) {
            project.items[index].single[pending.card.fieldID] = pending.option
        }
        return project
    }

    func statusCard(_ project: Project, _ item: PItem) -> StatusCard? {
        guard canEditStatus(project), !isSavingStatus(project.id), projectErrors[project.id] == nil,
              item.work.kind != .hidden, let field = project.explicitStatus else { return nil }
        return StatusCard(session: connectionID, projectID: project.id, itemID: item.id,
                          fieldID: field.id, original: item.single[field.id])
    }

    func changeStatus(_ card: StatusCard, to option: String) async {
        let id = card.projectID
        guard let client, let project = projectCache[id],
              let item = project.items.first(where: { $0.id == card.itemID }),
              statusCard(project, item) == card, card.original != option,
              project.explicitStatus?.options.contains(where: { $0.id == option }) == true else { return }

        projectLoads[id] = nil
        pendingStatus[id] = (card, option)
        statusErrors[id] = nil
        defer { if connectionID == card.session { pendingStatus[id] = nil } }

        var failure: String?
        do {
            try await client.updateStatus(card, option: option)
        } catch {
            failure = error.localizedDescription
        }
        guard connectionID == card.session else { return }
        let refreshed = await reloadProject(id)
        guard connectionID == card.session else { return }
        guard let refreshed, let current = refreshed.items.first(where: { $0.id == card.itemID }) else {
            let reason = failure ?? projectErrors[id] ?? "항목을 찾지 못했습니다."
            statusErrors[id] = "\(reason) GitHub 상태를 확인할 수 없습니다. 새로고침해 주세요."
            return
        }
        if current.single[card.fieldID] != option {
            let name = refreshed.option(refreshed.explicitStatus, current)?.name ?? "미지정"
            statusErrors[id] = "\(failure ?? "요청한 상태가 반영되지 않았습니다.") 현재 상태는 ‘\(name)’입니다."
        }
    }

    func loadRepoWork(_ nwo: String) async throws -> RepoWork {
        guard let c = client else { throw GitHubError.graphQL("연결되지 않았습니다") }
        let parts = nwo.split(separator: "/").map(String.init)
        guard parts.count == 2 else { throw GitHubError.graphQL("저장소 이름이 이상합니다") }
        let (d, _): (RepoWorkData, [String]) = try await c.graphQL(Q.repoWork, ["o": parts[0], "n": parts[1]])
        guard let r = d.repository else { throw GitHubError.graphQL("저장소를 찾지 못했습니다") }
        return RepoWork(prs: r.pullRequests.list.compactMap { Work($0) },
                        issues: r.issues.list.compactMap { Work($0) },
                        prTotal: r.pullRequests.totalCount ?? 0,
                        issueTotal: r.issues.totalCount ?? 0)
    }

    func loadRuns(_ nwo: String) async throws -> [RunNode] {
        guard let c = client else { throw GitHubError.graphQL("연결되지 않았습니다") }
        let r: RunsResponse = try await c.get("repos/\(nwo)/actions/runs?per_page=20")
        return r.workflow_runs
    }

    // MARK: 파생 값

    func spanConfig(_ p: Project) -> SpanConfig? { p.spanConfig(spanPrefs[p.id]) }

    func groupField(_ p: Project) -> PField? {
        p.singleFields.first { $0.id == groupPrefs[p.id] } ?? p.statusField
    }

    var followups: Followups {
        var f = Followups()
        let today = Day.today, soon = Day.add(today, 7)
        for s in projects ?? [] where !s.closed {
            guard let p = projectCache[s.id] else { continue }
            let cfg = spanConfig(p)
            for x in p.items where !p.isDone(x) {
                let sp = p.span(x, cfg)
                let ref = FollowRef(project: p, item: x, span: sp)
                if let sp {
                    if sp.end < today { f.late.append(ref) }
                    else if sp.end <= soon { f.soon.append(ref) }
                }
                if x.work.kind == .issue || x.work.kind == .pr, x.work.assignees.isEmpty { f.noOwner.append(ref) }
                if let u = x.lastChange, Date().timeIntervalSince(u) > 14 * 86400 { f.stale.append(ref) }
            }
        }
        f.late.sort { ($0.span?.end ?? .distantPast) < ($1.span?.end ?? .distantPast) }
        f.soon.sort { ($0.span?.end ?? .distantPast) < ($1.span?.end ?? .distantPast) }
        return f
    }

    var projectsWarming: Bool {
        guard let projects else { return true }
        return projects.filter { !$0.closed }.prefix(Self.warmLimit).contains { projectCache[$0.id] == nil && projectErrors[$0.id] == nil }
    }

    var failingRepos: [Repo] { (repos ?? []).filter { !$0.isArchived && $0.ciFailing } }

    func toggleFavorite(_ nwo: String) {
        if favorites.contains(nwo) { favorites.remove(nwo) } else { favorites.insert(nwo) }
    }

    func open(_ url: URL?) {
        if let url { NSWorkspace.shared.open(url) }
    }

    func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }

    // MARK: 스냅샷

    private func recordSnapshot(_ p: Project) {
        let cfg = spanConfig(p)
        let snap = Snapshot(day: Fmt.dayString(Date()), total: p.items.count,
                            done: p.items.filter { p.isDone($0) }.count,
                            late: p.items.filter { p.isLate($0, cfg) }.count)
        var list = snapshots[p.id] ?? []
        list.removeAll { $0.day == snap.day }
        list.append(snap)
        list.sort { $0.day < $1.day }
        if list.count > 180 { list.removeFirst(list.count - 180) }
        snapshots[p.id] = list
        SnapshotStore.save(snapshots, to: snapshotURL)
    }
}

/// ~/Library/Application Support/GitDesk/snapshots.json
enum SnapshotStore {
    static var url: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return base.appendingPathComponent("GitDesk/snapshots.json")
    }

    static func load(from url: URL) -> [String: [Snapshot]] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: [Snapshot]].self, from: data)) ?? [:]
    }

    static func save(_ s: [String: [Snapshot]], to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(s) { try? data.write(to: url, options: .atomic) }
    }
}
