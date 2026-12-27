import ACENTProjectCore
import SwiftUI

struct ProjectsTab: View {
    @Environment(AppStore.self) private var store
    @Binding var selectedProjectID: String?
    @State private var path: [ProjectRoute] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if let selectedProjectID {
                    ProjectBoardView(projectID: selectedProjectID, path: $path, showsRootToolbar: true)
                        .id(selectedProjectID)
                } else {
                    projectList
                }
            }
            .navigationDestination(for: ProjectRoute.self) { route in
                switch route {
                case .board(let id):
                    ProjectBoardView(projectID: id, path: $path, showsRootToolbar: false)
                case .issue(let id):
                    IssueDetailView(issueID: id, desk: store.issues, projectID: currentProjectID)
                case .pull:
                    PullDetailHost()
                case .draft(let title):
                    Text(title).padding()
                }
            }
        }
        .onChange(of: selectedProjectID) { _, _ in
            path = []
        }
    }

    private var currentProjectID: String? {
        if let selectedProjectID { return selectedProjectID }
        for route in path.reversed() {
            if case .board(let id) = route { return id }
        }
        return nil
    }

    private var projectList: some View {
        List {
            if let error = store.projectsError {
                Text(error).foregroundStyle(IOSTheme.danger)
            }
            if store.visibleProjects.isEmpty && store.projects != nil {
                ContentUnavailableView(L10n.t("열린 프로젝트가 없습니다"), systemImage: "square.grid.2x2")
            }
            ForEach(store.visibleProjects.filter { !$0.closed }) { project in
                Button {
                    path.append(.board(project.id))
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(project.title).font(IOSFont.headline).foregroundStyle(IOSTheme.fg)
                        Text(L10n.ownerItems(owner: project.owner, count: project.itemCount))
                            .font(IOSFont.caption)
                            .foregroundStyle(IOSTheme.fgMuted)
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .iosThemedScrollBackground()
        .navigationTitle(L10n.t("프로젝트"))
        .iosThemedNavigationBar()
        .toolbar { IOSRootToolbar() }
        .refreshable { await store.refreshAll() }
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
    var showsRootToolbar = false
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
        .iosCanvasBackground()
        .navigationTitle(store.displayedProject(projectID)?.title ?? L10n.t("보드"))
        .navigationBarTitleDisplayMode(.inline)
        .iosThemedNavigationBar()
        .toolbar {
            if showsRootToolbar {
                IOSRootToolbar()
            }
        }
        .task {
            loading = true
            _ = await store.loadProject(projectID)
            loading = false
            #if DEBUG
            if store.login == "preview", path.isEmpty, let id = store.issues?.selectedID {
                path.append(.issue(id))
            }
            #endif
        }
        .refreshable { _ = await store.loadProject(projectID, force: true) }
    }

    @ViewBuilder
    private func board(_ project: Project) -> some View {
        let columns = ProjectStatusGrouping.columns(for: project).map { column in
            StatusBoardColumn(id: column.id, name: column.name, cards: column.items.map(StatusBoardCard.project))
        }
        StatusKanbanBoard(columns: columns, warning: store.projectErrors[project.id]) { card in
            if let item = project.items.first(where: { $0.id == card.id }) {
                open(item, in: project)
            }
        }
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
                .foregroundStyle(active ? IOSTheme.interactive : IOSTheme.fg)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(active ? IOSTheme.bgBlueTint : IOSTheme.bgGrayTint, in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
