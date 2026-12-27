import Foundation
import Observation
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

package enum AppSection: Hashable {
    case home
    case dashboard
    case issues
    case repos
    case project(String)
}

package enum AuthState: Equatable {
    case checking
    case missing(String)
    /// 저장된 로그인은 있지만 GitHub에 닿지 못했다(네트워크·5xx·타임아웃).
    /// 로그인 화면으로 가지 않고 띠를 보여 주며 자동으로 다시 시도한다 (#91).
    case disconnected(String)
    case ready
}

package enum SignInState: Equatable {
    case idle
    case requesting
    case waiting(GitHubDeviceFlow.Prompt)
    case verifying
    case failed(String)

    package var busy: Bool {
        switch self {
        case .requesting, .waiting, .verifying: return true
        case .idle, .failed: return false
        }
    }
}

@MainActor
@Observable
package final class AppStore {
    // 화면 이동
    package var section: AppSection? = .home {
        didSet {
            if section == .issues, oldValue != .issues { issueOrigin = oldValue ?? .dashboard }
            if oldValue != section { scheduleCacheSave() }
        }
    }
    package private(set) var issueOrigin: AppSection = .dashboard
    package private(set) var issues: IssueWorkspace?
    package private(set) var workflows: WorkflowActions?
    package private(set) var pendingApprovals: [PendingApproval] = []
    package private(set) var pendingApprovalError: String?
    package var pull: PullWorkspace?
    /// 프로젝트 카드에서 연 PR이면 상세 옆에서 프로젝트 필드를 편집한다.
    package var pullProject: FollowRef?
    package var projectIssue: ProjectIssueSession?
    private var queuedPull: PullTarget?
    private var queuedPullProject: FollowRef?
    package private(set) var pullRevision = 0
    /// 계정별 Claude 구현 요청. 시작 시 GitHub를 부르지 않고 저장된 상태만 올린다.
    package private(set) var claudeImplementations: [String: ClaudeImplementationRequest] = [:]
    package private(set) var claudeImplementationRevision = 0
    /// 이슈별로 Claude 클라우드 시작이 진행 중인지.
    package private(set) var claudeLaunchingIssueIDs: Set<String> = []
    /// 이슈별 Claude 시작 오류. 다시 누르면 지운다.
    package private(set) var claudeLaunchErrors: [String: String] = [:]
    /// 설정 전달 여부를 앱에서 고르게 할 이슈.
    package private(set) var claudeSettingsChoiceIssueIDs: Set<String> = []
    /// 확인되지 않은 시작을 사용자가 다시 시도할 수 있게 한 이슈.
    package private(set) var claudeUnconfirmedIssueIDs: Set<String> = []
    @ObservationIgnored package var claudeCloudLauncher: any ClaudeCloudLaunching = LiveClaudeCloudLauncher()
    @ObservationIgnored package var claudeRepositoryPreparer: any ClaudeRepositoryPreparing = LiveClaudeRepositoryPreparer()

    /// 보드·표·간트 카드. 이슈·PR은 상세를 바로 열고, 초안은 속성 시트를 연다.
    package func openProjectItem(_ ref: FollowRef) {
        switch ProjectCardOpen.destination(ref.item.work) {
        case .issue(let issueID):
            presentProjectIssue(ref, issueID: issueID)
        case .pull:
            openPull(ref.item.work, project: ref)
        case .sheet:
            openItem = ref
        }
    }

    package func openPull(_ work: Work, repository: String? = nil, project: FollowRef? = nil) {
        guard work.kind == .pr, let repo = work.repo ?? repository, let number = work.number else { return }
        let target = PullTarget(id: work.id, repo: repo, number: number)
        if openItem != nil {
            queuedPull = target
            queuedPullProject = project
            openItem = nil
        } else {
            presentPull(target, project: project)
        }
    }

    package func itemDismissed() {
        if let target = queuedPull {
            queuedPull = nil
            let project = queuedPullProject
            queuedPullProject = nil
            presentPull(target, project: project)
        }
    }

    package func pullDismissed() {
        pullProject = nil
    }

    package func closeProjectIssue() {
        projectIssue?.desk.invalidate()
        projectIssue = nil
    }

    private func presentProjectIssue(_ ref: FollowRef, issueID: String) {
        guard let client, auth == .ready else { return }
        closeProjectIssue()
        let connection = connectionID
        let desk = IssueWorkspace(client: client, login: login) { [weak self] issueID in
            Task { await self?.refreshContainingProjects(issueID, connection: connection) }
        }
        projectIssue = ProjectIssueSession(desk: desk, issueID: issueID, project: ref)
    }

    private func presentPull(_ target: PullTarget, project: FollowRef? = nil) {
        guard let client, auth == .ready, pull == nil else { return }
        let connection = connectionID
        pullProject = project
        pull = PullWorkspace(target: target, client: client) { [weak self] in
            guard let self, self.connectionID == connection else { return }
            self.pullRevision += 1
            Task {
                await self.loadDashboard(connection)
                await self.refreshContainingProjects(target.id, connection: connection)
            }
        }
    }

    package func openIssues(repo: String, issueID: String? = nil, showRelations: Bool = false) {
        guard let issues else { return }
        issues.filter = IssueFilter(repo: repo)
        issues.closeDetail()
        section = .issues
        if let issueID { Task { await issues.show(issueID, viaRelation: showRelations) } }
    }

    /// 프로젝트별로 마지막으로 본 보기(보드·표·간트·인사이트)를 기억한다.
    package var projectModes: [String: ProjectMode] = [:]

    package func openProject(_ id: String, mode: ProjectMode) {
        let change = ProjectOpen.apply(id: id, mode: mode, to: .init(section: section, modes: projectModes))
        if change.modeChanged { projectModes[id] = mode }
        if change.sectionChanged { section = .project(id) }
    }

    /// 저장소 메뉴에서 [새 이슈 만들기]를 눌렀을 때 이슈 화면이 새 이슈 창을 연다.
    package var pendingNewIssueRepo: String?

    package func requestNewIssue(repo: String) {
        guard let issues else { return }
        issues.newRepository = repo
        section = .issues
        pendingNewIssueRepo = repo
    }

    /// 사이드바 [새 항목 추가]가 프로젝트 화면에서 기존 새 이슈 창을 연다.
    /// 프로젝트 초안 작성 UI는 아직 없고, 만든 이슈는 GitHub 프로젝트에 자동으로 들어가지 않는다.
    package var pendingNewProjectItem: String?

    package func requestNewProjectItem(_ id: String) {
        guard canAddProjectItem else { return }
        if case .project(let current) = section, current == id {
            // 이미 그 프로젝트를 보고 있으면 보기와 화면을 다시 쓰지 않는다.
        } else {
            openProject(id, mode: ProjectOpen.resolvedMode(stored: projectModes[id]))
        }
        if let issues {
            issues.newRepository = preferredNewIssueRepo(for: id)
            issues.saveError = nil
        }
        pendingNewProjectItem = id
    }

    package var canAddProjectItem: Bool {
        auth == .ready && issues != nil && (repos ?? []).contains { $0.canCreateIssue && !$0.isArchived }
    }

    package var addProjectItemHelp: String? {
        if auth != .ready { return L10n.t("GitHub에 연결된 뒤에 항목을 추가할 수 있습니다.") }
        if issues == nil { return L10n.t("이슈 화면을 준비한 뒤에 항목을 추가할 수 있습니다.") }
        if !(repos ?? []).contains(where: { $0.canCreateIssue && !$0.isArchived }) {
            return L10n.t("이슈를 만들 수 있는 저장소가 없습니다.")
        }
        return nil
    }

    package func preferredNewIssueRepo(for projectID: String) -> String {
        let linked = displayedProject(projectID)?.repos
            ?? projects?.first { $0.id == projectID }?.repos
            ?? []
        let writable = (repos ?? []).filter { $0.canCreateIssue && !$0.isArchived }
        if let match = linked.compactMap({ nwo in writable.first { $0.nwo == nwo } }).first {
            return match.nwo
        }
        return writable.first?.nwo ?? ""
    }

    package func refreshProject(_ id: String) async {
        guard auth == .ready else { return }
        _ = await loadProject(id, force: true)
    }

    package var canRefreshProject: Bool { auth == .ready }

    package var refreshProjectHelp: String? {
        auth == .ready ? nil : L10n.t("GitHub에 연결된 뒤에 새로고침할 수 있습니다.")
    }

    package var selectedRepo: String?
    package var openItem: FollowRef?
    package var commandPalettePresented = false
    package var commandPaletteQuery = ""

    // 인증
    package var auth: AuthState = .checking
    package var authLabel = ""
    package var scopes: [String]?
    package var login = ""
    package var displayName: String?
    package var avatarURL: URL?
    package var organizationFilter: OrganizationFilter = .all
    package var orgs: [OrgNode] = []
    /// 사이드바 프로젝트 순서. 계정별 UserDefaults에 저장한다.
    package private(set) var sidebarProjectOrder: [String] = []
    /// 사이드바에서 숨긴 프로젝트 ID. 계정별 UserDefaults에 저장한다.
    package private(set) var hiddenSidebarProjectIDs: [String] = []
    /// 숨긴 프로젝트를 사이드바에 잠시 다시 보여 준다. 앱을 다시 열면 꺼진다.
    package var showHiddenSidebarProjects = false

    // 데이터
    package var repos: [Repo]?
    package var reposError: String?
    package private(set) var repoNotices: [String] = []
    package var dash: Dashboard?
    package var dashError: String?
    package var projects: [ProjectSummary]?
    package var projectsError: String?
    package var projectMessages: [String] = []
    package var referenceWarnings: [LoadWarning] = []
    package private(set) var ignoredWarningOrganizations: Set<String> = []
    private var restrictionMessages: [String] = []
    package var projectCache: [String: Project] = [:]
    package var projectErrors: [String: String] = [:]
    @ObservationIgnored private var projectLoads: [String: UUID] = [:]
    private var pendingField: [String: (card: StatusCard, value: String?, date: Bool)] = [:]
    package private(set) var issueProjectIDs: [String: [String]] = [:]
    /// 간트에서 시작·종료를 한꺼번에 바꿀 때 쓰는 낙관적 날짜. 재조회는 한 번만 한다.
    private var pendingDates: [String: (session: UUID, itemID: String, values: [String: String])] = [:]
    package private(set) var statusErrors: [String: String] = [:]
    package var warnings: [String] = []
    package var isRefreshing = false
    package var lastRefresh: Date?
    package var snapshots: [String: [Snapshot]]
    private let snapshotURL: URL
    private let cacheDirectory: URL
    /// 디스크 캐시로 마지막 작업 공간을 이미 보여 주고 있는지.
    package private(set) var hydratedFromCache = false
    /// 캐시된 목록이 있으면 연결 확인 중에도 본 화면을 보여 준다.
    package var showsCachedWorkspace: Bool { hydratedFromCache && !login.isEmpty }
    @ObservationIgnored private var restoredIssues: CachedIssuePage?
    @ObservationIgnored private var boardOrder: [String] = []
    @ObservationIgnored private var cacheSaveTask: Task<Void, Never>?
    @ObservationIgnored private var cacheWriteTask: Task<Void, Never>?

    package init(snapshotURL: URL = SnapshotStore.url, authDefaults: UserDefaults = .standard,
         githubLogin: GitHubLogin? = GitHubLogin.configured(), deviceClipboard: DeviceCodeClipboard? = nil,
         cacheDirectory: URL? = nil) {
        self.snapshotURL = snapshotURL
        if let cacheDirectory {
            self.cacheDirectory = cacheDirectory
        } else if snapshotURL.standardizedFileURL != SnapshotStore.url.standardizedFileURL {
            self.cacheDirectory = snapshotURL.deletingLastPathComponent()
                .appendingPathComponent("workspace-cache-\(snapshotURL.lastPathComponent)", isDirectory: true)
        } else {
            self.cacheDirectory = WorkspaceCacheStore.directory
        }
        self.authDefaults = authDefaults
        self.savedFavorites = Set(authDefaults.stringArray(forKey: "favorites") ?? [])
        self.githubLogin = githubLogin
        self.deviceClipboard = deviceClipboard
        authSource = AuthSource.initial(defaults: authDefaults, hasSnapshot: FileManager.default.fileExists(atPath: snapshotURL.path))
        snapshots = SnapshotStore.load(from: snapshotURL)
    }

    // 사용자 설정 (이 Mac 에만 저장)
    private let authDefaults: UserDefaults
    private let githubLogin: GitHubLogin?
    package private(set) var authSource: AuthSource
    package private(set) var signIn: SignInState = .idle {
        didSet {
            if case .waiting = oldValue {
                copyNoticeTask?.cancel()
                deviceCodeCopied = nil
                deviceClipboard?.clearIfOwned()
            }
        }
    }
    package private(set) var deviceCodeCopied: Bool?
    @ObservationIgnored private var deviceClipboard: DeviceCodeClipboard?
    @ObservationIgnored private var copyNoticeTask: Task<Void, Never>?
    package var canSignInWithGitHub: Bool { githubLogin != nil }
    package var canRetryConnection: Bool {
        guard case .missing(let reason) = auth, !reason.isEmpty else { return false }
        return authSource != .github || canSignInWithGitHub
    }
    @ObservationIgnored private var started = false
    @ObservationIgnored private var signInTask: Task<Void, Never>?
    @ObservationIgnored private var attempt = UUID()

    // 연결 띠 (#91): 쓰는 중 토큰 거부·키체인 저장 실패 알림과 연결 안 됨 자동 재시도
    package private(set) var authNotices: Set<AuthEvent> = []
    package private(set) var reconnectAt: Date?
    package private(set) var reconnecting = false
    @ObservationIgnored private var reconnectTask: Task<Void, Never>?
    @ObservationIgnored private var reconnectAttempts = 0
    @ObservationIgnored package var reconnectSleep: @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }

    /// 5초부터 두 배씩 늘려 최대 1분마다 다시 연결한다.
    package nonisolated static func reconnectDelay(after attempts: Int) -> Duration {
        .seconds(min(60, 5 << min(max(attempts, 0), 4)))
    }

    /// 로그인 화면으로 가야 하는 실패인지. 토큰 거부(401, 갱신·재확인 뒤에도 401)와
    /// 로그인 자체가 불가능한 경우(키체인·빌드 설정)만 해당하고, 나머지는 기다리면 풀리는 연결 문제로 본다.
    package nonisolated static func rejectsToken(_ error: Error) -> Bool {
        if let login = error as? GitHubLoginError {
            switch login {
            case .signInAgain, .keychain, .notConfigured, .disabled, .denied, .expired: return true
            case .unavailable, .invalidResponse: return false
            }
        }
        if let github = error as? GitHubError, case .http(401, _) = github { return true }
        return false
    }

    /// 같은 계정으로 다시 로그인할 때 되돌릴 화면 (#91).
    private struct Screen {
        package let section: AppSection?
        package let origin: AppSection
        package let repo: String?
        package let issueFilter: IssueFilter?
        package let issueID: String?
        package let pull: PullTarget?
    }

    private var savedFavorites: Set<String>
    package var favorites: Set<String> {
        guard let rename = home.repositoryRename else { return savedFavorites }
        return Set(savedFavorites.map(rename.resolve))
    }
    package var spanPrefs: [String: String] = (UserDefaults.standard.dictionary(forKey: "spanPrefs") as? [String: String]) ?? [:] {
        didSet { UserDefaults.standard.set(spanPrefs, forKey: "spanPrefs") }
    }
    package var groupPrefs: [String: String] = (UserDefaults.standard.dictionary(forKey: "groupPrefs") as? [String: String]) ?? [:] {
        didSet { UserDefaults.standard.set(groupPrefs, forKey: "groupPrefs") }
    }

    @ObservationIgnored private var connectionID = UUID()
    /// 새로고침 세대. 취소되거나 연결이 바뀐 이전 요청이 최신 상태를 덮어쓰지 않게 한다.
    @ObservationIgnored private var refreshID = UUID()
    /// 대시보드 조회 세대. 조직 전환과 새로고침이 겹칠 때 이전 결과를 버린다.
    @ObservationIgnored private var dashboardLoad = UUID()
    @ObservationIgnored private var client: GitHubClient?
    @ObservationIgnored private var followupsMemo = MemoizedValue<FollowupsCacheKey, Followups>()
    @ObservationIgnored private var sidebarProjectsMemo = MemoizedValue<SidebarProjectsCacheKey, [ProjectSummary]>()
    package private(set) var home = HomePreferences()

    // MARK: 인증

    package var hasProjectScope: Bool {
        guard let scopes else { return true } // fine-grained 토큰: 헤더가 없어 알 수 없음
        return scopes.contains { $0 == "project" || $0 == "read:project" }
    }

    package func connectOnLaunch() async {
        guard !started else { return }
        started = true
        await restoreCachedWorkspaceIfPossible()
        await connect()
    }

    /// 저장된 로그인과 캐시가 있으면 네트워크 확인 전에 마지막 화면을 복원한다.
    private func restoreCachedWorkspaceIfPossible() async {
        guard !authDefaults.bool(forKey: "authSignedOut") else { return }
        guard let lastLogin = authDefaults.string(forKey: WorkspaceCacheStore.lastLoginKey), !lastLogin.isEmpty else { return }
        guard await hasStoredCredential() else { return }
        guard let cache = WorkspaceCacheStore.load(login: lastLogin, directory: cacheDirectory) else { return }
        applyCache(cache)
    }

    private func hasStoredCredential() async -> Bool {
        switch authSource {
        case .github:
            guard let githubLogin else { return false }
            return (try? await githubLogin.restore()) != nil
        case .auto, .gh, .pat:
            let source = authSource
            return await Task.detached { Auth.resolve(source) != nil }.value
        }
    }

    private func applyCache(_ cache: WorkspaceCache) {
        login = cache.login
        displayName = cache.displayName
        avatarURL = cache.avatarURL
        authLabel = cache.authLabel
        scopes = cache.scopes
        orgs = cache.orgs.map(\.node)
        projects = cache.projects.map(\.summary)
        repos = cache.repos.map(\.repo)
        dash = cache.dashboard?.dashboard
        projectCache = Dictionary(uniqueKeysWithValues: cache.boards.map { ($0.id, $0.project) })
        boardOrder = cache.boardOrder
        restoredIssues = cache.issues
        loadOrganizationFilter()
        loadIgnoredWarningOrganizations()
        loadSidebarProjectOrder()
        loadHiddenSidebarProjects()
        home = HomePreferences(account: login, defaults: authDefaults)
        if let restored = WorkspaceCacheStore.decodeSection(cache.section) {
            if case let .project(id) = restored, projectCache[id] == nil, !(projects ?? []).contains(where: { $0.id == id }) {
                section = .home
            } else {
                section = restored
            }
        }
        hydratedFromCache = true
        loadClaudeImplementations()
    }

    private func beginConnection() -> UUID {
        client?.invalidate()
        let id = UUID()
        connectionID = id
        reconnectTask?.cancel()
        reconnectTask = nil
        reconnectAt = nil
        authNotices = []
        queuedPull = nil
        queuedPullProject = nil
        pull?.invalidate()
        pull = nil
        pullProject = nil
        closeProjectIssue()
        workflows?.invalidate()
        workflows = nil
        pendingApprovals = []
        pendingApprovalError = nil
        issues?.invalidate()
        issues = nil
        pendingField = [:]
        pendingDates = [:]
        statusErrors = [:]
        projectLoads = [:]
        client = nil
        refreshID = UUID()
        dashboardLoad = UUID()
        isRefreshing = false
        // 연결 안 됨 상태에서 다시 시도할 때는 띠를 유지하고 '연결 중' 화면으로 바꾸지 않는다.
        // 캐시로 이미 화면을 보여 주는 동안에도 전체 화면 확인 중으로 되돌리지 않는다.
        if case .disconnected = auth {} else if showsCachedWorkspace {} else { auth = .checking }
        return id
    }

    private func reporter(for connection: UUID) -> @Sendable (AuthEvent) -> Void {
        { [weak self] event in
            Task { @MainActor in self?.record(event, connection: connection) }
        }
    }

    private func record(_ event: AuthEvent, connection: UUID) {
        guard connection == connectionID else { return }
        if authNotices.insert(event).inserted {
            AuthLog.notice("notice shown: \(String(describing: event)) source=\(authSource.rawValue)")
        }
    }

    package func dismissAuthNotice(_ event: AuthEvent) {
        authNotices.remove(event)
    }

    private func captureScreen() -> Screen {
        Screen(section: section, origin: issueOrigin, repo: selectedRepo,
               issueFilter: issues?.filter, issueID: issues?.selectedID, pull: pull?.target ?? queuedPull)
    }

    private func activate(_ base: GitHubClient, label: String, who: WhoAmI, restoring screen: Screen? = nil) async {
        let id = connectionID
        let client = base.reporting(to: reporter(for: id))
        githubLogin?.observe(authSource == .github ? reporter(for: id) : nil)
        // 같은 계정으로 다시 로그인하면 보던 화면을 유지한다 (#91). 데이터는 그래도 새로 받는다.
        let keep = who.login == login ? screen : nil
        let sameAccount = who.login == login && !login.isEmpty
        // 시작 직후 캐시 복원 뒤에만 목록을 유지한 채 다시 읽는다. 이후 재연결은 이전처럼 비우고 새로 받는다.
        let preserve = sameAccount && hydratedFromCache && lastRefresh == nil
        let keptSection = section
        let keptIssues = preserve ? currentIssueSnapshot() : nil
        if !sameAccount {
            if !login.isEmpty { clearAccountCache(login) }
            resetAccountData()
        } else if !preserve {
            resetAccountData()
        }
        self.client = client
        login = who.login
        loadClaudeImplementations()
        displayName = who.name
        avatarURL = who.avatarURL
        loadOrganizationFilter()
        loadIgnoredWarningOrganizations()
        loadSidebarProjectOrder()
        loadHiddenSidebarProjects()
        home = HomePreferences(account: login, defaults: authDefaults)
        workflows = WorkflowActions(client: client)
        let issues = makeIssueWorkspace(client: client, login: who.login, connection: id)
        issues.organization = organizationFilter.selectedOrganization
        if let keptIssues { issues.restoreCachedList(rows: keptIssues.rows.map(\.issue), more: keptIssues.more, filter: keptIssues.filter) }
        self.issues = issues
        scopes = who.scopes
        authLabel = label
        if preserve { section = keptSection }
        if let keep {
            section = keep.section
            issueOrigin = keep.origin
            selectedRepo = keep.repo
            if let filter = keep.issueFilter { issues.filter = filter }
        }
        reconnectAttempts = 0
        auth = .ready
        // auth가 ready가 된 뒤 refreshAll이 끝나기 전에 화면이 ready를 볼 수 있다.
        // 재연결 표시는 연결이 확인된 시점에 바로 끈다.
        if id == connectionID { reconnecting = false }
        rememberLogin(who.login)
        if let keep {
            if let target = keep.pull { presentPull(target) }
            if let issueID = keep.issueID { Task { await issues.show(issueID) } }
        }
        await refreshAll()
        if case let .project(projectID) = section {
            _ = await loadProject(projectID, force: true)
        }
        scheduleCacheSave()
    }

    private func makeIssueWorkspace(client: GitHubClient, login: String, connection: UUID) -> IssueWorkspace {
        IssueWorkspace(client: client, login: login, onIssueSaved: { [weak self] issueID in
            Task { await self?.refreshContainingProjects(issueID, connection: connection) }
        }, onListLoaded: { [weak self] in
            self?.scheduleCacheSave()
        })
    }

    private func currentIssueSnapshot() -> CachedIssuePage? {
        if let issues, !issues.rows.isEmpty || issues.loaded {
            return CachedIssuePage(rows: issues.rows, more: issues.more, filter: issues.filter, organization: issues.organization)
        }
        return restoredIssues
    }

    private func attachCachedIssuesIfNeeded(_ client: GitHubClient) {
        guard issues == nil, !login.isEmpty else { return }
        let workspace = makeIssueWorkspace(client: client, login: login, connection: connectionID)
        workspace.organization = organizationFilter.selectedOrganization
        if let page = restoredIssues {
            workspace.organization = page.organization ?? workspace.organization
            workspace.restoreCachedList(rows: page.rows.map(\.issue), more: page.more, filter: page.filter)
        }
        issues = workspace
    }

    private func resolved(_ source: AuthSource) async throws -> (GitHubClient, String)? {
        if source == .github {
            guard authDefaults.string(forKey: "authSource") == source.rawValue else { return nil }
            guard let githubLogin else { throw GitHubLoginError.notConfigured }
            // 시작 직후의 선제 갱신에서 키체인 저장이 실패해도 알림을 받도록 먼저 등록한다.
            githubLogin.observe(reporter(for: connectionID))
            return try await githubLogin.restore().map { ($0, source.label) }
        }
        return await Task.detached { Auth.resolve(source) }.value.map { (GitHubClient(token: $0.token), $0.label) }
    }

    package func connect(resolve: ((AuthSource) async -> (GitHubClient, String)?)? = nil) async {
        guard !signIn.busy else { return }
        signIn = .idle
        if authDefaults.bool(forKey: "authSignedOut") {
            _ = beginConnection()
            resetAccountData()
            reconnectAttempts = 0
            auth = .missing("")
            return
        }
        if case .disconnected = auth { reconnecting = true }
        let id = beginConnection()
        defer { if id == connectionID { reconnecting = false } }
        let src = authSource
        do {
            let resolved: (GitHubClient, String)?
            if let resolve { resolved = await resolve(src) }
            else { resolved = try await self.resolved(src) }
            guard id == connectionID else { return }
            guard let (client, label) = resolved else {
                clearHydratedWorkspace()
                resetAccountData()
                reconnectAttempts = 0
                AuthLog.info("connect: no stored credential (source=\(src.rawValue))")
                switch src {
                case .github, .auto: auth = .missing("")
                case .pat: auth = .missing(L10n.t("저장한 토큰을 불러올 수 없습니다."))
                case .gh: auth = .missing(L10n.t("gh 로그인을 찾지 못했습니다. 터미널에서 gh auth login을 실행해 주세요."))
                }
                return
            }
            attachCachedIssuesIfNeeded(client)
            let who = try await client.whoami()
            guard id == connectionID else { return }
            AuthLog.info("connect ok: source=\(src.rawValue) login=\(who.login) scopes=\(who.scopes.map { "\($0.count)" } ?? "n/a")")
            await activate(client, label: label, who: who)
        } catch {
            guard id == connectionID else { return }
            if LoadCancellation.shouldIgnore(error) { return }
            if Self.rejectsToken(error) {
                // 토큰 거부(갱신·재확인 뒤에도 401)나 로그인 불가: 로그인 화면으로 간다.
                if !login.isEmpty { clearAccountCache(login) }
                clearHydratedWorkspace()
                resetAccountData()
                reconnectAttempts = 0
                AuthLog.error("connect failed, sign-in needed: source=\(src.rawValue) reason=\(AuthLog.describe(error))")
                auth = .missing(error.localizedDescription)
            } else {
                // 네트워크·GitHub 일시 오류: 로그인 상태를 유지하고 자동으로 다시 시도한다 (#91).
                if !showsCachedWorkspace { resetAccountData() }
                let delay = Self.reconnectDelay(after: reconnectAttempts)
                reconnectAttempts += 1
                AuthLog.error("connect failed, keeping session: source=\(src.rawValue) attempt=\(reconnectAttempts) "
                              + "retryIn=\(delay.components.seconds)s reason=\(AuthLog.describe(error))")
                auth = .disconnected(error.localizedDescription)
                scheduleReconnect(id, after: delay)
            }
        }
    }

    private func scheduleReconnect(_ id: UUID, after delay: Duration) {
        reconnectTask?.cancel()
        reconnectAt = Date().addingTimeInterval(TimeInterval(delay.components.seconds))
        let sleep = reconnectSleep
        reconnectTask = Task { [weak self] in
            do { try await sleep(delay) } catch { return }
            guard let self, self.connectionID == id, !self.signIn.busy, case .disconnected = self.auth else { return }
            // 지금 실행 중인 이 작업을 beginConnection이 취소하지 않도록 먼저 손에서 놓는다.
            self.reconnectTask = nil
            await self.connect()
        }
    }

    package func startGitHubLogin() {
        guard !signIn.busy, auth != .checking else { return }
        guard let githubLogin else {
            signIn = .failed(GitHubLoginError.notConfigured.localizedDescription)
            return
        }
        let id = UUID()
        attempt = id
        signIn = .requesting
        signInTask = Task {
            do {
                let candidate = try await githubLogin.flow.authorize { prompt in
                    guard self.attempt == id else { return }
                    self.signIn = .waiting(prompt)
                }
                try Task.checkCancellation()
                guard attempt == id else { return }
                signIn = .verifying
                let (client, who) = try await githubLogin.verifyAndSave(candidate)
                await useConnection(.github, client: client, who: who, label: AuthSource.github.label)
            } catch {
                guard attempt == id else { return }
                signInTask = nil
                if LoadCancellation.shouldIgnore(error) {
                    signIn = .idle
                    return
                }
                signIn = .failed((error as? GitHubLoginError ?? .unavailable).localizedDescription)
            }
        }
    }

    package func openGitHubVerification(for prompt: GitHubDeviceFlow.Prompt, open: (URL) -> Void) {
        guard case .waiting(let active) = signIn, active == prompt else { return }
        guard active.expires > Date() else {
            cancelGitHubLogin()
            signIn = .failed(GitHubLoginError.expired.localizedDescription)
            return
        }
        _ = copyDeviceCode(active)
        open(GitHubDeviceFlow.verificationURL)
    }

    /// 기기 코드를 클립보드에 복사한다. 일시·민감 표시와 이 Mac 전용으로 복사하고,
    /// 앱을 끝낼 때 지운다. 코드가 표시될 때 자동으로 복사하지는 않는다.
    @discardableResult
    package func copyDeviceCode(_ prompt: GitHubDeviceFlow.Prompt) -> Bool {
        let clipboard = deviceClipboard ?? DeviceCodeClipboard(board: .general)
        deviceClipboard = clipboard
        copyNoticeTask?.cancel()
        let copied = clipboard.copy(prompt)
        deviceCodeCopied = copied
        if copied {
            copyNoticeTask = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(3)) } catch { return }
                self?.deviceCodeCopied = nil
            }
        }
        return copied
    }

    /// 이 Mac의 연결을 끊는다. GitHub 로그인은 키체인 토큰을 지우고, PAT는 `deletePATToken`일 때만 지운다.
    /// gh CLI 로그인은 터미널의 로그인을 건드리지 않는다. 계정별 로컬 설정은 그대로 둔다.
    package func logout(deletePATToken: Bool = false) async {
        signInTask?.cancel()
        signInTask = nil
        attempt = UUID()
        signIn = .idle
        _ = beginConnection()
        if authSource == .github { await githubLogin?.clear() }
        if deletePATToken { Auth.deletePAT() }
        if !login.isEmpty { clearAccountCache(login) }
        clearHydratedWorkspace()
        resetAccountData()
        authDefaults.set(true, forKey: "authSignedOut")
        authDefaults.removeObject(forKey: WorkspaceCacheStore.lastLoginKey)
        auth = .missing("")
    }

    /// 현재 로그인을 지우고 GitHub 웹 로그인으로 다른 계정에 로그인한다.
    package func switchGitHubAccount() async {
        await logout(deletePATToken: true)
        startGitHubLogin()
    }

    package func cancelGitHubLogin() {
        guard let signInTask, signIn != .verifying else { return }
        attempt = UUID()
        signInTask.cancel()
        self.signInTask = nil
        signIn = .idle
    }

    private func useConnection(_ source: AuthSource, client: GitHubClient, who: WhoAmI, label: String) async {
        let screen = captureScreen()
        authSource = source
        authDefaults.set(source.rawValue, forKey: "authSource")
        authDefaults.set(false, forKey: "authSignedOut")
        signInTask = nil
        signIn = .idle
        _ = beginConnection()
        await activate(client, label: label, who: who, restoring: screen)
    }

    package func useAlternative(_ source: AuthSource, newPAT: String? = nil,
                        resolveToken: @escaping @Sendable (AuthSource) -> ResolvedToken? = { Auth.resolve($0) },
                        makeClient: (String) -> GitHubClient = { GitHubClient(token: $0) },
                        persist: @escaping @Sendable (String) -> Bool = { Auth.savePAT($0) }) async {
        guard !signIn.busy, auth != .checking, source == .pat || source == .gh else { return }
        signIn = .verifying
        do {
            let value = source == .pat ? newPAT?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
            let result: ResolvedToken?
            if let value {
                guard !value.isEmpty else { signIn = .idle; return }
                result = ResolvedToken(token: value, label: "저장한 토큰")
            } else {
                result = await Task.detached { resolveToken(source) }.value
            }
            guard let result else {
                signIn = .failed(source == .gh ? L10n.t("터미널에서 gh auth login을 실행한 뒤 다시 연결해 주세요.") : L10n.t("저장한 토큰을 불러올 수 없습니다."))
                return
            }
            let client = makeClient(result.token)
            let who = try await client.whoami()
            if let value {
                guard await Task.detached(operation: { persist(value) }).value else { throw GitHubLoginError.keychain }
            }
            await useConnection(source, client: client, who: who, label: result.label)
        } catch {
            if LoadCancellation.shouldIgnore(error) {
                signIn = .idle
                return
            }
            signIn = .failed(error.localizedDescription)
        }
    }

    /// 계정이 바뀌면 앞 계정의 데이터와 화면 선택을 모두 비운다.
    package var visibleProjects: [ProjectSummary] {
        (projects ?? []).filter { OrganizationFilter.matches(organizationFilter, owner: $0.owner) }
    }

    /// 조직 필터를 적용한 뒤 저장한 사이드바 순서로 열린 프로젝트를 정렬한다.
    /// 숨긴 프로젝트는 기본으로 빼고, [숨긴 프로젝트 보기]를 켜면 같은 순서에 다시 넣는다.
    package var orderedSidebarProjects: [ProjectSummary] {
        let key = SidebarProjectsCacheKey.make(
            projects: projects, filter: organizationFilter, order: sidebarProjectOrder,
            hidden: hiddenSidebarProjectIDs, showHidden: showHiddenSidebarProjects)
        return sidebarProjectsMemo.value(for: key) {
            SidebarProjects.orderedOpen(
                projects: projects ?? [], filter: organizationFilter, savedOrder: sidebarProjectOrder,
                hiddenIDs: hiddenSidebarProjectIDs, showHidden: showHiddenSidebarProjects)
        }
    }

    package var hiddenSidebarProjects: [ProjectSummary] {
        let hidden = Set(hiddenSidebarProjectIDs)
        return visibleProjects.filter { !$0.closed && hidden.contains($0.id) }
    }

    package var hiddenSidebarProjectCount: Int { hiddenSidebarProjects.count }

    package func isSidebarProjectHidden(_ id: String) -> Bool {
        hiddenSidebarProjectIDs.contains(id)
    }

    package func moveSidebarProject(id: String, onto destinationID: String) {
        let visible = orderedSidebarProjects.map(\.id)
        guard let from = visible.firstIndex(of: id), let to = visible.firstIndex(of: destinationID) else { return }
        let reordered = SidebarOrder.move(visible, from: from, to: to)
        let allOpen = (projects ?? []).filter { !$0.closed }.map(\.id)
        let global = SidebarOrder.restore(saved: sidebarProjectOrder, current: allOpen)
        sidebarProjectOrder = SidebarOrder.applyVisibleOrder(global: global, visible: reordered)
        saveSidebarProjectOrder()
    }

    package func moveSidebarProject(id: String, by delta: Int) {
        let visible = orderedSidebarProjects.map(\.id)
        guard let from = visible.firstIndex(of: id) else { return }
        let to = from + delta
        guard visible.indices.contains(to) else { return }
        moveSidebarProject(id: id, onto: visible[to])
    }

    package func hideSidebarProject(_ id: String) {
        guard !hiddenSidebarProjectIDs.contains(id) else { return }
        hiddenSidebarProjectIDs.append(id)
        saveHiddenSidebarProjects()
    }

    package func unhideSidebarProject(_ id: String) {
        hiddenSidebarProjectIDs.removeAll { $0 == id }
        if hiddenSidebarProjectIDs.isEmpty { showHiddenSidebarProjects = false }
        saveHiddenSidebarProjects()
    }

    package func unhideAllSidebarProjects() {
        hiddenSidebarProjectIDs = []
        showHiddenSidebarProjects = false
        saveHiddenSidebarProjects()
    }

    package func reconcileSidebarProjectOrder() {
        guard let projects else { return }
        let closed = Set(projects.filter(\.closed).map(\.id))
        let openIDs = projects.filter { !$0.closed }.map(\.id)
        let kept = SidebarOrder.removingClosed(saved: sidebarProjectOrder, closedIDs: closed)
        sidebarProjectOrder = SidebarOrder.restore(saved: kept, current: openIDs)
        saveSidebarProjectOrder()
    }

    private func loadSidebarProjectOrder() {
        sidebarProjectOrder = SidebarOrderStore.loadProjects(account: login, defaults: authDefaults)
    }

    private func saveSidebarProjectOrder() {
        SidebarOrderStore.saveProjects(sidebarProjectOrder, account: login, defaults: authDefaults)
    }

    private func loadHiddenSidebarProjects() {
        hiddenSidebarProjectIDs = SidebarHiddenStore.loadProjects(account: login, defaults: authDefaults)
        showHiddenSidebarProjects = false
    }

    private func saveHiddenSidebarProjects() {
        SidebarHiddenStore.saveProjects(hiddenSidebarProjectIDs, account: login, defaults: authDefaults)
    }

    package var visibleRepos: [Repo] {
        (repos ?? []).filter { OrganizationFilter.matches(organizationFilter, owner: $0.owner) }
    }

    private func organizationFilterKey() -> String {
        "selectedOrganization.\(login.lowercased())"
    }

    private func loadOrganizationFilter() {
        organizationFilter = authDefaults.string(forKey: organizationFilterKey()).map(OrganizationFilter.organization) ?? .all
    }

    private func saveOrganizationFilter() {
        if let name = organizationFilter.selectedOrganization {
            authDefaults.set(name, forKey: organizationFilterKey())
        } else {
            authDefaults.removeObject(forKey: organizationFilterKey())
        }
    }

    package func selectOrganization(_ filter: OrganizationFilter) {
        guard filter != organizationFilter else { return }
        organizationFilter = filter
        saveOrganizationFilter()
        if let issues {
            issues.organization = filter.selectedOrganization
            Task { await issues.load() }
        }
        if client != nil { Task { await loadDashboard(connectionID) } }
    }

    private func resetAccountData() {
        organizationFilter = .all
        sidebarProjectOrder = []
        hiddenSidebarProjectIDs = []
        showHiddenSidebarProjects = false
        pendingNewProjectItem = nil
        referenceWarnings = []
        restrictionMessages = []
        projectMessages = []
        ignoredWarningOrganizations = []
        home = HomePreferences()
        login = ""
        displayName = nil
        avatarURL = nil
        authLabel = ""
        scopes = nil
        repos = nil
        reposError = nil
        repoNotices = []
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
        pullProject = nil
        closeProjectIssue()
        dismissCommandPalette()
        section = .home
        lastRefresh = nil
        boardOrder = []
        restoredIssues = nil
        claudeImplementations = [:]
        claudeLaunchingIssueIDs = []
        claudeLaunchErrors = [:]
        claudeSettingsChoiceIssueIDs = []
        claudeUnconfirmedIssueIDs = []
        claudeImplementationRevision += 1
    }

    private func rememberLogin(_ login: String) {
        authDefaults.set(login, forKey: WorkspaceCacheStore.lastLoginKey)
    }

    private func rememberBoard(_ id: String) {
        boardOrder.removeAll { $0 == id }
        boardOrder.append(id)
        if boardOrder.count > WorkspaceCacheStore.maxBoards {
            let evicted = boardOrder.prefix(boardOrder.count - WorkspaceCacheStore.maxBoards)
            for old in evicted where projectCache[old] != nil && old != currentProjectID {
                // 디스크에는 최근 보드만 남기고, 메모리 캐시는 화면이 쓰는 동안 유지한다.
            }
            boardOrder = Array(boardOrder.suffix(WorkspaceCacheStore.maxBoards))
        }
    }

    private var currentProjectID: String? {
        if case let .project(id) = section { return id }
        return nil
    }

    private func currentCacheSnapshot() -> WorkspaceCache? {
        guard !login.isEmpty else { return nil }
        let boards = boardOrder.compactMap { projectCache[$0] }.map(CachedProject.init)
        return WorkspaceCache(
            login: login,
            displayName: displayName,
            avatarURL: avatarURL,
            authLabel: authLabel,
            scopes: scopes,
            orgs: orgs.map(CachedOrg.init),
            projects: (projects ?? []).map(CachedProjectSummary.init),
            repos: (repos ?? []).map(CachedRepo.init),
            dashboard: dash.map(CachedDashboard.init),
            boards: boards,
            boardOrder: boardOrder,
            issues: currentIssueSnapshot(),
            section: WorkspaceCacheStore.encodeSection(section)
        )
    }

    private func scheduleCacheSave() {
        guard !login.isEmpty, auth != .missing("") else { return }
        if case .missing = auth { return }
        cacheSaveTask?.cancel()
        cacheSaveTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            self?.persistCacheNow()
        }
    }

    private func persistCacheNow() {
        guard let cache = currentCacheSnapshot() else { return }
        let directory = cacheDirectory
        cacheWriteTask = Task.detached {
            WorkspaceCacheStore.save(cache, directory: directory)
        }
    }

    /// 테스트가 디스크 기록을 기다릴 때 쓴다.
    package func flushWorkspaceCache() async {
        cacheSaveTask?.cancel()
        persistCacheNow()
        await cacheWriteTask?.value
    }

    private func clearAccountCache(_ login: String) {
        cacheSaveTask?.cancel()
        WorkspaceCacheStore.delete(login: login, directory: cacheDirectory)
    }

    private func clearHydratedWorkspace() {
        hydratedFromCache = false
        restoredIssues = nil
        boardOrder = []
    }

    // MARK: 명령 팔레트 (#129)

    package var commandPaletteItems: [CommandPaletteItem] {
        var works: [Work] = []
        if let dash {
            works += dash.review.items + dash.mine.items + dash.assigned.items
        }
        var projectItems: [(project: Project, item: PItem)] = []
        for project in projectCache.values {
            for item in project.items {
                projectItems.append((project, item))
            }
        }
        return CommandPalette.collect(
            issues: issues?.rows ?? [],
            works: works,
            projectItems: projectItems
        )
    }

    package var commandPaletteResults: [CommandPaletteItem] {
        CommandPalette.results(
            items: commandPaletteItems,
            query: commandPaletteQuery,
            organization: organizationFilter.selectedOrganization
        )
    }

    package func toggleCommandPalette() {
        if commandPalettePresented {
            dismissCommandPalette()
        } else {
            presentCommandPalette()
        }
    }

    package func presentCommandPalette() {
        commandPaletteQuery = ""
        commandPalettePresented = true
    }

    package func dismissCommandPalette() {
        commandPalettePresented = false
        commandPaletteQuery = ""
    }

    package func openCommandPaletteItem(_ item: CommandPaletteItem) {
        dismissCommandPalette()
        closePresentedItemsForPalette()
        if let ref = item.followRef {
            openProjectItem(ref)
            return
        }
        switch item.kind {
        case .pr:
            var work = Work(placeholder: item.workID, title: item.title, kind: .pr)
            work.repo = item.repo
            work.number = item.number
            work.state = item.state
            openPull(work)
        case .issue:
            if let repo = item.repo {
                openIssues(repo: repo, issueID: item.workID)
            }
        case .draft, .hidden:
            break
        }
    }

    /// 팔레트에서 다른 항목을 열 때 이미 떠 있는 상세 시트를 닫아 새 시트가 열리게 한다.
    private func closePresentedItemsForPalette() {
        if pull != nil {
            pull?.invalidate()
            pull = nil
            pullProject = nil
        }
        if projectIssue != nil { closeProjectIssue() }
        if openItem != nil { openItem = nil }
    }

    // MARK: 참고용 경고

    package var githubClientID: String? {
        Bundle.main.object(forInfoDictionaryKey: "GitDeskGitHubClientID") as? String
    }

    private func ignoredWarningOrganizationsKey() -> String {
        "ignoredWarningOrganizations.\(login.lowercased())"
    }

    private func loadIgnoredWarningOrganizations() {
        ignoredWarningOrganizations = Set(authDefaults.stringArray(forKey: ignoredWarningOrganizationsKey()) ?? [])
        refreshReferenceWarnings()
    }

    private func saveIgnoredWarningOrganizations() {
        authDefaults.set(Array(ignoredWarningOrganizations).sorted(), forKey: ignoredWarningOrganizationsKey())
    }

    /// 새로고침이 끝나면 접근 제한 경고를 배너용 목록에서 빼고 모서리 표시용으로 모은다.
    /// 같은 조직의 오류는 LoadWarning.make가 한 줄로 묶는다.
    private func applyLoadWarningClassification() {
        let sources = projectMessages + warnings + repoNotices
        restrictionMessages = sources.filter(LoadWarning.isAccessRestriction)
        warnings = uniqueNonRestriction(warnings)
        repoNotices = uniqueNonRestriction(repoNotices)
        refreshReferenceWarnings()
    }

    private func uniqueNonRestriction(_ messages: [String]) -> [String] {
        var seen = Set<String>()
        return messages.filter { !LoadWarning.isAccessRestriction($0) && seen.insert($0).inserted }
    }

    private func refreshReferenceWarnings() {
        referenceWarnings = LoadWarning.make(from: restrictionMessages, ignoredOrganizations: ignoredWarningOrganizations)
    }

    package func ignoreOrganization(_ name: String) {
        ignoredWarningOrganizations.insert(name)
        saveIgnoredWarningOrganizations()
        refreshReferenceWarnings()
    }

    package func restoreIgnoredOrganization(_ name: String) {
        ignoredWarningOrganizations.remove(name)
        saveIgnoredWarningOrganizations()
        refreshReferenceWarnings()
    }

    package func restoreIgnoredOrganizations() {
        ignoredWarningOrganizations = []
        saveIgnoredWarningOrganizations()
        refreshReferenceWarnings()
    }

    // MARK: 불러오기

    package func refreshAll() async {
        guard let c = client, !isRefreshing else { return }
        isRefreshing = true
        let id = connectionID
        let refresh = UUID()
        refreshID = refresh
        defer { if id == connectionID, refreshID == refresh { isRefreshing = false } }
        warnings = []
        repoNotices = []
        async let dashboard: Void = loadDashboard(id)
        async let issueRefresh: Void = refreshIssues(id)
        async let viewerRepos = loadViewerRepos(id)
        let memberships: [OrgNode]
        do {
            let (d, w): (ViewerData, [String]) = try await c.graphQL(Q.viewer)
            guard isCurrentRefresh(id, refresh) else { return }
            // login은 연결할 때 확인한 계정(who.login)으로 고정한다. 새로고침 응답으로 덮어쓰면
            // 다시 로그인할 때 계정이 바뀌었는지를 activate가 잘못 판단할 수 있다 (#91).
            memberships = d.viewer.organizations?.list ?? []
            warnings += w
        } catch {
            guard isCurrentRefresh(id, refresh) else { return }
            if LoadCancellation.shouldIgnore(error) { return }
            memberships = []
            warnings.append(error.localizedDescription)
        }
        let mine = await viewerRepos
        guard isCurrentRefresh(id, refresh) else { return }
        // 개인 저장소 조회가 취소되면 조직 조회로 넘어가 부분 목록을 쓰지 않는다.
        if mine == nil, reposError == nil { return }
        let owners = mine?.repos.compactMap { $0.owner.__typename == "Organization" ? $0.owner.login : nil } ?? []
        async let projectRefresh: Void = loadProjects(id, memberships: memberships, owners: owners, incomplete: mine?.incomplete ?? true)
        async let repoRefresh: Bool = loadRepos(id, mine: mine, memberships: memberships)
        let (_, _, loadedRepos, _) = await (dashboard, projectRefresh, repoRefresh, issueRefresh)
        guard isCurrentRefresh(id, refresh), loadedRepos else { return }
        if case let .organization(name) = organizationFilter, name != login, !orgs.contains(where: { $0.login == name }) {
            organizationFilter = .all
            saveOrganizationFilter()
            issues?.organization = nil
        }
        applyLoadWarningClassification()
        lastRefresh = Date()
        scheduleCacheSave()
    }

    private func refreshIssues(_ id: UUID) async {
        guard id == connectionID, section == .issues, let issues, !issues.loading else { return }
        await issues.refresh()
    }

    private func isCurrentRefresh(_ connection: UUID, _ refresh: UUID) -> Bool {
        connection == connectionID && refresh == refreshID && !Task.isCancelled
    }

    private func loadDashboard(_ id: UUID) async {
        guard id == connectionID else { return }
        guard let c = client else { return }
        let request = UUID()
        dashboardLoad = request
        dashError = nil
        let me = login
        do {
            let scope: String
            switch organizationFilter {
            case .all: scope = ""
            case let .organization(name): scope = name == me ? "user:\(name) " : "org:\(name) "
            }
            let review = scope + "is:open is:pr review-requested:\(me) archived:false sort:updated-desc"
            let mine = scope + "is:open is:pr author:\(me) archived:false sort:updated-desc"
            let assigned = scope + "is:open is:issue assignee:\(me) archived:false sort:updated-desc"
            let (d, errors): (DashData, [String]) = try await c.graphQL(Q.dashboard, [
                "a": review, "b": mine, "c": assigned
            ])
            guard id == connectionID, dashboardLoad == request, !Task.isCancelled else { return }
            async let a = c.searchPages(d.review, query: review)
            async let b = c.searchPages(d.mine, query: mine)
            async let r = c.searchPages(d.assigned, query: assigned)
            let (reviews, authored, work) = try await (a, b, r)
            guard id == connectionID, dashboardLoad == request, !Task.isCancelled else { return }
            warnings += errors + reviews.1 + authored.1 + work.1
            dash = Dashboard(review: reviews.0, mine: authored.0, assigned: work.0)
        } catch {
            guard id == connectionID, dashboardLoad == request else { return }
            if LoadCancellation.shouldIgnore(error) { return }
            dashError = error.localizedDescription
            if dash == nil { dash = Dashboard(review: .init(count: 0, items: []), mine: .init(count: 0, items: []), assigned: .init(count: 0, items: [])) }
        }
    }

    private typealias RepositoryPages = (repos: [RepoNode], incomplete: Bool, failures: [String])

    private func pageAll<T: Decodable & Sendable>(_ query: String, _ vars: [String: Any], _ pick: (T) -> Conn<RepoSlot>?) async throws -> RepositoryPages {
        guard let c = client else { throw CancellationError() }
        let id = connectionID
        var out: [RepoNode] = []
        var incomplete = false
        var failures: [String] = []
        var after: Any = NSNull()
        var cursors = Set<String>()
        while true {
            try Task.checkCancellation()
            var v = vars
            v["after"] = after
            let (d, errors): (T, [String]) = try await c.graphQL(query, v)
            guard id == connectionID, !Task.isCancelled else { throw CancellationError() }
            warnings += errors
            guard let conn = pick(d) else { return (out, true, failures) }
            let rows = conn.list.compactMap(\.value)
            failures += conn.list.compactMap(\.failure)
            if !errors.isEmpty || conn.nodes?.count != rows.count { incomplete = true }
            out += rows
            guard let cursor = try conn.pageInfo?.next(seen: &cursors) else { break }
            after = cursor
        }
        return (out, incomplete, failures)
    }

    private func loadViewerRepos(_ id: UUID) async -> RepositoryPages? {
        guard id == connectionID, !Task.isCancelled else { return nil }
        reposError = nil
        do {
            return try await pageAll(Q.viewerRepos, [:]) { (d: ViewerReposData) in d.viewer.repositories }
        } catch {
            guard id == connectionID else { return nil }
            if LoadCancellation.shouldIgnore(error) { return nil }
            reposError = error.localizedDescription
            repoNotices.append(L10n.myReposFailed(error.localizedDescription))
            return nil
        }
    }

    private func loadRepos(_ id: UUID, mine: RepositoryPages?, memberships: [OrgNode]) async -> Bool {
        guard id == connectionID, !Task.isCancelled else { return false }
        var seen: [String: RepoNode] = [:]
        var incomplete = mine?.incomplete == true
        var failures = mine?.failures ?? []
        for r in mine?.repos ?? [] { seen[r.nameWithOwner] = r }
        for o in memberships {
            do {
                let list = try await pageAll(Q.orgRepos, ["o": o.login]) { (d: OrgReposData) in d.organization?.repositories }
                guard id == connectionID, !Task.isCancelled else { return false }
                for r in list.repos { seen[r.nameWithOwner] = r }
                if list.incomplete { incomplete = true }
                failures += list.failures
            } catch {
                guard id == connectionID else { return false }
                if LoadCancellation.shouldIgnore(error) { return false }
                warnings.append(L10n.orgReposFailed(org: o.login, error: error.localizedDescription))
                repoNotices.append(L10n.orgReposFailed(org: o.login, error: error.localizedDescription))
            }
        }
        guard id == connectionID, !Task.isCancelled else { return false }
        if let first = failures.first {
            repoNotices.append(L10n.t("저장소 정보를 읽지 못했습니다: ") + first + (failures.count > 1 ? L10n.moreFailures(failures.count - 1) : ""))
        } else if incomplete {
            repoNotices.append(L10n.t("일부 저장소 정보를 GitHub에서 받지 못했습니다."))
        }
        if mine != nil || !seen.isEmpty || repos == nil {
            let loaded = seen.values.map(Repo.init).sorted { ($0.pushed ?? .distantPast) > ($1.pushed ?? .distantPast) }
            home.reconcileRepositories(loaded)
            if let rename = home.repositoryRename, let selectedRepo {
                self.selectedRepo = rename.resolve(selectedRepo)
            }
            repos = loaded
        }
        return true
    }

    private func loadProjects(_ id: UUID, memberships: [OrgNode], owners: [String], incomplete: Bool) async {
        guard id == connectionID else { return }
        guard let c = client else { return }
        projectsError = nil
        let hasOAuthScopes = !(scopes ?? []).isEmpty
        do {
            let (list, discovered, messages) = try await c.projectSummaries(
                login: login, memberships: memberships, repositoryOwners: owners,
                checkMetadata: incomplete || (!hasOAuthScopes && owners.isEmpty)
            )
            guard id == connectionID, !Task.isCancelled else { return }
            orgs = discovered
            projectMessages = messages
            projectsError = messages.first(where: { !LoadWarning.isAccessRestriction($0) })
                .map { L10n.projectsPartial($0) }
            projects = list
            reconcileSidebarProjectOrder()
            let accessible = Set(list.map(\.id))
            projectCache = projectCache.filter { accessible.contains($0.key) }
            projectErrors = projectErrors.filter { accessible.contains($0.key) }
            if let ref = openItem, !accessible.contains(ref.project.id) { openItem = nil }
            if let session = projectIssue, !accessible.contains(session.project.project.id) { closeProjectIssue() }
            if let ref = pullProject, !accessible.contains(ref.project.id) { pullProject = nil }
            if case let .project(selected) = section, !accessible.contains(selected) { section = .home }
        } catch {
            guard id == connectionID else { return }
            if LoadCancellation.shouldIgnore(error) { return }
            let ge = error as? GitHubError
            let hint = hasOAuthScopes ? L10n.t(" 프로젝트 읽기 권한(read:project)이 필요합니다.") : L10n.t(" 조직 Projects 읽기 권한을 확인해 주세요.")
            projectsError = error.localizedDescription + ((ge?.isScopeProblem ?? false) ? hint : "")
            if projects == nil { projects = [] }
            return
        }
        var ids = (projects ?? []).filter { !$0.closed }.map(\.id)
        if case let .project(selected) = section, let index = ids.firstIndex(of: selected) {
            ids.insert(ids.remove(at: index), at: 0)
        }
        await withTaskGroup(of: Void.self) { group in
            for (index, projectID) in ids.enumerated() {
                if index >= 3 { await group.next() }
                guard id == connectionID, !Task.isCancelled else { group.cancelAll(); break }
                group.addTask { @MainActor in
                    guard id == self.connectionID, !Task.isCancelled else { return }
                    await self.loadProject(projectID, force: true)
                }
            }
        }
    }

    @discardableResult
    package func loadProject(_ id: String, force: Bool = false) async -> Project? {
        if pendingField[id] != nil || pendingDates[id] != nil || projectLoads[id] != nil { return projectCache[id] }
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
            var access = ProjectCardAccess()
            var first: ProjectDetailNode?
            var items: [ItemNode] = []
            var after: Any = NSNull()
            var cursors = Set<String>()
            var seen = Set<String>()
            while true {
                try Task.checkCancellation()
                let (d, errors): (NodeData<ProjectDetailNode>, [GQLErrorItem]) = try await c.graphQLResult(Q.projectDetail, ["id": id, "after": after])
                guard projectLoads[id] == request else { return nil }
                guard let p = d.node, p.id == id else { throw GitHubError.graphQL(errors.first?.message ?? L10n.t("프로젝트를 찾지 못했습니다")) }
                let pageError = access.inspect(p.items, errors: errors)
                warning = warning ?? pageError
                if first == nil { first = p }
                if p.fields.pageInfo?.hasNextPage == true || p.items.list.contains(where: { $0.fieldValues.pageInfo?.hasNextPage == true }) {
                    warning = warning ?? L10n.t("필드가 100개를 초과해 일부 값이 표시되지 않습니다.")
                }
                if p.items.nodes?.contains(where: { $0 == nil }) == true {
                    warning = warning ?? L10n.t("일부 카드에 접근할 수 없습니다.")
                }
                items += p.items.list.filter { seen.insert($0.id).inserted }
                guard let cursor = try p.items.pageInfo?.next(seen: &cursors) else { break }
                after = cursor
            }
            guard let f = first else { throw GitHubError.graphQL(L10n.t("프로젝트를 찾지 못했습니다")) }
            let fields = f.fields.list.compactMap { n -> PField? in
                guard let id = n.id, let name = n.name else { return nil }
                return PField(id: id, name: name, dataType: n.dataType ?? "", options: n.options ?? [],
                              iterations: n.iterationOptions)
            }
            let p = Project(id: f.id, number: f.number, title: f.title, desc: f.shortDescription ?? "",
                            url: URL(string: f.url), closed: f.closed, owner: f.owner?.login ?? "",
                            repos: f.repositories.list.map(\.nameWithOwner), fields: fields,
                            items: items.filter { !$0.isArchived }.map(PItem.init), viewerCanUpdate: f.viewerCanUpdate == true,
                            loadedAt: Date(), cardAccess: access)
            if (pendingField[id] != nil || pendingDates[id] != nil), let problem = warning ?? access.notice(for: p.items) {
                throw GitHubError.graphQL(problem)
            }
            projectCache[id] = p
            projectErrors[id] = warning
            statusErrors[id] = nil
            rememberBoard(id)
            if warning == nil && !access.isPartial { recordSnapshot(p) }
            scheduleCacheSave()
            return p
        } catch {
            guard projectLoads[id] == request else { return nil }
            if LoadCancellation.shouldIgnore(error) { return nil }
            projectErrors[id] = error.localizedDescription
            return nil
        }
    }

    private func refreshContainingProjects(_ issueID: String, connection: UUID) async {
        guard connection == connectionID else { return }
        let ids = projectCache.values.filter { p in p.items.contains { $0.work.id == issueID } }.map(\.id)
        for id in ids {
            guard connection == connectionID else { return }
            if pendingField[id] == nil && pendingDates[id] == nil { _ = await reloadProject(id) }
        }
    }

    package func canEditFields(_ project: Project) -> Bool {
        auth == .ready && !project.closed && !project.cardAccess.isPartial && project.viewerCanUpdate &&
            (scopes?.contains("project") ?? true)
    }

    package func canEditStatus(_ project: Project) -> Bool {
        canEditFields(project) && project.explicitStatus != nil
    }

    package func isSavingStatus(_ id: String) -> Bool { pendingField[id] != nil || pendingDates[id] != nil }

    package func displayedProject(_ id: String) -> Project? {
        guard var project = projectCache[id] else { return nil }
        if let pending = pendingField[id],
           let field = project.field(pending.card.fieldID),
           let index = project.items.firstIndex(where: { $0.id == pending.card.itemID }) {
            project.items[index].applyPending(field: field, value: pending.value)
        }
        if let pending = pendingDates[id],
           let index = project.items.firstIndex(where: { $0.id == pending.itemID }) {
            for (fieldID, value) in pending.values {
                project.items[index].dates[fieldID] = value
            }
        }
        return project
    }

    package func statusCard(_ project: Project, _ item: PItem) -> StatusCard? {
        guard let status = project.explicitStatus else { return nil }
        return fieldTarget(project, item, status)
    }

    package func fieldTarget(_ project: Project, _ item: PItem, _ field: PField) -> StatusCard? {
        guard canEditFields(project), !isSavingStatus(project.id), projectErrors[project.id] == nil,
              item.work.kind != .hidden, project.field(field.id) == field,
              field.id == project.explicitStatus?.id || field.id == project.priorityField?.id || field.dataType == "DATE"
        else { return nil }
        let value = field.dataType == "DATE" ? item.dates[field.id] : item.single[field.id]
        return StatusCard(session: connectionID, projectID: project.id, itemID: item.id,
                          fieldID: field.id, original: value)
    }

    /// 이슈 상세에서 Status·우선순위 외 프로젝트 필드까지 바꿀 때 쓴다.
    package func issueProjectFieldTarget(_ project: Project, _ item: PItem, _ field: PField) -> StatusCard? {
        guard canEditFields(project), !isSavingStatus(project.id), projectErrors[project.id] == nil,
              item.work.kind != .hidden, project.field(field.id) == field,
              ProjectFieldKind.issueEditable.contains(field.dataType)
        else { return nil }
        return StatusCard(session: connectionID, projectID: project.id, itemID: item.id,
                          fieldID: field.id, original: item.storedValue(for: field))
    }

    package func projectLinks(forIssue issueID: String, preferredProjectID: String? = nil) -> [IssueProjectLink] {
        let pool: [Project]
        if let ids = issueProjectIDs[issueID] {
            pool = ids.compactMap { displayedProject($0) }
        } else {
            pool = projectCache.keys.compactMap { displayedProject($0) }
        }
        var projects = pool
        if let preferredProjectID, let preferred = displayedProject(preferredProjectID),
           !projects.contains(where: { $0.id == preferredProjectID }) {
            projects.append(preferred)
        }
        return IssueDetailMetadata.links(issueID: issueID, projects: projects, preferredProjectID: preferredProjectID)
    }

    package func loadProjects(forIssue issueID: String, preferredProjectID: String? = nil) async {
        if let preferredProjectID { _ = await loadProject(preferredProjectID) }
        guard let client else { return }
        do {
            let refs = try await client.issueProjectItems(issueID)
            let ids = refs.compactMap(\.project?.id)
            issueProjectIDs[issueID] = ids
            for id in ids { _ = await loadProject(id) }
        } catch {
            if !LoadCancellation.shouldIgnore(error), issueProjectIDs[issueID] == nil {
                issueProjectIDs[issueID] = preferredProjectID.map { [$0] } ?? []
            }
        }
    }

    package func changeIssueProjectField(_ card: StatusCard, raw: String?) async {
        await writeField(card, value: raw, issueScope: true)
    }

    package func changeStatus(_ card: StatusCard, to option: String) async {
        guard projectCache[card.projectID]?.explicitStatus?.id == card.fieldID else { return }
        await changeField(card, to: option)
        scheduleCacheSave()
    }

    package func changeField(_ card: StatusCard, to value: String) async {
        await writeField(card, value: value)
    }

    /// Status·우선순위 값을 비운다. 보드 "미지정" 열에 놓을 때 쓴다.
    package func clearField(_ card: StatusCard) async {
        await writeField(card, value: nil)
    }

    private func writeField(_ card: StatusCard, value: String?, issueScope: Bool = false) async {
        let id = card.projectID
        guard let client, let project = projectCache[id], let field = project.field(card.fieldID),
              let item = project.items.first(where: { $0.id == card.itemID }) else { return }
        if issueScope {
            guard issueProjectFieldTarget(project, item, field) == card else { return }
        } else {
            guard fieldTarget(project, item, field) == card else { return }
        }
        let date = field.dataType == "DATE"
        let write: ProjectFieldWrite?
        if let value {
            guard card.original != value else { return }
            if issueScope {
                guard let parsed = ProjectFieldWrite.parse(field: field, raw: value) else { return }
                write = parsed
            } else if date {
                guard let parsed = Fmt.day(value), Fmt.dayString(parsed) == value else { return }
                write = .date(value)
            } else if field.options.contains(where: { $0.id == value }) {
                write = .singleSelect(value)
            } else {
                return
            }
        } else if issueScope {
            guard card.original != nil, ProjectFieldKind.issueEditable.contains(field.dataType) else { return }
            write = nil
        } else {
            guard !date, card.original != nil,
                  field.id == project.explicitStatus?.id || field.id == project.priorityField?.id
            else { return }
            write = nil
        }

        projectLoads[id] = nil
        pendingField[id] = (card, write?.stored ?? value, date)
        statusErrors[id] = nil
        defer { if connectionID == card.session { pendingField[id] = nil } }

        var failure: String?
        do {
            if let write {
                try await client.updateField(card, write: write)
            } else {
                try await client.clearField(card)
            }
        } catch {
            if !LoadCancellation.shouldIgnore(error) { failure = error.localizedDescription }
        }
        guard connectionID == card.session else { return }
        if failure == nil, Task.isCancelled { return }
        let refreshed = await reloadProject(id)
        guard connectionID == card.session else { return }
        guard let refreshed, let current = refreshed.items.first(where: { $0.id == card.itemID }) else {
            let reason = failure ?? projectErrors[id] ?? L10n.t("항목을 찾지 못했습니다.")
            statusErrors[id] = L10n.statusUnknown(reason)
            return
        }
        let actual = current.storedValue(for: field)
        let expected = write?.stored
        let matches: Bool
        if field.dataType == "NUMBER" {
            matches = current.numbers[field.id] == write.flatMap { if case .number(let n) = $0 { return n } else { return nil } }
                || (write == nil && current.numbers[field.id] == nil)
        } else {
            matches = actual == expected
        }
        if !matches {
            let currentValue = current.displayValue(for: field)
            let message = failure ?? L10n.t("요청한 변경이 반영되지 않았습니다.")
            statusErrors[id] = L10n.fieldUnchanged(message: message, field: field.name, value: currentValue ?? L10n.t("미지정"))
        }
    }

    /// 간트 드래그: 시작·종료 날짜를 차례로 저장하고 GitHub는 한 번만 다시 읽는다.
    package func changeDates(_ project: Project, item: PItem, writes: [GanttDateWrite]) async {
        let id = project.id
        guard let client, !writes.isEmpty, canEditFields(project), !isSavingStatus(id),
              projectErrors[id] == nil, item.work.kind != .hidden,
              let cached = projectCache[id], cached.items.contains(where: { $0.id == item.id })
        else { return }

        var planned: [(field: PField, value: String, original: String?)] = []
        var seen = Set<String>()
        for write in writes {
            guard seen.insert(write.fieldID).inserted,
                  let field = cached.field(write.fieldID), field.dataType == "DATE",
                  let parsed = Fmt.day(write.value), Fmt.dayString(parsed) == write.value
            else { return }
            let original = cached.items.first { $0.id == item.id }?.dates[field.id]
            if original != write.value { planned.append((field, write.value, original)) }
        }
        guard !planned.isEmpty else { return }

        projectLoads[id] = nil
        pendingDates[id] = (connectionID, item.id, Dictionary(uniqueKeysWithValues: planned.map { ($0.field.id, $0.value) }))
        statusErrors[id] = nil
        let session = connectionID
        defer { if connectionID == session { pendingDates[id] = nil } }

        var failure: String?
        for step in planned {
            let card = StatusCard(session: session, projectID: id, itemID: item.id,
                                  fieldID: step.field.id, original: step.original)
            do {
                try await client.updateField(card, value: step.value, date: true)
            } catch {
                if LoadCancellation.shouldIgnore(error) { return }
                failure = error.localizedDescription
                break
            }
            guard connectionID == session else { return }
        }

        guard connectionID == session else { return }
        let refreshed = await reloadProject(id)
        guard connectionID == session else { return }
        guard let refreshed, let current = refreshed.items.first(where: { $0.id == item.id }) else {
            let reason = failure ?? projectErrors[id] ?? L10n.t("항목을 찾지 못했습니다.")
            statusErrors[id] = L10n.statusUnknown(reason)
            return
        }

        var mismatches: [String] = []
        for step in planned {
            let actual = current.dates[step.field.id]
            if actual != step.value {
                mismatches.append("\(step.field.name) ‘\(actual ?? L10n.t("미지정"))’")
            }
        }
        if !mismatches.isEmpty {
            let message = failure ?? L10n.t("요청한 변경이 반영되지 않았습니다.")
            statusErrors[id] = L10n.valuesUnchanged(message: message, values: mismatches.joined(separator: ", "))
        }
    }

    package func loadRepoWork(_ nwo: String) async throws -> RepoWork {
        guard let c = client else { throw GitHubError.graphQL(L10n.t("연결되지 않았습니다")) }
        let connection = connectionID
        let parts = nwo.split(separator: "/").map(String.init)
        guard parts.count == 2 else { throw GitHubError.graphQL(L10n.t("저장소 이름이 이상합니다")) }
        let (d, errors): (RepoWorkData, [String]) = try await c.graphQL(Q.repoWork, ["o": parts[0], "n": parts[1]])
        guard connection == connectionID, !Task.isCancelled else { throw CancellationError() }
        guard let r = d.repository else { throw GitHubError.graphQL(L10n.t("저장소를 찾지 못했습니다")) }
        if errors.isEmpty, let index = repos?.firstIndex(where: { $0.nwo == nwo }) {
            if let count = r.pullRequests.totalCount { repos?[index].openPRs = count }
            if let count = r.issues.totalCount { repos?[index].openIssues = count }
        }
        return RepoWork(prs: r.pullRequests.list.compactMap { Work($0) },
                        issues: r.issues.list.compactMap { Work($0) },
                        prTotal: r.pullRequests.totalCount ?? 0,
                        issueTotal: r.issues.totalCount ?? 0)
    }

    package func loadPendingApprovals(_ connection: UUID? = nil) async {
        guard let client else { return }
        let id = connection ?? connectionID
        var items: [PendingApproval] = []
        var problem: String?
        for repo in visibleRepos where !repo.isArchived {
            do {
                let runs = try await client.waitingRuns(repo: repo.nwo)
                for run in runs {
                    let pending = try await client.pendingDeployments(repo: repo.nwo, runID: run.id)
                    items += pending.map { PendingApproval(repo: repo.nwo, run: run, deployment: $0) }
                }
            } catch {
                problem = error.localizedDescription
            }
            guard id == connectionID, !Task.isCancelled else { return }
        }
        pendingApprovals = items
        pendingApprovalError = items.isEmpty ? problem : nil
    }

    package func reviewPendingApproval(_ item: PendingApproval, approve: Bool, comment: String) async throws {
        guard let client else { throw GitHubError.graphQL(L10n.t("연결되지 않았습니다")) }
        do {
            try await client.reviewDeployments(
                repo: item.repo, runID: item.run.id, environmentIDs: [item.deployment.environment.id],
                approve: approve, comment: comment)
        } catch let GitHubError.http(code, message) where code == 403 || code == 401 {
            throw GitHubError.http(code, L10n.t("이 배포 환경을 승인하거나 거절할 권한이 없습니다."))
        } catch {
            throw error
        }
        await loadPendingApprovals()
    }

    package func loadRuns(_ nwo: String) async throws -> [RunNode] {
        guard let c = client else { throw GitHubError.graphQL(L10n.t("연결되지 않았습니다")) }
        let connection = connectionID
        let r: RunsResponse = try await c.get("repos/\(nwo)/actions/runs?per_page=20")
        guard connection == connectionID, !Task.isCancelled else { throw CancellationError() }
        let matching = r.workflow_runs.filter { $0.repository.full_name == nwo }
        for run in matching { workflows?.reconcile(run) }
        return matching
    }

    // MARK: 파생 값

    package func spanConfig(_ p: Project) -> SpanConfig? { p.spanConfig(spanPrefs[p.id]) }

    package func groupField(_ p: Project) -> PField? {
        p.singleFields.first { $0.id == groupPrefs[p.id] } ?? p.statusField
    }

    package var followups: Followups {
        let key = FollowupsCacheKey.make(projects: projects, cache: projectCache, errors: projectErrors, spanPrefs: spanPrefs)
        return followupsMemo.value(for: key) { computeFollowups() }
    }

    /// 사이드바 현황 배지. 팔로업 전체를 다시 그리지 않고 늦은 항목 수만 쓴다.
    package var sidebarHotCount: Int {
        (dash?.review.count ?? 0) + failingRepos.count + followups.late.count
    }

    private func computeFollowups() -> Followups {
        var f = Followups()
        let today = Day.today, soon = Day.add(today, 7)
        for s in projects ?? [] where !s.closed {
            guard projectErrors[s.id] == nil, let p = projectCache[s.id] else { continue }
            let cfg = spanConfig(p)
            for x in p.items where !p.isDone(x) && x.work.kind != .hidden {
                let sp = p.dueSpan(x, cfg)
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

    package var projectsWarming: Bool {
        guard let projects else { return true }
        return projects.filter { !$0.closed }.contains { projectCache[$0.id] == nil && projectErrors[$0.id] == nil }
    }

    package var failingRepos: [Repo] { (repos ?? []).filter { !$0.isArchived && $0.ciFailing } }

    package func toggleFavorite(_ nwo: String) {
        let rename = home.repositoryRename
        let current = rename?.resolve(nwo) ?? nwo
        if favorites.contains(current) {
            savedFavorites = savedFavorites.filter { (rename?.resolve($0) ?? $0) != current }
        } else {
            savedFavorites.insert(current)
        }
        authDefaults.set(Array(savedFavorites).sorted(), forKey: "favorites")
    }

    package func open(_ url: URL?) {
        guard let url else { return }
        #if os(macOS)
        NSWorkspace.shared.open(url)
        #elseif os(iOS)
        UIApplication.shared.open(url)
        #endif
    }

    package func claudeImplementation(for issue: DeskIssue) -> ClaudeImplementationRequest? {
        claudeImplementations[issue.id]
    }

    /// iPhone·iPad는 기존처럼 채워진 Claude 링크를 연다. macOS는 CLI로 클라우드 세션을 시작한다.
    package func openClaudeCode(for issue: DeskIssue) {
        #if os(macOS)
        Task { await startClaudeCloudImplementation(for: issue) }
        #else
        let request = startClaudeImplementation(for: issue)
        open(ClaudeCodeCloud.sessionURL(for: issue, requestID: request.id))
        #endif
    }

    package func claudeLaunchError(for issue: DeskIssue) -> String? {
        claudeLaunchErrors[issue.id]
    }

    package func isLaunchingClaude(for issue: DeskIssue) -> Bool {
        claudeLaunchingIssueIDs.contains(issue.id)
    }

    package func needsClaudeSettingsChoice(for issue: DeskIssue) -> Bool {
        claudeSettingsChoiceIssueIDs.contains(issue.id)
    }

    package func canRetryUnconfirmedClaudeLaunch(for issue: DeskIssue) -> Bool {
        claudeUnconfirmedIssueIDs.contains(issue.id) || claudeImplementations[issue.id]?.launchUnconfirmed == true
    }

    package func chooseClaudeHomeSettings(for issue: DeskIssue, send: Bool) {
        claudeSettingsChoiceIssueIDs.remove(issue.id)
        Task { await startClaudeCloudImplementation(for: issue, forwardHomeSettings: send, allowUnconfirmedRetry: true) }
    }

    package func retryUnconfirmedClaudeLaunch(for issue: DeskIssue) {
        claudeUnconfirmedIssueIDs.remove(issue.id)
        if var request = claudeImplementations[issue.id] {
            request.launchUnconfirmed = false
            claudeImplementations[issue.id] = request
            persistClaudeImplementations()
        }
        Task { await startClaudeCloudImplementation(for: issue, allowUnconfirmedRetry: true) }
    }

    /// 버튼 한 번으로 저장소를 준비하고 `claude --cloud`를 실행한다. 브라우저나 터미널은 열지 않는다.
    package func startClaudeCloudImplementation(
        for issue: DeskIssue,
        forwardHomeSettings: Bool = false,
        allowUnconfirmedRetry: Bool = false
    ) async {
        #if os(macOS)
        if claudeLaunchingIssueIDs.contains(issue.id) { return }
        if let existing = claudeImplementations[issue.id] {
            if existing.launchUnconfirmed == true, !allowUnconfirmedRetry { return }
            if existing.sessionURL != nil, !existing.status.isSettled { return }
            if existing.status == .inProgress || existing.status == .implemented { return }
        }
        let previous = claudeImplementations[issue.id]
        claudeLaunchingIssueIDs.insert(issue.id)
        claudeLaunchErrors[issue.id] = nil
        claudeSettingsChoiceIssueIDs.remove(issue.id)
        claudeImplementationRevision += 1
        defer {
            claudeLaunchingIssueIDs.remove(issue.id)
            claudeImplementationRevision += 1
        }

        guard let executable = claudeCloudLauncher.locateExecutable() else {
            claudeLaunchErrors[issue.id] = ClaudeCloudLaunchFailure.missingCLI.message
            return
        }
        guard let authStatus = await claudeCloudLauncher.authStatus(executable: executable) else {
            claudeLaunchErrors[issue.id] = L10n.t("Claude Code 로그인 상태를 확인하지 못했습니다.")
            return
        }
        guard authStatus.loggedIn else {
            claudeLaunchErrors[issue.id] = ClaudeCloudLaunchFailure.notSignedIn.message
            return
        }

        let request = ClaudeImplementationRequest(
            login: login, issueID: issue.id, repository: issue.repo, issueNumber: issue.number)
        do {
            let token = try await client?.accessToken()
            var branch = repos?.first(where: { $0.nwo.caseInsensitiveCompare(issue.repo) == .orderedSame })?.branch
            if branch == nil || branch?.isEmpty == true, let client {
                struct RepoDefault: Decodable { let default_branch: String }
                branch = try await client.get("repos/\(issue.repo)", as: RepoDefault.self).default_branch
            }
            let directory = try await claudeRepositoryPreparer.prepare(
                repository: issue.repo,
                login: login,
                defaultBranch: branch,
                token: token,
                root: cacheDirectory
            )
            let prompt = ClaudeCodeCloud.prompt(
                repository: issue.repo,
                number: issue.number,
                title: issue.title,
                body: issue.body ?? "",
                issueURL: issue.url,
                requestID: request.id,
                truncated: false
            )
            let arguments = ClaudeCloudLaunch.arguments(
                prompt: prompt, baseRef: branch, forwardHomeSettings: forwardHomeSettings)
            let result = await claudeCloudLauncher.launch(
                executable: executable, arguments: arguments, directory: directory)
            switch result {
            case .started(let success):
                var current = request
                current.sessionID = success.sessionID
                current.sessionURL = success.sessionURL
                current.launchUnconfirmed = false
                claudeImplementations[issue.id] = current
                persistClaudeImplementations()
                claudeUnconfirmedIssueIDs.remove(issue.id)
            case .failed(let failure):
                if case .needsSettingsChoice = failure {
                    restoreClaudeRequest(previous, for: issue.id)
                    claudeSettingsChoiceIssueIDs.insert(issue.id)
                    claudeLaunchErrors[issue.id] = failure.message
                    return
                }
                if case .unconfirmed = failure {
                    var current = request
                    current.launchUnconfirmed = true
                    claudeImplementations[issue.id] = current
                    persistClaudeImplementations()
                    claudeUnconfirmedIssueIDs.insert(issue.id)
                    claudeLaunchErrors[issue.id] = failure.message
                    return
                }
                restoreClaudeRequest(previous, for: issue.id)
                claudeLaunchErrors[issue.id] = failure.message
            }
        } catch {
            restoreClaudeRequest(previous, for: issue.id)
            claudeLaunchErrors[issue.id] = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
        #endif
    }

    private func restoreClaudeRequest(_ previous: ClaudeImplementationRequest?, for issueID: String) {
        if let previous {
            claudeImplementations[issueID] = previous
        } else {
            claudeImplementations.removeValue(forKey: issueID)
        }
        persistClaudeImplementations()
    }

    @discardableResult
    package func startClaudeImplementation(for issue: DeskIssue) -> ClaudeImplementationRequest {
        let request = ClaudeImplementationRequest(
            login: login, issueID: issue.id, repository: issue.repo, issueNumber: issue.number)
        claudeImplementations[issue.id] = request
        persistClaudeImplementations()
        claudeImplementationRevision += 1
        return request
    }

    /// 이슈를 보고 있을 때만 GitHub에서 PR 상태를 읽는다. 시작 화면에서는 부르지 않는다.
    package func refreshClaudeImplementation(for issue: DeskIssue, force: Bool = false) async {
        guard login != "preview" else { return }
        guard var request = claudeImplementations[issue.id] else { return }
        guard ClaudeImplementation.shouldRefresh(request, force: force) else { return }
        guard let client else { return }
        do {
            let snapshot = try await client.claudeImplementationSnapshot(for: request)
            guard var current = claudeImplementations[issue.id], current.id == request.id else { return }
            current = ClaudeImplementation.applying(snapshot, to: current)
            claudeImplementations[issue.id] = current
            persistClaudeImplementations()
            claudeImplementationRevision += 1
        } catch {
            if LoadCancellation.shouldIgnore(error) { return }
            request.lastCheckedAt = Date()
            if claudeImplementations[issue.id]?.id == request.id {
                claudeImplementations[issue.id] = request
                persistClaudeImplementations()
            }
        }
    }

    /// 앱으로 돌아왔을 때, 지금 보고 있는 이슈만 다시 확인한다.
    package func refreshVisibleClaudeImplementations() async {
        var ids: [String] = []
        if let id = issues?.selectedID { ids.append(id) }
        if let id = projectIssue?.issueID, !ids.contains(id) { ids.append(id) }
        for id in ids {
            let issue = issues?.details[id] ?? issues?.rows.first(where: { $0.id == id })
                ?? projectIssue?.desk.details[id]
            if let issue { await refreshClaudeImplementation(for: issue, force: true) }
        }
    }

    private func loadClaudeImplementations() {
        guard !login.isEmpty else {
            claudeImplementations = [:]
            return
        }
        claudeImplementations = ClaudeImplementationStore.load(login: login, directory: cacheDirectory)
        claudeImplementationRevision += 1
    }

    private func persistClaudeImplementations() {
        guard !login.isEmpty, login != "preview" else { return }
        ClaudeImplementationStore.save(claudeImplementations, login: login, directory: cacheDirectory)
    }

    package func copy(_ s: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
        #elseif os(iOS)
        UIPasteboard.general.string = s
        #endif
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

    #if DEBUG
    /// 시뮬레이터에서 상태별 프로젝트 목록을 확인할 때 쓰는 미리보기 데이터.
    package func applyStatusBoardPreview() {
        login = "preview"
        authLabel = "Preview"
        auth = .ready
        let status = PField(id: "status", name: "Status", dataType: "SINGLE_SELECT", options: [
            OptionNode(id: "backlog", name: "Backlog", color: "GRAY"),
            OptionNode(id: "ready", name: "Ready", color: "BLUE"),
            OptionNode(id: "doing", name: "In Progress", color: "YELLOW"),
            OptionNode(id: "review", name: "In Review", color: "PURPLE"),
            OptionNode(id: "done", name: "Done", color: "GREEN"),
            OptionNode(id: "blocked", name: "Blocked", color: "RED")
        ])
        func card(_ id: String, _ number: Int, _ title: String, _ statusID: String?, kind: WorkKind = .issue) -> PItem {
            var work = Work(placeholder: id, title: title, kind: kind)
            work.repo = "acent-labs/acent-project"
            work.number = number
            work.state = statusID == "done" ? "CLOSED" : "OPEN"
            var single: [String: String] = [:]
            if let statusID { single[status.id] = statusID }
            return PItem(id: id, type: kind == .pr ? "PULL_REQUEST" : "ISSUE", work: work, updated: Date(),
                         single: single, dates: [:], iters: [:])
        }
        var items = (1...12).map { index in
            card("backlog-\(index)", 500 + index, "백로그 항목 \(index)", "backlog")
        }
        items += [
            card("i-175", 175, "프로젝트에서 이슈를 상태별로 보기", "backlog"),
            card("i-172", 172, "계정별 디스크 캐시로 마지막 화면 보여 주기", "done"),
            card("i-170", 170, "이슈 상세 메타데이터를 컴팩트 칩으로", "review"),
            card("i-163", 163, "접고 펼칠 수 있는 사이드바", "doing"),
            card("i-154", 154, "iOS 앱 타깃과 화면 추가", "ready"),
            card("i-147", 147, "배포 환경 승인·거절", "blocked"),
            card("i-2", 2, "제품 로드맵", nil),
            card("p-173", 173, "디스크 캐시 시작 화면", "done", kind: .pr)
        ]
        let project = Project(id: "preview-project", number: 5, title: "ACENT Project", desc: "",
                              url: URL(string: "https://github.com/orgs/acent-labs/projects/5"),
                              closed: false, owner: "acent-labs", repos: ["acent-labs/acent-project"],
                              fields: [status], items: items, viewerCanUpdate: true, loadedAt: Date())
        projects = [ProjectSummary(id: project.id, number: 5, title: project.title, desc: "", url: project.url,
                                   closed: false, updated: Date(), itemCount: items.count,
                                   repos: project.repos, owner: project.owner)]
        repos = [Repo(canCreateIssue: true, id: "repo", name: "acent-project", nwo: "acent-labs/acent-project",
                      owner: "acent-labs", desc: "", url: nil, isPrivate: true, isArchived: false, isFork: false,
                      stars: 0, pushed: nil, language: "Swift", branch: "main", ci: nil, openIssues: items.count,
                      openPRs: 1, topics: [])]
        projectCache = [project.id: project]
        let desk = IssueWorkspace(client: GitHubClient(token: "preview"), login: login)
        desk.restoreCachedList(rows: items.filter { $0.work.kind == .issue }.map { item in
            DeskIssue(
                id: item.work.id, createdParent: nil,
                repository: DeskIssue.Repository(id: "repo", nameWithOwner: item.work.repo ?? "acent-labs/acent-project",
                                                 isArchived: false, viewerPermission: "WRITE"),
                number: item.work.number ?? 0, title: item.work.title, body: "미리보기 이슈입니다.",
                url: URL(string: "https://github.com/acent-labs/acent-project/issues/\(item.work.number ?? 0)")!,
                state: item.work.state ?? "OPEN", updatedAt: "2026-12-26T00:00:00Z",
                author: OptLoginNode(login: "preview"),
                labels: Conn(nodes: [], pageInfo: nil, totalCount: 0),
                assignees: Conn(nodes: [], pageInfo: nil, totalCount: 0),
                milestone: nil, comments: CountNode(totalCount: 0), locked: false,
                viewerCanUpdate: true, viewerCanAssign: true, viewerCanLabel: true,
                viewerCanSetMilestone: true, viewerCanClose: true, viewerCanReopen: true
            )
        }, more: true, filter: IssueFilter(state: .all))
        issues = desk
        section = .project(project.id)
        hydratedFromCache = true
    }

    /// 이슈 상세의 Claude 버튼을 로그인 없이 확인한다.
    package func applyIssueDetailPreview() {
        applyStatusBoardPreview()
        section = .issues
        if let id = issues?.rows.first(where: { $0.number == 175 })?.id ?? issues?.rows.first?.id {
            issues?.presentPreviewIssue(id)
            seedClaudeImplementationPreview(issueID: id)
        }
    }

    /// 미리보기에서 Claude 구현 상태를 로그인 없이 보여 준다.
    package func seedClaudeImplementationPreview(issueID: String) {
        let args = ProcessInfo.processInfo.arguments
        let raw = args.first(where: { $0.hasPrefix("-ACENTClaudeStatus=") })?
            .replacingOccurrences(of: "-ACENTClaudeStatus=", with: "") ?? "started"
        var request = ClaudeImplementationRequest(
            id: "preview-claude-request", login: "preview", issueID: issueID,
            repository: "acent-labs/acent-project", issueNumber: 175,
            startedAt: Date(timeIntervalSince1970: 1_798_300_000))
        request.sessionURL = URL(string: "https://claude.ai/code/session_preview")
        request.sessionID = "session_preview"
        switch raw {
        case "awaitingStart":
            request.sessionURL = nil
            request.sessionID = nil
        case "inProgress":
            request.branchName = request.expectedBranch
            request.branchURL = ClaudeImplementation.branchURL(
                repository: request.repository, branch: request.expectedBranch)
        case "implemented":
            request.pullNumber = 180
            request.pullID = "preview-pr-180"
            request.pullTitle = "Claude 구현"
            request.pullURL = URL(string: "https://github.com/acent-labs/acent-project/pull/180")
            request.pullState = "OPEN"
            request.pullIsDraft = false
        case "merged":
            request.pullNumber = 180
            request.pullID = "preview-pr-180"
            request.pullTitle = "Claude 구현"
            request.pullURL = URL(string: "https://github.com/acent-labs/acent-project/pull/180")
            request.pullState = "MERGED"
            request.pullIsDraft = false
        case "closedUnmerged":
            request.pullNumber = 180
            request.pullID = "preview-pr-180"
            request.pullTitle = "Claude 구현"
            request.pullURL = URL(string: "https://github.com/acent-labs/acent-project/pull/180")
            request.pullState = "CLOSED"
            request.pullIsDraft = false
        default:
            break
        }
        claudeImplementations[issueID] = request
        claudeImplementationRevision += 1
    }

    /// 프로젝트에서 연 이슈 상세의 Claude 상태를 로그인 없이 확인한다.
    package func applyProjectIssueDetailPreview() {
        applyStatusBoardPreview()
        guard let project = projectCache["preview-project"],
              let item = project.items.first(where: { $0.id == "i-175" }),
              let desk = issues else { return }
        desk.presentPreviewIssue(item.work.id)
        seedClaudeImplementationPreview(issueID: item.work.id)
        #if os(macOS)
        projectIssue = ProjectIssueSession(
            desk: desk, issueID: item.work.id, project: FollowRef(project: project, item: item, span: nil))
        #endif
    }
    #endif
}

/// ~/Library/Application Support/GitDesk/snapshots.json
package enum SnapshotStore {
    package static var url: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return base.appendingPathComponent("GitDesk/snapshots.json")
    }

    package static func load(from url: URL) -> [String: [Snapshot]] {
        guard let data = try? Data(contentsOf: url) else { return [:] }
        return (try? JSONDecoder().decode([String: [Snapshot]].self, from: data)) ?? [:]
    }

    package static func save(_ s: [String: [Snapshot]], to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(s) { try? data.write(to: url, options: .atomic) }
    }
}
