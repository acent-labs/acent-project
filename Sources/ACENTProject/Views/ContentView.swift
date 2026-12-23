import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @Environment(AppStore.self) private var store
    @State private var columnVisibility: NavigationSplitViewVisibility = .all

    private var sidebarVisibility: SidebarVisibility {
        SidebarVisibility.fromSplit(detailOnly: columnVisibility == .detailOnly)
    }

    var body: some View {
        @Bindable var store = store
        NavigationSplitView(columnVisibility: $columnVisibility) {
            Sidebar(
                toggleVisibility: sidebarVisibility,
                onToggleSidebar: toggleSidebar
            )
                .navigationSplitViewColumnWidth(min: Sidebar.minWidth, ideal: 230, max: 300)
                // 시스템 토글은 창이 좁으면 "사이드바 가리기" 문구와 테두리를 함께 보여 준다.
                .toolbar(removing: .sidebarToggle)
        } detail: {
            ZStack {
                // 콘텐츠 영역을 가장 밝게: 디자인 시스템 바탕색
                Theme.canvas.ignoresSafeArea()
                switch store.auth {
                case .ready:
                    VStack(spacing: 0) {
                        ConnectionBanner()
                        detail
                    }
                case .disconnected:
                    VStack(spacing: 0) {
                        ConnectionBanner()
                        ContentUnavailableView {
                            Label("GitHub에 연결할 수 없습니다", systemImage: "wifi.exclamationmark")
                        } description: {
                            Text("로그인은 유지됩니다. 연결되면 자동으로 다시 불러옵니다.")
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                case .checking:
                    ProgressView("GitHub에 연결하는 중").frame(maxWidth: .infinity, maxHeight: .infinity)
                case let .missing(msg):
                    ConnectView(message: msg)
                }
            }
        }
        .toolbar {
            // 접힌 뒤에만 창 왼쪽 위에 펼치기 아이콘을 둔다. 펼친 동안의 접기 아이콘은 사이드바 머리글에 있다.
            if sidebarVisibility.togglePlacement == .windowTopLeading {
                ToolbarItem(placement: .navigation) {
                    SidebarToggleButton(visibility: sidebarVisibility, action: toggleSidebar)
                        .keyboardShortcut("s", modifiers: [.command, .control])
                }
            }
            ToolbarItem(placement: .primaryAction) {
                SettingsLink { Label("설정", systemImage: "gearshape") }
                    .buttonStyle(.automatic)
                    .help("설정 (⌘,)")
            }
            ToolbarItem(placement: .primaryAction) {
                ReferenceWarningIndicator()
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await store.refreshAll() }
                } label: {
                    if store.isRefreshing { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
                }
                .buttonStyle(.automatic)
                .help("새로고침 (⌘R)")
                .disabled(store.auth != .ready || store.isRefreshing)
            }
        }
        .sheet(item: $store.openItem, onDismiss: store.itemDismissed) { ref in
            ItemDetailSheet(ref: ref)
        }
        .sheet(item: $store.projectIssue, onDismiss: store.closeProjectIssue) { session in
            ProjectIssueSheet(session: session)
        }
        .sheet(item: $store.pull, onDismiss: store.pullDismissed) { desk in
            PullDetailView(desk: desk, project: store.pullProject)
        }
        .task {
            await store.connectOnLaunch()
            // 10분마다 자동 새로고침
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(600))
                if store.auth == .ready { await store.refreshAll() }
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        switch store.section ?? .dashboard {
        case .home: ProjectHomeView(home: store.home)
        case .dashboard: DashboardView()
        case .issues:
            if let issues = store.issues {
                IssuesView(desk: issues).id(ObjectIdentifier(issues))
            }
        case .repos: ReposView()
        case let .project(id): ProjectView(projectId: id).id(id)
        }
    }

    private func toggleSidebar() {
        columnVisibility = sidebarVisibility.toggled == .collapsed ? .detailOnly : .all
    }
}

/// 창 위쪽 사이드바 접기·펼치기. 아이콘만 보이고 테두리는 없다.
private struct SidebarToggleButton: View {
    let visibility: SidebarVisibility
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(visibility.toggleTitle, systemImage: visibility.toggleSymbolName)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(ACENTIconButtonStyle(bordered: false))
        .help(visibility.toggleHelp)
        .accessibilityLabel(visibility.toggleAccessibilityLabel)
    }
}

/// 사이드바 메뉴 아이콘. 모두 SF Symbols 외곽선형(채움 없음)으로 맞춘다.
enum SidebarIcon: String, CaseIterable {
    case home = "house"
    case dashboard = "tray"
    case issues = "smallcircle.filled.circle"
    case repos = "book.closed"
    case savedView = "bookmark"
    case project = "rectangle.split.3x1"
}

struct Sidebar: View {
    static let minWidth: CGFloat = 200
    static let logoInset: CGFloat = 16
    /// 조직 전환기 줄 오른쪽의 사이드바 접기 아이콘 자리. 전환기·워드마크와 겹치지 않게 비워 둔다.
    static let toggleReserve: CGFloat = 28

    static func logoCapHeight(_ bodyPoints: CGFloat) -> CGFloat { min(bodyPoints * 0.625, 10) }

    var toggleVisibility: SidebarVisibility = .expanded
    var onToggleSidebar: () -> Void = {}

    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    @State private var renamingView: SavedHomeView?
    @State private var renameText = ""

    private func row(_ title: String, icon: SidebarIcon, count: Int? = nil, help: String? = nil, tag: Selection) -> some View {
        SidebarRow(title: title, icon: icon, count: count, helpText: help, selected: selection.wrappedValue == tag) {
            selection.wrappedValue = tag
        }
    }

    private enum Selection: Hashable {
        case page(AppSection)
        case saved(UUID)
    }

    private var selection: Binding<Selection?> {
        Binding(get: {
            if store.section == .home, store.home.showWork,
               let saved = store.home.views.first(where: { $0.filter == store.home.filter }) {
                return .saved(saved.id)
            }
            return store.section.map(Selection.page)
        }, set: { target in
            switch target {
            case let .page(section):
                if section == .home { store.home.showWork = false }
                store.section = section
            case let .saved(id):
                if let view = store.home.views.first(where: { $0.id == id }) {
                    store.home.open(view.filter)
                    store.section = .home
                }
            case nil: break
            }
        })
    }

    var body: some View {
        let hot = store.sidebarHotCount
        let open = store.orderedSidebarProjects

        VStack(spacing: 0) {
            header
            ScrollView {
                navigation(hot: hot, open: open)
            }
            .scrollIndicators(.never)
            footer
        }
        .background(Theme.bgGrayTint.ignoresSafeArea())
        .overlay(alignment: .trailing) { BorderLineVertical() }
        .alert("보기 이름 바꾸기", isPresented: Binding(
            get: { renamingView != nil },
            set: { if !$0 { renamingView = nil } }
        )) {
            TextField("이름", text: $renameText)
            Button("저장") {
                if let renamingView { store.home.rename(renamingView.id, to: renameText) }
                renamingView = nil
            }
            Button("취소", role: .cancel) { renamingView = nil }
        }
    }

    /// 조직 전환기를 맨 위 왼쪽에 두고, 워드마크는 그 아래 줄에 둔다.
    /// 한 줄에 나란히 두면 가장 좁은 사이드바에서 워드마크와 겹친다.
    /// 접기 아이콘은 전환기 줄 오른쪽의 `toggleReserve`에 둔다.
    private var header: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                if store.auth == .ready {
                    OrganizationSwitcherMenu()
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Spacer(minLength: 0)
                }
                if toggleVisibility.togglePlacement == .sidebarHeader {
                    SidebarToggleButton(visibility: toggleVisibility, action: onToggleSidebar)
                        .frame(width: Self.toggleReserve, height: Self.toggleReserve)
                        .keyboardShortcut("s", modifiers: [.command, .control])
                }
            }
            ACENTProjectWordmark(capHeight: Self.logoCapHeight(fonts.points))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Self.logoInset + 6)
        .padding(.top, 4)
        .padding(.bottom, Space.lg)
    }

    private func navigation(hot: Int, open: [ProjectSummary]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            row("프로젝트 홈", icon: .home, tag: .page(.home))
            row("현황·팔로업", icon: .dashboard, count: hot, tag: .page(.dashboard))
            row("이슈", icon: .issues, tag: .page(.issues))
            row("저장소", icon: .repos, count: store.visibleRepos.count, tag: .page(.repos))
            if !store.home.views.isEmpty {
                SidebarSection(title: "저장한 보기")
                ForEach(Array(store.home.views.enumerated()), id: \.element.id) { index, view in
                    row(view.name, icon: .savedView, tag: .saved(view.id))
                        .contextMenu {
                            ForEach(ContextMenus.savedView(index: index, count: store.home.views.count)) { entry in
                                if entry.dividerBefore { Divider() }
                                switch entry.action {
                                case .renameSavedView:
                                    Button(entry.title) {
                                        renameText = view.name
                                        renamingView = view
                                    }
                                case .moveSavedViewUp:
                                    Button(entry.title) { store.home.moveView(view.id, by: -1) }
                                        .disabled(!entry.enabled)
                                        .help(entry.help ?? "")
                                case .moveSavedViewDown:
                                    Button(entry.title) { store.home.moveView(view.id, by: 1) }
                                        .disabled(!entry.enabled)
                                        .help(entry.help ?? "")
                                case .deleteSavedView:
                                    Button(entry.title) { store.home.remove(view.id) }
                                default:
                                    EmptyView()
                                }
                            }
                        }
                        .modifier(SidebarReorderDrop(
                            kind: .savedView, id: view.id.uuidString,
                            onDrop: { dragged in
                                guard let uuid = UUID(uuidString: dragged) else { return false }
                                store.home.moveView(id: uuid, onto: view.id)
                                return true
                            }))
                }
            }
            SidebarSection(title: "프로젝트")
            if store.projects == nil, store.auth == .ready {
                Text("불러오는 중").font(fonts.callout).foregroundStyle(Theme.fgMuted).padding(.horizontal, 10)
            } else if case .disconnected = store.auth {
                Text("연결 안 됨").font(fonts.callout).foregroundStyle(Theme.fgMuted).padding(.horizontal, 10)
            } else if let err = store.projectsError, open.isEmpty {
                Text(err).font(fonts.caption).foregroundStyle(Theme.danger).padding(.horizontal, 10)
            } else if open.isEmpty {
                Text(store.hiddenSidebarProjectCount > 0 && !store.showHiddenSidebarProjects
                     ? "표시할 프로젝트가 없습니다"
                     : "열린 프로젝트가 없습니다")
                    .font(fonts.callout).foregroundStyle(Theme.fgMuted).padding(.horizontal, 10)
            }
            ForEach(Array(open.enumerated()), id: \.element.id) { index, p in
                // 메뉴는 안쪽 행에, 드래그는 바깥 컨테이너에 두어 제스처가 서로를 기다리지 않게 한다.
                row(p.title, icon: .project, help: "\(p.owner) · 항목 \(p.itemCount)", tag: .page(.project(p.id)))
                    .opacity(store.isSidebarProjectHidden(p.id) ? 0.55 : 1)
                    .contextMenu {
                        ForEach(ContextMenus.sidebarProject(
                            hasURL: p.url != nil,
                            index: index,
                            count: open.count,
                            hidden: store.isSidebarProjectHidden(p.id),
                            canRefresh: store.canRefreshProject,
                            refreshHelp: store.refreshProjectHelp,
                            canAddItem: store.canAddProjectItem,
                            addItemHelp: store.addProjectItemHelp
                        )) { entry in
                            if entry.dividerBefore { Divider() }
                            switch entry.action {
                            case .openBoard:
                                Button(entry.title) { openSidebarProject(p.id, mode: .board) }
                            case .openTable:
                                Button(entry.title) { openSidebarProject(p.id, mode: .table) }
                            case .openGantt:
                                Button(entry.title) { openSidebarProject(p.id, mode: .gantt) }
                            case .openInsights:
                                Button(entry.title) { openSidebarProject(p.id, mode: .insight) }
                            case .openGitHub:
                                if let url = p.url {
                                    Button(entry.title) { runAfterMenu { store.open(url) } }
                                }
                            case .copyLink:
                                if let url = p.url {
                                    Button(entry.title) { runAfterMenu { store.copy(url.absoluteString) } }
                                }
                            case .refreshProject:
                                Button(entry.title) { runAfterMenu { Task { await store.refreshProject(p.id) } } }
                                    .disabled(!entry.enabled)
                                    .help(entry.help ?? "")
                            case .addProjectItem:
                                Button(entry.title) { runAfterMenu { store.requestNewProjectItem(p.id) } }
                                    .disabled(!entry.enabled)
                                    .help(entry.help ?? "")
                            case .moveSidebarProjectUp:
                                Button(entry.title) { runAfterMenu { store.moveSidebarProject(id: p.id, by: -1) } }
                                    .disabled(!entry.enabled)
                                    .help(entry.help ?? "")
                            case .moveSidebarProjectDown:
                                Button(entry.title) { runAfterMenu { store.moveSidebarProject(id: p.id, by: 1) } }
                                    .disabled(!entry.enabled)
                                    .help(entry.help ?? "")
                            case .hideSidebarProject:
                                Button(entry.title) { runAfterMenu { store.hideSidebarProject(p.id) } }
                            case .unhideSidebarProject:
                                Button(entry.title) { runAfterMenu { store.unhideSidebarProject(p.id) } }
                            default:
                                EmptyView()
                            }
                        }
                    }
                    .modifier(SidebarReorderDrop(
                        kind: .project, id: p.id,
                        onDrop: { dragged in
                            store.moveSidebarProject(id: dragged, onto: p.id)
                            return true
                        }))
            }
            if store.hiddenSidebarProjectCount > 0 {
                Button {
                    store.showHiddenSidebarProjects.toggle()
                } label: {
                    Text(store.showHiddenSidebarProjects
                         ? "숨긴 프로젝트 접기"
                         : "숨긴 프로젝트 \(store.hiddenSidebarProjectCount)개 보기")
                        .font(fonts.caption)
                        .foregroundStyle(Theme.fgMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.plain)
                .help(store.showHiddenSidebarProjects
                      ? "숨긴 프로젝트를 사이드바에서 다시 접습니다."
                      : "숨긴 프로젝트를 사이드바에 잠시 표시합니다.")
            }
        }
        .padding(.horizontal, Space.md)
        .padding(.bottom, Space.lg)
    }

    /// 메뉴가 닫힌 다음 화면을 바꿔, 닫힘 애니메이션과 프로젝트 레이아웃이 겹치지 않게 한다.
    private func openSidebarProject(_ id: String, mode: ProjectMode) {
        runAfterMenu { store.openProject(id, mode: mode) }
    }

    private func runAfterMenu(_ action: @escaping () -> Void) {
        DispatchQueue.main.async(execute: action)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 2) {
            #if ACENT_PROJECT_UPDATER
            UpdateIndicatorButton()
            #endif
            Text("\(AppIdentity.name)  \(AppVersion.current)").font(fonts.caption.weight(.semibold)).monospacedDigit()
            if store.auth == .ready {
                Text("\(store.login) · \(store.authLabel)")
                let unknown = store.orgs.isEmpty && (store.projects == nil || store.projectsError != nil)
                let organizationCount = unknown ? "조직 미확인" : "조직 \(store.orgs.count)곳"
                Text(organizationCount + " · " + (store.lastRefresh.map { Fmt.rel($0) + " 동기화" } ?? "동기화 중"))
                if !store.hasProjectScope {
                    Text("프로젝트 권한 없음 (설정 참고)").foregroundStyle(Theme.warning)
                }
            }
        }
        .font(fonts.caption)
        .foregroundStyle(Theme.fgMuted)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.xl).padding(.vertical, Space.md)
        .overlay(alignment: .top) { BorderLine() }
    }
}

private struct SidebarDragItem: Codable, Hashable, Transferable {
    enum Kind: String, Codable { case savedView, project }
    var kind: Kind
    var id: String

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
    }
}

private struct SidebarReorderDrop: ViewModifier {
    let kind: SidebarDragItem.Kind
    let id: String
    let onDrop: (String) -> Bool
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .draggable(SidebarDragItem(kind: kind, id: id))
            .dropDestination(for: SidebarDragItem.self) { items, _ in
                guard let item = items.first, item.kind == kind, item.id != id else { return false }
                return onDrop(item.id)
            } isTargeted: { targeted = $0 }
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: Radius.md).stroke(Theme.accent, lineWidth: 1)
                }
            }
    }
}

/// Linear 워크스페이스 전환기처럼 현재 조직 이름을 보여 주고, 누르면 조직을 고른다.
private struct OrganizationSwitcherMenu: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    @State private var hovering = false

    private var choices: [OrganizationSwitcher.Choice] {
        OrganizationSwitcher.choices(login: store.login, organizationLogins: store.orgs.map(\.login))
    }

    private var title: String { OrganizationSwitcher.title(for: store.organizationFilter) }

    var body: some View {
        Menu {
            Picker(OrganizationSwitcher.menuTitle, selection: Binding(
                get: { store.organizationFilter },
                set: { store.selectOrganization($0) }
            )) {
                ForEach(Array(choices.enumerated()), id: \.offset) { _, choice in
                    Text(choice.title).tag(choice.filter)
                }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: Space.sm) {
                Text(OrganizationSwitcher.mark(for: store.organizationFilter))
                    .font(fonts.font(11, .semibold))
                    .foregroundStyle(Theme.fg)
                    .frame(width: fonts.px(22), height: fonts.px(22))
                    .background(Theme.bgBlueTint, in: RoundedRectangle(cornerRadius: Radius.sm))
                Text(title)
                    .font(fonts.font(13, .semibold))
                    .foregroundStyle(Theme.fg)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: fonts.px(9), weight: .semibold))
                    .foregroundStyle(Theme.fgMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background {
                RoundedRectangle(cornerRadius: Radius.md)
                    .fill(hovering ? Theme.hoverFill : .clear)
            }
            .contentShape(RoundedRectangle(cornerRadius: Radius.md))
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Motion.fast, value: hovering)
        .accessibilityLabel(OrganizationSwitcher.menuTitle)
        .accessibilityValue(title)
        .help("조직 선택")
    }
}

private struct SidebarSection: View {
    let title: String

    var body: some View {
        Eyebrow(title)
            .padding(.horizontal, 10)
            .padding(.top, Space.lg)
            .padding(.bottom, Space.xs)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct SidebarRow: View {
    @Environment(\.deskFonts) private var fonts
    let title: String
    let icon: SidebarIcon
    var count: Int?
    var helpText: String? = nil
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let button = Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon.rawValue)
                    .symbolRenderingMode(.monochrome)
                    .font(.system(size: fonts.px(14), weight: .regular))
                    .foregroundStyle(selected ? Theme.accent : Theme.fgMuted)
                    .frame(width: fonts.px(16))
                Text(title)
                    .font(selected ? fonts.font(14, .semibold) : fonts.callout)
                    .foregroundStyle(Theme.fg)
                    .lineLimit(1)
                Spacer(minLength: Space.xs)
                if let count, count > 0 {
                    Text("\(count)")
                        .font(.system(size: fonts.px(11), weight: .regular, design: .monospaced))
                        .foregroundStyle(Theme.fgMuted)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background {
                RoundedRectangle(cornerRadius: Radius.md)
                    .fill(selected ? Theme.navActive : (hovering ? Theme.hoverFill : .clear))
                    .acentShadow(selected ? .xs : ShadowToken(y: 0, blur: 0, alpha: 0))
            }
            .contentShape(RoundedRectangle(cornerRadius: Radius.md))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(Motion.fast, value: hovering)
        .accessibilityAddTraits(selected ? .isSelected : [])

        if let helpText {
            button.help(helpText)
        } else {
            button
        }
    }
}

/// 연결 띠 (#91). 로그인 화면으로 가지 않는 문제를 한 곳에서 알린다.
/// - 연결 안 됨: 로그인은 유지하고 자동으로 다시 시도한다.
/// - 토큰 거부: 웹 로그인은 [GitHub로 다시 로그인], gh CLI·PAT는 [설정 열기].
/// - 키체인 저장 실패: 다음 실행에서 다시 로그인해야 할 수 있음을 알린다.
struct ConnectionBanner: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(\.openSettings) private var openSettings
    @Environment(AppStore.self) private var store

    var body: some View {
        if case let .disconnected(reason) = store.auth {
            strip(reason.isEmpty ? "GitHub에 연결할 수 없습니다." : "GitHub에 연결할 수 없습니다. \(reason)",
                  icon: "wifi.exclamationmark", tone: Theme.warning, fill: Theme.warningFill) {
                if store.reconnecting {
                    ProgressView().controlSize(.small)
                    Text("다시 연결하는 중").foregroundStyle(Theme.fgMuted)
                } else if let at = store.reconnectAt {
                    (Text(at, style: .relative) + Text(" 뒤 다시 시도")).foregroundStyle(Theme.fgMuted).monospacedDigit()
                }
                Button("지금 다시 시도") { Task { await store.connect() } }
                    .buttonStyle(ACENTButtonStyle(.ghost, size: .sm))
                    .disabled(store.reconnecting || store.signIn.busy)
            }
        }
        if store.authNotices.contains(.sessionRejected) {
            if store.authSource == .github && store.canSignInWithGitHub {
                strip("GitHub 로그인이 만료되었거나 취소됐습니다. 다시 로그인하면 보던 화면을 유지합니다.",
                      icon: "person.crop.circle.badge.exclamationmark", tone: Theme.danger, fill: Theme.dangerFill) {
                    Button {
                        store.startGitHubLogin()
                        openSettings()
                    } label: {
                        Label("GitHub로 다시 로그인", systemImage: "person.crop.circle")
                    }
                    .buttonStyle(ACENTButtonStyle(.accent, size: .sm))
                    .disabled(store.signIn.busy)
                }
            } else {
                strip("GitHub가 토큰을 거부했습니다. 터미널에서 gh auth login 을 다시 하거나 설정에서 새 토큰을 넣어 주세요.",
                      icon: "person.crop.circle.badge.exclamationmark", tone: Theme.danger, fill: Theme.dangerFill) {
                    Button {
                        openSettings()
                    } label: {
                        Label("설정 열기", systemImage: "gearshape")
                    }
                    .buttonStyle(ACENTButtonStyle(.accent, size: .sm))
                }
            }
        }
        if store.authNotices.contains(.keychainWriteFailed) {
            strip("갱신한 GitHub 로그인을 이 Mac의 키체인에 저장하지 못했습니다. 지금은 계속 쓸 수 있지만 다음 실행 때 다시 로그인해야 할 수 있습니다.",
                  icon: "key.slash", tone: Theme.warning, fill: Theme.warningFill) {
                Button("닫기") { store.dismissAuthNotice(.keychainWriteFailed) }
                    .buttonStyle(ACENTButtonStyle(.ghost, size: .sm))
            }
        }
    }

    private func strip<Actions: View>(_ message: String, icon: String, tone: Color, fill: Color,
                                      @ViewBuilder actions: () -> Actions) -> some View {
        HStack(spacing: Space.md) {
            Label(message, systemImage: icon)
                .foregroundStyle(tone)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.sm)
            actions()
        }
        .font(fonts.callout)
        .padding(.horizontal, 18)
        .padding(.vertical, Space.sm)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(fill)
        .overlay(alignment: .bottom) { BorderLine() }
        .accessibilityElement(children: .contain)
    }
}

/// 연결 전 화면 (토큰 없음 · 거부됨)
struct ConnectView: View {
    @Environment(\.deskFonts) private var fonts
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ACENTProjectWordmark(capHeight: 12)
                .padding(.bottom, 8)
            Text("저장소와 프로젝트를 한 창에서").font(fonts.title)
            Text("저장한 이슈와 댓글, 프로젝트 상태는 GitHub에 반영됩니다.")
                .foregroundStyle(Theme.fgMuted)
            if !message.isEmpty { Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning) }
            AuthSettings()
        }
        .padding(32)
        .frame(maxWidth: 640, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// 인증 설정 (설정 창과 연결 화면에서 함께 씀)
struct AuthSettings: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(\.openURL) private var openURL
    @Environment(AppStore.self) private var store
    @State private var pat = ""
    @State private var showOptions = false
    @State private var confirmingLogout = false

    private var accountDisplayName: String {
        guard let name = store.displayName, !name.isEmpty else { return store.login }
        return name
    }

    var body: some View {
        Form {
            if store.auth == .ready {
                Section {
                    HStack(alignment: .center, spacing: 12) {
                        if let avatarURL = store.avatarURL {
                            AsyncImage(url: avatarURL) { image in
                                image.resizable().aspectRatio(contentMode: .fill)
                            } placeholder: {
                                ProgressView().controlSize(.small)
                            }
                            .frame(width: 44, height: 44)
                            .clipShape(Circle())
                            .background(Theme.bgGrayTint, in: Circle())
                        }
                        VStack(alignment: .leading, spacing: 2) {
                            Text(accountDisplayName).font(fonts.headline)
                            Text("@\(store.login) · \(store.authLabel)").font(fonts.caption).foregroundStyle(Theme.fgMuted)
                        }
                        Spacer()
                        Button("로그아웃", role: .destructive) {
                            if store.authSource == .pat { confirmingLogout = true }
                            else { Task { await store.logout() } }
                        }
                        .buttonStyle(ACENTButtonStyle(.ghost, size: .sm))
                        .confirmationDialog("PAT 토큰을 지울까요?", isPresented: $confirmingLogout) {
                            Button("토큰도 지우기", role: .destructive) { Task { await store.logout(deletePATToken: true) } }
                            Button("연결만 끊기") { Task { await store.logout() } }
                            Button("취소", role: .cancel) {}
                        } message: {
                            Text("키체인에 저장한 PAT도 함께 지울 수 있습니다. 지우지 않으면 다른 로그인 방법에서 다시 사용할 수 있습니다.")
                        }
                    }
                    if store.authSource == .github {
                        HStack {
                            Text("GitHub 설정에서 이 앱의 권한을 취소할 수 있습니다.").font(fonts.caption).foregroundStyle(Theme.fgMuted)
                            Spacer()
                            Button("권한 취소 페이지 열기") { openURL(URL(string: "https://github.com/settings/applications")!) }
                                .buttonStyle(ACENTButtonStyle(.ghost, size: .sm))
                        }
                    }
                    if let scopes = store.scopes {
                        LabeledContent("토큰 스코프") { Text(scopes.isEmpty ? "없음" : scopes.joined(separator: ", ")) }
                    }
                    if !store.hasProjectScope && store.authLabel == "gh 로그인" {
                        Text("프로젝트를 읽으려면 터미널에서 다음 명령을 실행한 후 다시 연결하세요.")
                        HStack {
                            Text("gh auth refresh -s read:project").font(.system(size: fonts.points, design: .monospaced)).textSelection(.enabled)
                            Button("복사") { store.copy("gh auth refresh -s read:project") }
                        }
                    }
                    Button("다시 연결") { Task { await store.connect() } }
                        .disabled(store.signIn.busy)
                }
            }

            if !store.ignoredWarningOrganizations.isEmpty {
                Section("무시한 조직 경고") {
                    ForEach(Array(store.ignoredWarningOrganizations).sorted(), id: \.self) { organization in
                        HStack {
                            Text(organization)
                            Spacer()
                            Button("되돌리기") { store.restoreIgnoredOrganization(organization) }
                                .buttonStyle(ACENTLinkButtonStyle())
                        }
                    }
                    Button("모두 되돌리기") { store.restoreIgnoredOrganizations() }
                }
            }

            if !store.hiddenSidebarProjects.isEmpty {
                Section("숨긴 프로젝트") {
                    ForEach(store.hiddenSidebarProjects) { project in
                        HStack {
                            Text(project.title)
                            Spacer()
                            Button("사이드바에 다시 표시") { store.unhideSidebarProject(project.id) }
                                .buttonStyle(ACENTLinkButtonStyle())
                        }
                    }
                    Button("모두 다시 표시") { store.unhideAllSidebarProjects() }
                }
            }

            Section {
                switch store.signIn {
                case .requesting:
                    HStack {
                        ProgressView("인증 코드를 요청하는 중").controlSize(.small)
                        Spacer()
                        Button("취소") { store.cancelGitHubLogin() }
                    }
                case .waiting(let prompt):
                    VStack(alignment: .leading, spacing: 12) {
                        Text("GitHub에 아래 코드를 입력하고 앱 이름이 ‘\(AppIdentity.githubAppName)’인지 확인한 뒤 승인하세요. 코드는 다른 사람에게 보내지 마세요.")
                            .fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Text(prompt.code).font(.system(size: fonts.points + 8, weight: .semibold, design: .monospaced))
                                .tracking(2).textSelection(.enabled)
                            Spacer()
                            Text("만료 \(prompt.expires, style: .time)").foregroundStyle(Theme.fgMuted)
                            Button("복사") { store.copyDeviceCode(prompt) }
                                .buttonStyle(ACENTButtonStyle(.ghost, size: .sm))
                                .help("인증 코드를 클립보드에 복사합니다.")
                        }
                        .padding(12)
                        .background(Theme.bgGrayTint, in: RoundedRectangle(cornerRadius: Radius.md))
                        HStack {
                            Button {
                                store.openGitHubVerification(for: prompt) { openURL($0) }
                            } label: {
                                Label("GitHub에서 코드 입력", systemImage: "arrow.up.right.square")
                            }
                            .buttonStyle(ACENTButtonStyle(.accent, size: .sm))
                            .controlSize(.large)
                            Button("취소") { store.cancelGitHubLogin() }
                        }
                        if let copied = store.deviceCodeCopied {
                            Label(copied ? "코드를 복사했습니다." : "자동 복사에 실패했습니다. 위 코드를 직접 복사해 주세요.",
                                  systemImage: copied ? "checkmark.circle" : "exclamationmark.triangle")
                                .font(fonts.callout)
                                .foregroundStyle(copied ? Theme.success : Theme.warning)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text(GitHubDeviceFlow.verificationURL.absoluteString)
                            .font(fonts.caption).foregroundStyle(Theme.fgMuted).textSelection(.enabled)
                    }
                case .verifying:
                    ProgressView("GitHub 계정 확인 중").controlSize(.small)
                case .idle, .failed:
                    if store.canRetryConnection {
                        Button("다시 연결") { Task { await store.connect() } }
                    }
                    if store.auth == .ready {
                        Button("다른 계정으로 로그인") { Task { await store.switchGitHubAccount() } }
                            .buttonStyle(ACENTButtonStyle(.ghost, size: .sm))
                    } else {
                        Button { store.startGitHubLogin() } label: {
                            Label("GitHub로 로그인", systemImage: "person.crop.circle")
                                .font(fonts.headline)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(ACENTButtonStyle(.accent, size: .sm))
                        .controlSize(.large)
                        .disabled(!store.canSignInWithGitHub || store.auth == .checking)
                        if !store.canSignInWithGitHub {
                            Text(GitHubLoginError.notConfigured.localizedDescription)
                                .font(fonts.callout).foregroundStyle(Theme.fgMuted)
                        }
                    }
                    if case .failed(let reason) = store.signIn {
                        Label(reason, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.warning)
                    }
                }
            }

            Section {
                DisclosureGroup("다른 로그인 방법", isExpanded: $showOptions) {
                    VStack(alignment: .leading, spacing: 10) {
                        if Auth.ghExecutable() != nil {
                            Button("gh CLI 로그인") { Task { await store.useAlternative(.gh) } }
                        } else {
                            Text("gh CLI가 설치되어 있지 않습니다.").foregroundStyle(Theme.fgMuted)
                        }
                        RuleLine()
                        Text("개인 액세스 토큰(PAT)").font(fonts.callout.weight(.semibold))
                        SecureField("ghp_… 또는 github_pat_…", text: $pat)
                            .labelsHidden()
                            .acentField()
                            .accessibilityLabel("개인 액세스 토큰(PAT)")
                        HStack {
                            Button("키체인에 저장하고 연결") {
                                let value = pat
                                pat = ""
                                Task { await store.useAlternative(.pat, newPAT: value) }
                            }
                            .buttonStyle(ACENTButtonStyle(.accent, size: .sm))
                            .disabled(pat.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                            Button("저장한 토큰 사용") { Task { await store.useAlternative(.pat) } }
                            Spacer()
                            Button("삭제", role: .destructive) { Auth.deletePAT() }
                        }
                    }
                    .padding(.top, 6)
                }
                .disabled(store.signIn.busy || store.auth == .checking)
            }
            TypographySettings()
            LabeledContent("\(AppIdentity.name) 버전", value: AppVersion.current)
            if let commit = AppVersion.commit {
                LabeledContent("빌드 커밋") { Text(commit).monospaced().textSelection(.enabled) }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            if !store.canSignInWithGitHub { showOptions = true }
        }
    }
}

struct SettingsView: View {
    var body: some View {
        AuthSettings()
            .frame(width: 640, height: 580)
            .padding(.vertical, 8)
    }
}
