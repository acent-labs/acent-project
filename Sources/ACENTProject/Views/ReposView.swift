import ACENTProjectCore
import SwiftUI

/// 2. 저장소: 왼쪽 목록 + 오른쪽 상세 (PR·이슈 / CI / 프로젝트)
struct ReposView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        HSplitView {
            RepoListView()
                .frame(minWidth: 320, idealWidth: 380, maxWidth: 520)
            Group {
                if let nwo = store.selectedRepo, let r = store.visibleRepos.first(where: { $0.nwo == nwo }) {
                    RepoDetailView(repo: r).id(r.nwo)
                } else {
                    ContentUnavailableView(L10n.t("저장소를 고르세요"), systemImage: "books.vertical",
                                           description: Text(L10n.t("왼쪽에서 저장소를 고르면 PR·이슈·CI가 여기에 나옵니다.")))
                }
            }
            .frame(minWidth: 480, maxWidth: .infinity, maxHeight: .infinity)
        }
        .navigationTitle(L10n.t("저장소"))
        .navigationSubtitle(store.repos == nil ? "" : L10n.personalOrgRepos(store.visibleRepos.count))
    }
}

private enum RepoSort: String, CaseIterable, Identifiable {
    case pushed = "최근 푸시순", name = "이름순", work = "이슈·PR 많은 순", stars = "스타순"
    var id: String { rawValue }
}

private enum Visibility: String, CaseIterable, Identifiable {
    case all = "공개·비공개", pub = "공개만", priv = "비공개만"
    var id: String { rawValue }
}

struct RepoListView: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    @State private var query = ""
    @State private var owner = ""
    @State private var visibility: Visibility = .all
    @State private var sort: RepoSort = .pushed
    @State private var favOnly = false
    @State private var showArchived = false

    private var filtered: [Repo] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        var list = store.visibleRepos.filter { r in
            (showArchived || !r.isArchived)
                && (owner.isEmpty || r.owner == owner)
                && (visibility == .all || (visibility == .priv) == r.isPrivate)
                && (!favOnly || store.favorites.contains(r.nwo))
                && (q.isEmpty || "\(r.nwo) \(r.desc) \(r.topics.joined(separator: " ")) \(r.language ?? "")".lowercased().contains(q))
        }
        switch sort {
        case .pushed: list.sort { ($0.pushed ?? .distantPast) > ($1.pushed ?? .distantPast) }
        case .name: list.sort { $0.nwo.localizedCaseInsensitiveCompare($1.nwo) == .orderedAscending }
        case .work: list.sort { $0.openIssues + $0.openPRs > $1.openIssues + $1.openPRs }
        case .stars: list.sort { $0.stars > $1.stars }
        }
        return list
    }

    var body: some View {
        @Bindable var store = store
        let owners = Array(Set(store.visibleRepos.map(\.owner))).sorted()

        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                SearchField(L10n.t("이름, 설명, 토픽, 언어로 찾기"), text: $query)
                WrapLayout(spacing: 6) {
                    DeskMenu(title: L10n.t("소유자"), selection: $owner, options: [("", L10n.t("모든 소유자"))] + owners.map { ($0, $0) })
                    DeskMenu(title: L10n.t("공개 범위"), selection: $visibility, options: Visibility.allCases.map { ($0, L10n.t($0.rawValue)) })
                    DeskMenu(title: L10n.t("정렬"), selection: $sort, options: RepoSort.allCases.map { ($0, L10n.t($0.rawValue)) })
                }
                HStack(spacing: 6) {
                    Toggle(L10n.t("즐겨찾기만"), isOn: $favOnly)
                    Toggle(L10n.t("보관됨 포함"), isOn: $showArchived)
                }
                .toggleStyle(ACENTChipToggleStyle())
                RepoLoadNotice()
            }
            .padding(Space.md)
            .background(Theme.bg)
            RuleLine()

            if store.repos == nil {
                Spacer()
                ProgressView(L10n.t("개인·조직 저장소를 불러오는 중")).controlSize(.small)
                Spacer()
            } else if let err = store.reposError, (store.repos ?? []).isEmpty {
                Spacer()
                Text(err).foregroundStyle(Theme.danger).padding()
                Spacer()
            } else {
                let list = filtered
                if list.isEmpty {
                    ContentUnavailableView(L10n.t("조건에 맞는 저장소가 없습니다"), systemImage: "magnifyingglass")
                } else {
                    List(list, id: \.nwo, selection: $store.selectedRepo) { r in
                        RepoListRow(repo: r)
                    }
                    .listStyle(.inset)
                }
            }
        }
    }
}

struct RepoListRow: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    let repo: Repo

    var body: some View {
        let fav = store.favorites.contains(repo.nwo)
        HStack(alignment: .top, spacing: 8) {
            Button { store.toggleFavorite(repo.nwo) } label: {
                Image(systemName: fav ? "star.fill" : "star")
                    .foregroundStyle(fav ? Theme.warning : Theme.fgMuted)
            }
            .buttonStyle(.plain)
            .help(fav ? L10n.t("즐겨찾기 해제") : L10n.t("즐겨찾기 (이 Mac에만 저장)"))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(repo.owner + "/").foregroundStyle(Theme.fgMuted)
                    Text(repo.name).fontWeight(.semibold)
                    if repo.isPrivate { Chip(text: L10n.t("비공개")) }
                    if repo.isArchived { Chip(text: L10n.t("보관됨")) }
                }
                .lineLimit(1)
                HStack(spacing: 8) {
                    if repo.ci != nil { Dot(color: ciColor(repo.ci)).help(ciLabel(repo.ci)) }
                    if let l = repo.language { Text(l) }
                    Text(L10n.issueCount(repo.openIssues))
                    Text("PR \(repo.openPRs)")
                    if let p = repo.pushed { Text(Fmt.rel(p) + L10n.t(" 푸시")) }
                }
                .font(fonts.caption)
                .foregroundStyle(Theme.fgMuted)
            }
        }
        .padding(.vertical, 3)
        .contextMenu {
            if let url = repo.url {
                Button(L10n.t("GitHub에서 열기")) { store.open(url) }
                Button(L10n.t("링크 복사")) { store.copy(url.absoluteString) }
                Button(L10n.t("클론 URL 복사")) { store.copy(url.absoluteString + ".git") }
            }
            Button(L10n.t("이 저장소 이슈 보기")) { store.openIssues(repo: repo.nwo) }
            Button(L10n.t("Actions 열기")) { store.open(URL(string: "https://github.com/\(repo.nwo)/actions")) }
            Divider()
            Button(L10n.t("새 이슈 만들기")) { store.requestNewIssue(repo: repo.nwo) }
                .disabled(repo.isArchived || !repo.canCreateIssue)
            Button(store.favorites.contains(repo.nwo) ? L10n.t("즐겨찾기 해제") : L10n.t("즐겨찾기")) { store.toggleFavorite(repo.nwo) }
        }
    }
}

private enum RepoTab: String, CaseIterable, Identifiable {
    case work = "PR·이슈", ci = "CI", projects = "프로젝트"
    var id: String { rawValue }
}

struct RepoDetailView: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    let repo: Repo
    @State private var tab: RepoTab = .work
    @State private var work: RepoWork?
    @State private var workError: String?
    @State private var runs: [RunNode]?
    @State private var runsError: String?

    private var linkedProjects: [ProjectSummary] {
        (store.projects ?? []).filter { $0.repos.contains(repo.nwo) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text(repo.nwo).font(fonts.title).textSelection(.enabled)
                    if repo.isPrivate { Chip(text: L10n.t("비공개")) }
                    if repo.isFork { Chip(text: L10n.t("포크")) }
                    if repo.isArchived { Chip(text: L10n.t("보관됨")) }
                    CIChip(state: repo.ci)
                    ForEach(repo.topics.prefix(4), id: \.self) { Chip(text: $0) }
                }
                Text(repo.desc.isEmpty ? L10n.t("설명 없음") : repo.desc)
                    .foregroundStyle(repo.desc.isEmpty ? Theme.fgMuted : Theme.fg)

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 6), spacing: 8) {
                    stat("\(work?.prTotal ?? repo.openPRs)", L10n.t("열린 PR"))
                    stat("\(work?.issueTotal ?? repo.openIssues)", L10n.t("열린 이슈"))
                    stat(repo.branch ?? "–", L10n.t("기본 브랜치"))
                    stat(repo.language ?? "–", L10n.t("언어"))
                    stat("\(repo.stars)", L10n.t("스타"))
                    stat(repo.pushed.map { Fmt.rel($0) } ?? "–", L10n.t("최근 푸시"))
                }

                HStack(spacing: 8) {
                    Button(L10n.t("GitHub에서 열기")) { store.open(repo.url) }.buttonStyle(ACENTButtonStyle(.accent, size: .sm))
                    Button(L10n.t("클론 URL 복사")) { store.copy((repo.url?.absoluteString ?? "") + ".git") }
                    Button(L10n.t("이슈 보기")) { store.openIssues(repo: repo.nwo) }
                    Button(L10n.linkedProjects(linkedProjects.count)) { tab = .projects }
                }

                DeskSegments(title: L10n.t("보기"), selection: $tab, options: RepoTab.allCases.map { ($0, L10n.t($0.rawValue)) })

                switch tab {
                case .work: workTab
                case .ci: ciTab(limit: nil)
                case .projects: projectsTab
                }
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 18)
        }
        // 저장소를 바꾸거나 새로고침(수동·10분 자동)이 끝나면 다시 불러온다.
        .task(id: "\(repo.nwo)@\(store.lastRefresh?.timeIntervalSince1970 ?? 0)-\(store.pullRevision)") { await load() }
    }

    private func load() async {
        do {
            let result = try await store.loadRepoWork(repo.nwo)
            guard !Task.isCancelled else { return }
            work = result
            workError = nil
        } catch {
            guard !LoadCancellation.shouldIgnore(error) else { return }
            workError = error.localizedDescription
        }
        do {
            let result = try await store.loadRuns(repo.nwo)
            guard !Task.isCancelled else { return }
            runs = result
            runsError = nil
        } catch {
            guard !LoadCancellation.shouldIgnore(error) else { return }
            runsError = error.localizedDescription
            runs = []
        }
    }

    private func stat(_ v: String, _ l: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(v).font(fonts.headline).lineLimit(1).minimumScaleFactor(0.7)
            Text(l).font(fonts.caption).foregroundStyle(Theme.fgMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(Theme.hairline))
    }

    @ViewBuilder
    private var workTab: some View {
        if let workError {
            Text(workError).foregroundStyle(Theme.danger)
        } else if let work {
            Grid(alignment: .topLeading, horizontalSpacing: 14, verticalSpacing: 14) {
                GridRow {
                    Panel(title: L10n.openPRCount(work.prTotal)) {
                        if work.prs.isEmpty { EmptyLine(text: L10n.t("열린 PR이 없습니다")) }
                        ForEach(work.prs) { w in PanelDivider(); WorkRow(work: w, showRepo: false, repository: repo.nwo) }
                    }
                    Panel(title: L10n.openIssueCount(work.issueTotal)) {
                        if work.issues.isEmpty { EmptyLine(text: L10n.t("열린 이슈가 없습니다")) }
                        ForEach(work.issues) { w in PanelDivider(); WorkRow(work: w, showRepo: false, repository: repo.nwo) }
                    }
                }
            }
            ciTab(limit: 3)
        } else {
            LoadingLine(text: L10n.t("PR·이슈를 불러오는 중"))
        }
    }

    @ViewBuilder
    private func ciTab(limit: Int?) -> some View {
        Panel(title: limit == nil ? L10n.t("GitHub Actions 실행 기록") : L10n.t("최근 CI 실행 (GitHub Actions)")) {
            if let runsError {
                EmptyLine(text: runsError)
            } else if let runs {
                if runs.isEmpty { EmptyLine(text: L10n.t("GitHub Actions 실행 기록이 없습니다")) }
                ForEach(limit.map { Array(runs.prefix($0)) } ?? runs) { r in
                    PanelDivider()
                    if let actions = store.workflows {
                        RunRow(repo: repo.nwo, original: r, actions: actions)
                    }
                }
                if let limit, runs.count > limit {
                    PanelDivider()
                    Button(L10n.t("CI 탭에서 전체 보기")) { tab = .ci }
                        .buttonStyle(ACENTLinkButtonStyle())
                        .padding(.horizontal, 12).padding(.vertical, 8)
                }
            } else {
                LoadingLine(text: L10n.t("실행 기록을 불러오는 중"))
            }
        }
    }

    @ViewBuilder
    private var projectsTab: some View {
        Panel(title: L10n.t("이 저장소가 연결된 프로젝트"), count: "\(linkedProjects.count)") {
            if linkedProjects.isEmpty { EmptyLine(text: L10n.t("연결된 프로젝트가 없습니다")) }
            ForEach(linkedProjects) { p in
                PanelDivider()
                Button { store.section = .project(p.id) } label: {
                    HStack {
                        Image(systemName: "rectangle.split.3x1").foregroundStyle(Theme.accent)
                        Text(p.title)
                        Text(p.owner).font(fonts.caption).foregroundStyle(Theme.fgMuted)
                        Spacer()
                        Text(L10n.itemCount(p.itemCount)).font(fonts.caption).foregroundStyle(Theme.fgMuted)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct RunRow: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    let repo: String
    let original: RunNode
    let actions: WorkflowActions
    @State private var confirmation: RunNode?
    @State private var jobs: RunJobsWorkspace?
    @State private var showingJobs = false

    var body: some View {
        let run = actions.current(original)
        let busy = actions.busy.contains(run.id)
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Button { store.open(URL(string: run.html_url)) } label: {
                    HStack(spacing: 9) {
                        Dot(color: ciColor(run.stateForDot))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("\(run.name ?? original.name ?? L10n.t("워크플로")) #\(run.run_number) · \(run.display_title ?? original.display_title ?? run.event ?? "Actions")")
                                .lineLimit(1)
                            Text(["\(run.head_branch ?? original.head_branch ?? "–")", String(run.head_sha.prefix(8)), L10n.attempt(run.run_attempt), Fmt.rel(Fmt.date(run.updated_at))].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(fonts.caption).foregroundStyle(Theme.fgMuted).lineLimit(1)
                        }
                        Spacer()
                        Text(run.conclusion ?? run.status ?? "").font(fonts.caption).foregroundStyle(Theme.fgMuted)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.t("GitHub에서 실행 기록 열기"))
                if busy { ProgressView().controlSize(.small) }
                if run.canRetry {
                    Button(L10n.t("실패 작업 재실행")) { confirmation = run }
                        .controlSize(.small)
                        .disabled(!actions.canRetry(run, repo: repo))
                }
                Button { Task { await actions.refresh(run, repo: repo) } } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(ACENTIconButtonStyle()).disabled(busy).help(L10n.t("실행 상태 다시 조회"))
                Button(showingJobs ? L10n.t("작업 단계 숨기기") : L10n.t("작업 단계 보기")) {
                    showingJobs.toggle()
                    if showingJobs, jobs == nil { jobs = actions.jobsWorkspace(repo: repo, runID: run.id) }
                }
                .buttonStyle(ACENTLinkButtonStyle())
            }
            if let pending = actions.pending[run.id], !pending.isEmpty {
                ForEach(pending) { deployment in
                    DeploymentApprovalRow(item: PendingApproval(repo: repo, run: run, deployment: deployment))
                }
            }
            if showingJobs, let jobs {
                RunJobsView(
                    jobs: jobs.jobs,
                    loading: jobs.loading,
                    problem: jobs.problem,
                    logs: jobs.logs,
                    logErrors: jobs.logErrors,
                    logLoading: jobs.logLoading,
                    expandedJob: Binding(get: { jobs.expandedJob }, set: { jobs.expandedJob = $0 }),
                    openLogs: { job in Task { await jobs.loadLogs(for: job) } }
                )
                .task(id: showingJobs) {
                    guard showingJobs else { return }
                    await jobs.load()
                    while !Task.isCancelled && jobs.shouldPoll {
                        do { try await Task.sleep(for: ActionPoll.interval) } catch { return }
                        guard !Task.isCancelled, showingJobs else { return }
                        await jobs.load()
                    }
                }
            }
            if let message = actions.messages[run.id] {
                Text(message).font(fonts.caption).foregroundStyle(Theme.fgMuted)
            }
            if let error = actions.errors[run.id] {
                Text(error).font(fonts.caption).foregroundStyle(Theme.danger)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .contextMenu {
            ForEach(ContextMenus.ciRun(run: run, canRetry: actions.canRetry(run, repo: repo), busy: busy)) { entry in
                if entry.dividerBefore { Divider() }
                switch entry.action {
                case .openGitHub:
                    Button(entry.title) { store.open(URL(string: run.html_url)) }
                case .copyLink:
                    Button(entry.title) { store.copy(run.html_url) }
                case .retryFailedJobs:
                    Button(entry.title) { confirmation = run }
                        .disabled(!entry.enabled)
                        .help(entry.help ?? "")
                default:
                    EmptyView()
                }
            }
        }
        .alert(item: $confirmation) { snapshot in
            let title = "\(snapshot.name ?? L10n.t("워크플로")) #\(snapshot.run_number)"
            let text = L10n.retryConfirmBody(repo: repo, branch: snapshot.head_branch ?? "–", title: title, attempt: snapshot.run_attempt, sha: snapshot.head_sha)
            return Alert(title: Text(L10n.t("실패한 작업을 다시 실행할까요?")), message: Text(text),
                         primaryButton: .default(Text(L10n.t("재실행"))) {
                             Task { await actions.retry(snapshot, repo: repo) }
                         }, secondaryButton: .cancel(Text(L10n.t("취소"))))
        }
        .onDisappear { jobs?.invalidate() }
        .task(id: "\(run.id)-\(run.run_attempt)-\(store.pendingApprovals.map(\.id).joined())") {
            await actions.loadPending(run, repo: repo)
        }
        .task(id: run.run_attempt) {
            guard actions.messages[run.id] != nil, run.status != "completed" else { return }
            for _ in 0..<12 {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                guard actions.current(original).status != "completed" else { return }
                await actions.refresh(run, repo: repo)
            }
        }
    }
}
