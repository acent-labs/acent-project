import ACENTProjectCore
import SwiftUI

struct PullsTab: View {
    @Environment(AppStore.self) private var store
    @State private var path: [PullRoute] = []
    @State private var pulls: [Work] = []
    @State private var loading = false
    @State private var error: String?
    @State private var reviewing: PendingApproval?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if !store.pendingApprovals.isEmpty {
                    Section(L10n.t("배포 승인 대기")) {
                        ForEach(store.pendingApprovals) { item in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(item.deployment.environment.name).font(IOSFont.headline)
                                Text("\(item.repo) · \(item.run.head_branch ?? "–")")
                                    .font(IOSFont.caption)
                                    .foregroundStyle(IOSTheme.fgMuted)
                                if item.canApprove {
                                    Button(L10n.t("배포 검토")) { reviewing = item }
                                        .buttonStyle(.borderedProminent)
                                } else {
                                    Text(L10n.t("이 배포 환경을 승인하거나 거절할 권한이 없습니다."))
                                        .font(IOSFont.caption)
                                        .foregroundStyle(IOSTheme.fgMuted)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                if let error {
                    Text(error).foregroundStyle(IOSTheme.danger)
                }
                Section(L10n.t("풀 리퀘스트")) {
                    ForEach(pulls) { work in
                        Button {
                            store.openPull(work)
                            path.append(.pull)
                        } label: {
                            PullRow(work: work)
                        }
                    }
                }
                Section("Actions") {
                    ForEach(store.visibleRepos.filter { !$0.isArchived }) { repo in
                        NavigationLink(value: PullRoute.repoRuns(repo.nwo)) {
                            HStack {
                                Text(repo.nwo)
                                Spacer()
                                CIChip(state: repo.ci)
                            }
                        }
                    }
                }
            }
            .iosThemedScrollBackground()
            .overlay { if loading && pulls.isEmpty { ProgressView() } }
            .navigationTitle(L10n.t("풀 리퀘스트"))
            .iosThemedNavigationBar()
            .toolbar { IOSRootToolbar() }
            .refreshable { await reload() }
            .task { await reload() }
            .onChange(of: store.organizationFilter) { _, _ in
                Task { await reload() }
            }
            .navigationDestination(for: PullRoute.self) { route in
                switch route {
                case .pull:
                    PullDetailHost()
                case .repoRuns(let nwo):
                    RepoRunsView(repo: nwo)
                case .run(let repo, let runID):
                    RunDetailView(repo: repo, runID: runID)
                }
            }
            .sheet(item: $reviewing) { item in
                DeploymentReviewSheet(item: item)
            }
        }
    }

    private func reload() async {
        loading = true
        error = nil
        defer { loading = false }
        await store.loadPendingApprovals()
        var collected: [Work] = []
        for repo in store.visibleRepos where !repo.isArchived {
            do {
                let work = try await store.loadRepoWork(repo.nwo)
                collected += work.prs
            } catch {
                self.error = error.localizedDescription
            }
        }
        pulls = collected.sorted { ($0.updated ?? .distantPast) > ($1.updated ?? .distantPast) }
    }
}

enum PullRoute: Hashable {
    case pull
    case repoRuns(String)
    case run(String, Int)
}

struct PullRow: View {
    let work: Work

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(work.numberLabel).font(IOSFont.caption.weight(.semibold))
                Text(work.repo ?? "").font(IOSFont.caption).foregroundStyle(IOSTheme.fgMuted)
                Spacer()
                CIChip(state: work.ci)
            }
            Text(work.title).font(IOSFont.body).foregroundStyle(IOSTheme.fg).multilineTextAlignment(.leading)
        }
        .padding(.vertical, 4)
    }
}

struct PullDetailHost: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        if let pull = store.pull {
            PullDetailView(workspace: pull)
                .onDisappear {
                    store.pull?.invalidate()
                    store.pull = nil
                    store.pullDismissed()
                }
        } else {
            ProgressView()
        }
    }
}

struct PullDetailView: View {
    @Bindable var workspace: PullWorkspace
    @State private var pane = 0
    @State private var checks: PullChecksWorkspace?

    var body: some View {
        Group {
            if let detail = workspace.detail {
                content(detail)
            } else if let problem = workspace.problem {
                ContentUnavailableView(problem, systemImage: "exclamationmark.triangle")
            } else {
                ProgressView()
            }
        }
        .iosCanvasBackground()
        .navigationTitle(workspace.target.reference)
        .navigationBarTitleDisplayMode(.inline)
        .iosThemedNavigationBar()
        .task { await workspace.refresh() }
        .refreshable { await workspace.refresh() }
        .onChange(of: workspace.detail?.headRefOid) { _, sha in
            if let sha {
                checks = workspace.makeChecks(headSHA: sha)
            }
        }
    }

    private func content(_ detail: PullDetail) -> some View {
        List {
            Section {
                Text(detail.title).font(IOSFont.title).foregroundStyle(IOSTheme.fg)
                HStack {
                    TagChip(text: detail.state)
                    CIChip(state: detail.statusCheckRollup?.state)
                    if let review = detail.reviewDecision {
                        TagChip(text: review)
                    }
                }
                Text("\(detail.headRefName) → \(detail.baseRefName)")
                    .font(IOSFont.caption)
                    .foregroundStyle(IOSTheme.fgMuted)
            }
            Picker("", selection: $pane) {
                Text(L10n.t("대화")).tag(0)
                Text(L10n.t("변경 파일")).tag(1)
                Text(L10n.t("검사")).tag(2)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)

            if pane == 0 {
                Section(L10n.t("본문")) {
                    MarkdownBody(text: detail.body, repository: detail.repository.nameWithOwner)
                }
                Section(L10n.t("댓글")) {
                    ForEach(workspace.comments) { comment in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(comment.author?.login ?? "").font(IOSFont.caption.weight(.semibold))
                            MarkdownBody(text: comment.body, repository: detail.repository.nameWithOwner)
                        }
                    }
                }
            } else if pane == 1 {
                Section {
                    ForEach(workspace.files) { file in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(file.filename).font(IOSFont.callout)
                            Text("+\(file.additions) −\(file.deletions)")
                                .font(IOSFont.caption)
                                .foregroundStyle(IOSTheme.fgMuted)
                        }
                    }
                    if workspace.nextPage != nil {
                        Button(L10n.t("더 보기")) { Task { await workspace.loadFiles() } }
                    }
                }
                .task { if workspace.files.isEmpty { await workspace.loadFiles() } }
            } else {
                Section {
                    if let checks {
                        PullChecksView(workspace: checks)
                    } else {
                        ProgressView()
                    }
                }
            }
            if let problem = workspace.problem {
                Section { Text(problem).foregroundStyle(IOSTheme.danger) }
            }
        }
        .iosThemedScrollBackground()
    }
}

struct RepoRunsView: View {
    @Environment(AppStore.self) private var store
    let repo: String
    @State private var runs: [RunNode] = []
    @State private var error: String?

    var body: some View {
        List {
            if let error { Text(error).foregroundStyle(IOSTheme.danger) }
            ForEach(runs, id: \.id) { run in
                NavigationLink(value: PullRoute.run(repo, run.id)) {
                    HStack {
                        Circle().fill(iosCIColor(run.stateForDot)).frame(width: 8, height: 8)
                        VStack(alignment: .leading) {
                            Text(run.display_title ?? run.name ?? "Actions").font(IOSFont.headline)
                            Text(run.head_branch ?? "").font(IOSFont.caption).foregroundStyle(IOSTheme.fgMuted)
                        }
                    }
                }
            }
        }
        .iosThemedScrollBackground()
        .navigationTitle(repo)
        .iosThemedNavigationBar()
        .navigationDestination(for: PullRoute.self) { route in
            if case .run(let repo, let runID) = route {
                RunDetailView(repo: repo, runID: runID)
            }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do { runs = try await store.loadRuns(repo) }
        catch { self.error = error.localizedDescription }
    }
}

struct RunDetailView: View {
    @Environment(AppStore.self) private var store
    let repo: String
    let runID: Int
    @State private var workspace: RunJobsWorkspace?
    @State private var reviewing: PendingApproval?

    var body: some View {
        List {
            if let pending = store.workflows?.pending[runID] {
                Section(L10n.t("배포 승인 대기")) {
                    ForEach(pending) { deployment in
                        let item = PendingApproval(
                            repo: repo,
                            run: store.workflows?.current(RunNode.placeholder(id: runID, repo: repo)) ?? RunNode.placeholder(id: runID, repo: repo),
                            deployment: deployment
                        )
                        if item.canApprove {
                            Button(L10n.t("배포 검토")) { reviewing = item }
                        } else {
                            Text(deployment.environment.name)
                        }
                    }
                }
            }
            if let workspace {
                JobsProgressView(workspace: workspace)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            } else {
                ProgressView()
            }
        }
        .iosThemedScrollBackground()
        .navigationTitle("Actions")
        .iosThemedNavigationBar()
        .task {
            if let workflows = store.workflows {
                workspace = workflows.jobsWorkspace(repo: repo, runID: runID)
            }
            if let run = try? await store.loadRuns(repo).first(where: { $0.id == runID }) {
                await store.workflows?.loadPending(run, repo: repo)
            }
        }
        .sheet(item: $reviewing) { DeploymentReviewSheet(item: $0) }
    }
}

private extension RunNode {
    static func placeholder(id: Int, repo: String) -> RunNode {
        RunNode(
            id: id,
            repository: .init(full_name: repo),
            workflow_id: 0,
            run_number: 0,
            run_attempt: 1,
            head_sha: "",
            name: nil,
            display_title: nil,
            status: nil,
            conclusion: nil,
            head_branch: nil,
            event: nil,
            html_url: "",
            updated_at: nil
        )
    }
}
