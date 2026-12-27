import ACENTProjectCore
import SwiftUI

struct IssuesTab: View {
    @Environment(AppStore.self) private var store
    @State private var path: [IssueRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let desk = store.issues {
                    IssueListView(desk: desk, path: $path)
                } else {
                    ProgressView()
                }
            }
            .navigationTitle(L10n.t("이슈"))
            .navigationBarTitleDisplayMode(.inline)
            .iosThemedNavigationBar()
            .toolbar { IOSRootToolbar() }
            .navigationDestination(for: IssueRoute.self) { route in
                switch route {
                case .issue(let id):
                    IssueDetailView(issueID: id, desk: store.issues)
                case .pull:
                    if let desk = store.issues, let pull = desk.openedLinkedPull {
                        PullDetailView(workspace: pull)
                    } else {
                        PullDetailHost()
                    }
                }
            }
        }
    }
}

enum IssueRoute: Hashable {
    case issue(String)
    case pull
}

struct IssueListView: View {
    @Environment(AppStore.self) private var store
    @Bindable var desk: IssueWorkspace
    @Binding var path: [IssueRoute]
    @State private var search = ""

    var body: some View {
        VStack(spacing: 0) {
            issueFilters
            if let error = desk.error {
                Text(error)
                    .font(IOSFont.caption)
                    .foregroundStyle(IOSTheme.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
            }
            StatusKanbanBoard(
                columns: boardColumns,
                canLoadMore: desk.more,
                loadingMore: desk.loading,
                onLoadMore: { Task { await desk.loadNextPage() } }
            ) { card in
                path.append(.issue(card.id))
            }
        }
        .overlay {
            if desk.loading && desk.rows.isEmpty { ProgressView() }
        }
        .refreshable { await reloadBoard() }
        .task {
            search = desk.filter.search
            desk.organization = store.organizationFilter.selectedOrganization
            if desk.filter.state != .all { desk.filter.state = .all }
            if store.login != "preview" {
                await openBoard()
            } else if path.isEmpty, let id = desk.selectedID {
                path = [.issue(id)]
            }
        }
        .onChange(of: store.organizationFilter) { _, _ in
            desk.organization = store.organizationFilter.selectedOrganization
            Task { await reloadBoard() }
        }
        .onChange(of: desk.filter.repo) { _, _ in
            Task { await reloadBoard() }
        }
        .onChange(of: search) { _, value in
            desk.filter.search = value
        }
    }

    private var issueFilters: some View {
        HStack(spacing: 8) {
            Menu {
                Button(L10n.t("모든 저장소")) { desk.filter.repo = "" }
                ForEach(store.visibleRepos.filter { !$0.isArchived }) { repo in
                    Button(repo.nwo) { desk.filter.repo = repo.nwo }
                }
            } label: {
                HStack(spacing: 4) {
                    Text(desk.filter.repo.isEmpty ? L10n.t("모든 저장소") : desk.filter.repo)
                        .font(IOSFont.caption.weight(.semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                }
                .foregroundStyle(IOSTheme.fg)
                .padding(.horizontal, 8)
                .frame(minHeight: 36)
                .background(IOSTheme.bgGrayTint, in: Capsule())
            }
            .accessibilityLabel(L10n.t("저장소 선택"))
            TextField(L10n.t("검색"), text: $search)
                .font(IOSFont.caption)
                .textInputAutocapitalization(.never)
                .padding(.horizontal, 8)
                .frame(minHeight: 36)
                .background(IOSTheme.bgGrayTint, in: RoundedRectangle(cornerRadius: 8))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private var boardColumns: [StatusBoardColumn] {
        let issues = desk.rows.filter(desk.filter.matches)
        let projects = store.projectCache.keys.compactMap { store.displayedProject($0) }
        return IssueStatusGrouping.columns(issues: issues, projects: projects, repo: desk.filter.repo).map { column in
            StatusBoardColumn(
                id: column.id,
                name: column.name,
                cards: column.issues.map(StatusBoardCard.issue),
                complete: !desk.more
            )
        }
    }

    private func openBoard() async {
        await desk.loadBoardIfNeeded()
        await loadLinkedProjects()
    }

    private func reloadBoard() async {
        await desk.load()
        await loadLinkedProjects()
    }

    private func loadLinkedProjects() async {
        let repo = desk.filter.repo
        let ids = (store.projects ?? []).filter { summary in
            !summary.closed && (repo.isEmpty || summary.repos.contains(repo))
        }.map(\.id)
        for id in ids where store.projectCache[id] == nil {
            _ = await store.loadProject(id)
        }
    }
}

struct IssueRow: View {
    let issue: DeskIssue

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(issue.open ? L10n.t("열림") : L10n.t("닫힘"))
                    .font(IOSFont.caption.weight(.semibold))
                    .foregroundStyle(issue.open ? IOSTheme.success : IOSTheme.fgMuted)
                Text(issue.reference).font(IOSFont.caption).foregroundStyle(IOSTheme.fgMuted)
                Spacer()
                Text(L10n.comments(issue.comments.totalCount))
                    .font(IOSFont.caption)
                    .foregroundStyle(IOSTheme.fgMuted)
            }
            Text(issue.title).font(IOSFont.body).foregroundStyle(IOSTheme.fg).multilineTextAlignment(.leading)
            if !issue.labels.list.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(issue.labels.list) { label in
                            TagChip(text: label.name)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct IssueDetailView: View {
    @Environment(AppStore.self) private var store
    let issueID: String
    let desk: IssueWorkspace?
    var projectID: String? = nil
    @State private var pullPath = false

    var body: some View {
        Group {
            if let desk, let issue = desk.details[issueID] ?? desk.rows.first(where: { $0.id == issueID }) {
                detail(issue, desk: desk)
            } else if desk?.busyID == issueID {
                ProgressView()
            } else if let error = desk?.detailErrors[issueID] {
                ContentUnavailableView(error, systemImage: "exclamationmark.triangle")
            } else {
                ProgressView()
            }
        }
        .iosCanvasBackground()
        .navigationTitle(desk?.details[issueID]?.reference ?? L10n.t("이슈"))
        .navigationBarTitleDisplayMode(.inline)
        .iosThemedNavigationBar()
        .task(id: issueID) {
            await desk?.show(issueID)
            guard let issue = desk?.details[issueID] ?? desk?.rows.first(where: { $0.id == issueID }) else { return }
            await store.refreshClaudeImplementation(for: issue, force: true)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(ClaudeImplementation.pollInterval))
                await store.refreshClaudeImplementation(for: issue)
            }
        }
        .navigationDestination(isPresented: $pullPath) {
            if let pull = desk?.openedLinkedPull {
                PullDetailView(workspace: pull)
            }
        }
    }

    private func detail(_ issue: DeskIssue, desk: IssueWorkspace) -> some View {
        List {
            Section {
                Text(issue.title).font(IOSFont.title).foregroundStyle(IOSTheme.fg)
                Text(issue.repo).font(IOSFont.caption).foregroundStyle(IOSTheme.fgMuted)
                IssueMetadataEditor(desk: desk, issue: issue, projectID: projectID)
                Button {
                    store.openClaudeCode(for: issue)
                } label: {
                    Label(L10n.t("Claude로 구현"), systemImage: "chevron.left.forwardslash.chevron.right")
                        .font(IOSFont.callout.weight(.semibold))
                        .foregroundStyle(IOSTheme.interactive)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .buttonStyle(.plain)
                .accessibilityHint(L10n.t("Claude Code 클라우드를 열고 구현 프롬프트를 채웁니다. 내용을 확인한 뒤 Claude에서 보내세요."))
                ClaudeImplementationStatusBlock(desk: desk, issue: issue, pullPath: $pullPath)
                Rectangle()
                    .fill(IOSTheme.divider)
                    .frame(height: 1)
                    .padding(.top, 2)
            }
            Section(L10n.t("본문")) {
                MarkdownBody(text: issue.body ?? "", repository: issue.repo)
            }
            Section(L10n.linkedPulls(desk.linkedPulls[issueID]?.count ?? 0)) {
                if let error = desk.linkedPullErrors[issueID] {
                    Text(error).foregroundStyle(IOSTheme.danger)
                    Button(L10n.t("다시 시도")) { Task { await desk.show(issueID) } }
                }
                ForEach(desk.linkedPulls[issueID] ?? []) { pull in
                    Button {
                        desk.openLinkedPull(pull)
                        pullPath = true
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(pull.title).font(IOSFont.headline).foregroundStyle(IOSTheme.fg)
                            HStack {
                                Text(pull.reference).font(IOSFont.caption).foregroundStyle(IOSTheme.fgMuted)
                                TagChip(text: pull.stateLabel)
                                CIChip(state: pull.ci)
                            }
                        }
                    }
                }
            }
            Section(L10n.t("댓글")) {
                ForEach(desk.threads[issueID] ?? []) { comment in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(comment.author?.login ?? L10n.pick("알 수 없음", "Unknown"))
                            .font(IOSFont.caption.weight(.semibold))
                        MarkdownBody(text: comment.body, repository: issue.repo)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .iosThemedScrollBackground()
    }
}

private struct ClaudeImplementationStatusBlock: View {
    @Environment(AppStore.self) private var store
    let desk: IssueWorkspace
    let issue: DeskIssue
    @Binding var pullPath: Bool

    var body: some View {
        let _ = store.claudeImplementationRevision
        if let request = store.claudeImplementation(for: issue) {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.t("Claude 구현"))
                        .font(IOSFont.caption.weight(.semibold))
                        .foregroundStyle(IOSTheme.fgMuted)
                    TagChip(text: request.status.label)
                    Spacer()
                }
                Text(request.status.detail)
                    .font(IOSFont.caption)
                    .foregroundStyle(IOSTheme.fgMuted)
                    .fixedSize(horizontal: false, vertical: true)
                if request.pullNumber != nil {
                    Button(L10n.t("해당 PR 열기")) {
                        if let id = request.pullID, let number = request.pullNumber {
                            desk.openTrackedPull(id: id, repo: request.repository, number: number)
                            pullPath = true
                        } else {
                            store.open(request.pullURL)
                        }
                    }
                    .font(IOSFont.callout.weight(.semibold))
                    .foregroundStyle(IOSTheme.interactive)
                    if let reference = request.pullReference {
                        Text(reference).font(IOSFont.caption).foregroundStyle(IOSTheme.fgMuted)
                    }
                } else if let branchURL = request.branchURL {
                    Button(L10n.t("해당 브랜치 열기")) { store.open(branchURL) }
                        .font(IOSFont.callout.weight(.semibold))
                        .foregroundStyle(IOSTheme.interactive)
                    if let branch = request.branchName {
                        Text(branch).font(IOSFont.caption).foregroundStyle(IOSTheme.fgMuted)
                    }
                }
            }
            .padding(.top, 4)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(L10n.t("Claude 구현")) \(request.status.label)")
        }
    }
}
