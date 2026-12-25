import ACENTProjectCore
import SwiftUI

enum IOSTab: Hashable {
    case projects, issues, pulls, settings
}

struct MainTabView: View {
    @Environment(AppStore.self) private var store
    @State private var tab: IOSTab = .projects

    var body: some View {
        TabView(selection: $tab) {
            ProjectsTab()
                .tabItem { Label(L10n.t("프로젝트"), systemImage: "square.grid.2x2") }
                .tag(IOSTab.projects)
            IssuesTab()
                .tabItem { Label(L10n.t("이슈"), systemImage: "smallcircle.filled.circle") }
                .tag(IOSTab.issues)
            PullsTab()
                .tabItem { Label(L10n.t("풀 리퀘스트"), systemImage: "arrow.triangle.pull") }
                .tag(IOSTab.pulls)
            SettingsTab()
                .tabItem { Label(L10n.t("설정"), systemImage: "gearshape") }
                .tag(IOSTab.settings)
        }
        .task {
            await store.loadPendingApprovals()
        }
    }
}

struct ProjectsTab: View {
    @Environment(AppStore.self) private var store
    @State private var path: [ProjectRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if let error = store.projectsError {
                    Text(error).foregroundStyle(IOSTheme.danger)
                }
                if store.visibleProjects.isEmpty && store.projects != nil {
                    ContentUnavailableView(L10n.pick("프로젝트가 없습니다", "No projects"), systemImage: "square.grid.2x2")
                }
                ForEach(store.visibleProjects.filter { !$0.closed }) { project in
                    NavigationLink(value: ProjectRoute.board(project.id)) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(project.title).font(IOSFont.headline)
                            Text("\(project.owner) · \(project.itemCount)")
                                .font(IOSFont.caption)
                                .foregroundStyle(IOSTheme.fgMuted)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle(L10n.t("프로젝트"))
            .toolbar { toolbar }
            .refreshable { await store.refreshAll() }
            .navigationDestination(for: ProjectRoute.self) { route in
                switch route {
                case .board(let id):
                    ProjectBoardView(projectID: id, path: $path)
                case .issue(let id):
                    IssueDetailView(issueID: id, desk: store.issues)
                case .pull:
                    PullDetailHost()
                case .draft(let title):
                    Text(title).padding()
                }
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) { OrganizationSwitcherMenu() }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                Task { await store.refreshAll() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .disabled(store.isRefreshing)
        }
    }
}

enum ProjectRoute: Hashable {
    case board(String)
    case issue(String)
    case pull
    case draft(String)
}

struct ProjectBoardView: View {
    @Environment(AppStore.self) private var store
    let projectID: String
    @Binding var path: [ProjectRoute]
    @State private var statusFilter = ""
    @State private var loading = false

    var body: some View {
        Group {
            if let project = store.displayedProject(projectID) {
                board(project)
            } else if loading {
                ProgressView(L10n.t("프로젝트를 불러오는 중"))
            } else if let error = store.projectErrors[projectID] {
                ContentUnavailableView(error, systemImage: "exclamationmark.triangle")
            } else {
                ProgressView()
            }
        }
        .navigationTitle(store.displayedProject(projectID)?.title ?? L10n.t("보드"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            loading = true
            _ = await store.loadProject(projectID)
            loading = false
        }
        .refreshable { _ = await store.loadProject(projectID, force: true) }
    }

    @ViewBuilder
    private func board(_ project: Project) -> some View {
        let field = project.statusField
        let columns = columns(for: project, field: field)
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    FilterButton(title: L10n.t("전체"), active: statusFilter.isEmpty) { statusFilter = "" }
                    ForEach(columns, id: \.id) { column in
                        FilterButton(title: column.name, active: statusFilter == column.id) { statusFilter = column.id }
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
            }
            List {
                ForEach(columns.filter { statusFilter.isEmpty || $0.id == statusFilter }, id: \.id) { column in
                    Section(column.name) {
                        let items = project.items.filter { item in
                            let option = project.option(field, item)?.id ?? BoardDrag.unassignedID
                            return option == column.id
                        }
                        if items.isEmpty {
                            Text(L10n.pick("항목 없음", "No items")).foregroundStyle(IOSTheme.fgMuted)
                        }
                        ForEach(items) { item in
                            Button {
                                open(item, in: project)
                            } label: {
                                BoardCardRow(item: item)
                            }
                        }
                    }
                }
            }
        }
    }

    private func columns(for project: Project, field: PField?) -> [(id: String, name: String)] {
        var result = (field?.options ?? []).map { (id: $0.id, name: $0.name) }
        result.append((id: BoardDrag.unassignedID, name: L10n.t(BoardDrag.unassignedName)))
        return result
    }

    private func open(_ item: PItem, in project: Project) {
        switch ProjectCardOpen.destination(item.work) {
        case .issue(let id):
            path.append(.issue(id))
        case .pull:
            store.openPull(item.work, project: FollowRef(project: project, item: item, span: nil))
            path.append(.pull)
        case .sheet:
            path.append(.draft(item.work.title))
        }
    }
}

struct BoardCardRow: View {
    let item: PItem

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(item.work.kind.label)
                    .font(IOSFont.caption.weight(.semibold))
                    .foregroundStyle(IOSTheme.fgMuted)
                if !item.work.numberLabel.isEmpty {
                    Text(item.work.numberLabel).font(IOSFont.caption.weight(.semibold))
                }
                Spacer()
                CIChip(state: item.work.ci)
            }
            Text(item.work.title)
                .font(IOSFont.body)
                .foregroundStyle(IOSTheme.fg)
                .multilineTextAlignment(.leading)
            if let repo = item.work.repo {
                Text(repo).font(IOSFont.caption).foregroundStyle(IOSTheme.fgMuted)
            }
        }
        .padding(.vertical, 4)
    }
}

struct FilterButton: View {
    let title: String
    let active: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(IOSFont.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(active ? IOSTheme.bgBlueTint : IOSTheme.bgGrayTint, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
