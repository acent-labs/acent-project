import ACENTProjectCore
import SwiftUI

enum IOSSidebarDestination: Hashable {
    case projects
    case project(String)
    case issues
    case pulls
    case settings
}

struct IOSNavigationChrome {
    var sidebarVisibility: SidebarVisibility
    var toggleSidebar: () -> Void
}

private struct IOSNavigationChromeKey: EnvironmentKey {
    static let defaultValue = IOSNavigationChrome(sidebarVisibility: .expanded, toggleSidebar: {})
}

extension EnvironmentValues {
    var iosNavigationChrome: IOSNavigationChrome {
        get { self[IOSNavigationChromeKey.self] }
        set { self[IOSNavigationChromeKey.self] = newValue }
    }
}

struct IOSRootToolbar: ToolbarContent {
    @Environment(\.iosNavigationChrome) private var chrome
    @Environment(AppStore.self) private var store

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarLeading) {
            Button(action: chrome.toggleSidebar) {
                Image(systemName: chrome.sidebarVisibility.toggleSymbolName)
            }
            .accessibilityLabel(chrome.sidebarVisibility.toggleAccessibilityLabel)
            OrganizationSwitcherMenu()
        }
        ToolbarItem(placement: .topBarTrailing) {
            Button {
                Task { await store.refreshAll() }
            } label: {
                if store.isRefreshing {
                    ProgressView()
                } else {
                    Image(systemName: "arrow.clockwise")
                }
            }
            .disabled(store.isRefreshing)
            .accessibilityLabel(L10n.t("새로고침"))
        }
    }
}

struct MainShellView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var destination: IOSSidebarDestination = .projects
    @State private var regularSidebarOpen = true
    @State private var compactSidebarOpen = false

    private var isCompact: Bool { horizontalSizeClass != .regular }

    private var sidebarOpen: Bool {
        isCompact ? compactSidebarOpen : regularSidebarOpen
    }

    private var sidebarVisibility: SidebarVisibility {
        sidebarOpen ? .expanded : .collapsed
    }

    private var selectedProjectID: Binding<String?> {
        Binding(
            get: {
                if case .project(let id) = destination { return id }
                return nil
            },
            set: { id in
                destination = id.map(IOSSidebarDestination.project) ?? .projects
            }
        )
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                regularLayout
                if isCompact {
                    compactOverlay(width: proxy.size.width)
                }
            }
        }
        .background(IOSTheme.bg)
        .environment(\.iosNavigationChrome, IOSNavigationChrome(
            sidebarVisibility: sidebarVisibility,
            toggleSidebar: toggleSidebar
        ))
        .onChange(of: horizontalSizeClass) { _, _ in
            compactSidebarOpen = false
        }
        .task {
            restoreDestination()
            await store.loadPendingApprovals()
        }
        .onChange(of: store.section) { _, _ in
            restoreDestination()
        }
        .onChange(of: destination) { _, value in
            persistDestination(value)
        }
        .animation(.easeInOut(duration: 0.25), value: sidebarOpen)
        .animation(.easeInOut(duration: 0.25), value: isCompact)
    }

    private var regularLayout: some View {
        HStack(spacing: 0) {
            if !isCompact && regularSidebarOpen {
                sidebar(closesOnSelect: false)
                    .frame(width: 280)
                    .transition(.move(edge: .leading).combined(with: .opacity))
                Rectangle()
                    .fill(IOSTheme.divider)
                    .frame(width: 1)
                    .ignoresSafeArea()
            }
            destinationContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func compactOverlay(width: CGFloat) -> some View {
        if compactSidebarOpen {
            IOSTheme.acentDark.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture(perform: closeCompactSidebar)
                .accessibilityLabel(L10n.t("사이드바 닫기"))
                .accessibilityAddTraits(.isButton)
                .transition(.opacity)
            sidebar(closesOnSelect: true)
                .frame(width: min(320, width * 0.86))
                .frame(maxHeight: .infinity)
                .background(IOSTheme.bgGrayTint.ignoresSafeArea())
                .transition(.move(edge: .leading))
                .gesture(compactDismissDrag)
                .accessibilityAddTraits(.isModal)
        }
    }

    private var compactDismissDrag: some Gesture {
        DragGesture(minimumDistance: 20)
            .onEnded { value in
                if value.translation.width < -50 || value.predictedEndTranslation.width < -80 {
                    closeCompactSidebar()
                }
            }
    }

    @ViewBuilder
    private var destinationContent: some View {
        switch destination {
        case .projects, .project:
            ProjectsTab(selectedProjectID: selectedProjectID)
        case .issues:
            IssuesTab()
        case .pulls:
            PullsTab()
        case .settings:
            SettingsTab()
        }
    }

    private func sidebar(closesOnSelect: Bool) -> some View {
        IOSSidebarView(
            destination: $destination,
            showsDismissButton: closesOnSelect,
            onDismiss: closeCompactSidebar,
            onSelect: {
                if closesOnSelect { closeCompactSidebar() }
            }
        )
    }

    private func toggleSidebar() {
        if isCompact {
            compactSidebarOpen.toggle()
        } else {
            regularSidebarOpen.toggle()
        }
    }

    private func closeCompactSidebar() {
        compactSidebarOpen = false
    }

    private func restoreDestination() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-ACENTIssueDetailPreview") {
            destination = .issues
            return
        }
        if args.contains("-ACENTProjectIssueDetailPreview") {
            destination = .project("preview-project")
            return
        }
        #endif
        switch store.section {
        case .issues: destination = .issues
        case let .project(id): destination = .project(id)
        case .repos: destination = .pulls
        default: break
        }
    }

    private func persistDestination(_ value: IOSSidebarDestination) {
        switch value {
        case .projects: store.section = .home
        case let .project(id): store.section = .project(id)
        case .issues: store.section = .issues
        case .pulls: store.section = .repos
        case .settings: break
        }
    }
}

struct IOSSidebarView: View {
    @Environment(AppStore.self) private var store
    @Binding var destination: IOSSidebarDestination
    var showsDismissButton = false
    var onDismiss: () -> Void = {}
    var onSelect: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    row(
                        title: L10n.t("모든 프로젝트"),
                        icon: "square.grid.2x2",
                        selected: destination == .projects
                    ) {
                        select(.projects)
                    }
                    row(
                        title: L10n.t("이슈"),
                        icon: "smallcircle.filled.circle",
                        selected: destination == .issues
                    ) {
                        select(.issues)
                    }
                    row(
                        title: L10n.t("풀 리퀘스트"),
                        icon: "arrow.triangle.pull",
                        count: store.pendingApprovals.count,
                        selected: destination == .pulls
                    ) {
                        select(.pulls)
                    }
                    row(
                        title: L10n.t("설정"),
                        icon: "gearshape",
                        selected: destination == .settings
                    ) {
                        select(.settings)
                    }

                    Text(L10n.t("프로젝트"))
                        .font(IOSFont.caption.weight(.semibold))
                        .foregroundStyle(IOSTheme.fgMuted)
                        .padding(.horizontal, 10)
                        .padding(.top, 16)
                        .padding(.bottom, 4)
                        .accessibilityAddTraits(.isHeader)

                    projectRows
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 16)
            }
            .scrollIndicators(.never)
            footer
        }
        .background(IOSTheme.bgGrayTint)
        .safeAreaPadding(.top)
        .safeAreaPadding(.bottom)
        .overlay(alignment: .trailing) {
            Rectangle().fill(IOSTheme.divider).frame(width: 1)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(AppIdentity.name)
                    .font(IOSFont.headline)
                    .foregroundStyle(IOSTheme.fg)
                Spacer()
                if showsDismissButton {
                    Button(action: onDismiss) {
                        Image(systemName: "sidebar.left")
                    }
                    .accessibilityLabel(L10n.t("사이드바 닫기"))
                }
            }
            OrganizationSwitcherMenu()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.top, 12)
        .padding(.bottom, 12)
    }

    @ViewBuilder
    private var projectRows: some View {
        let open = store.orderedSidebarProjects
        if store.projects == nil, store.auth == .ready || store.showsCachedWorkspace {
            Text(L10n.t("불러오는 중"))
                .font(IOSFont.callout)
                .foregroundStyle(IOSTheme.fgMuted)
                .padding(.horizontal, 10)
        } else if let error = store.projectsError, open.isEmpty {
            Text(error)
                .font(IOSFont.caption)
                .foregroundStyle(IOSTheme.danger)
                .padding(.horizontal, 10)
        } else if open.isEmpty {
            Text(L10n.t("열린 프로젝트가 없습니다"))
                .font(IOSFont.callout)
                .foregroundStyle(IOSTheme.fgMuted)
                .padding(.horizontal, 10)
        }
        ForEach(open) { project in
            projectRow(project)
        }
    }

    private func projectRow(_ project: ProjectSummary) -> some View {
        let selected = destination == .project(project.id)
        return Button {
            select(.project(project.id))
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "rectangle.split.3x1")
                    .font(.system(size: 14, weight: .regular))
                    .foregroundStyle(selected ? IOSTheme.interactive : IOSTheme.fgMuted)
                    .frame(width: 18)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(project.title)
                        .font(selected ? IOSFont.callout.weight(.semibold) : IOSFont.callout)
                        .foregroundStyle(IOSTheme.fg)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                    Text(L10n.ownerItems(owner: project.owner, count: project.itemCount))
                        .font(IOSFont.caption)
                        .foregroundStyle(IOSTheme.fgMuted)
                }
                Spacer(minLength: 4)
                Text("\(project.itemCount)")
                    .font(IOSFont.caption)
                    .foregroundStyle(IOSTheme.fgMuted)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(selected ? IOSTheme.bgBlueTint : Color.clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityLabel("\(project.title), \(L10n.ownerItems(owner: project.owner, count: project.itemCount))")
    }

    private func row(title: String, icon: String, count: Int? = nil, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundStyle(selected ? IOSTheme.interactive : IOSTheme.fgMuted)
                    .frame(width: 18)
                Text(title)
                    .font(selected ? IOSFont.callout.weight(.semibold) : IOSFont.callout)
                    .foregroundStyle(IOSTheme.fg)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let count, count > 0 {
                    Text("\(count)")
                        .font(IOSFont.caption.weight(.semibold))
                        .foregroundStyle(IOSTheme.bg)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(IOSTheme.warning, in: Capsule())
                        .accessibilityLabel("\(L10n.t("배포 승인 대기")) \(count)")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .background(selected ? IOSTheme.bgBlueTint : Color.clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                Task { await store.refreshAll() }
            } label: {
                HStack(spacing: 10) {
                    if store.isRefreshing {
                        ProgressView()
                    } else {
                        Image(systemName: "arrow.clockwise")
                    }
                    Text(L10n.t("새로고침"))
                        .font(IOSFont.callout)
                    Spacer()
                }
                .foregroundStyle(IOSTheme.fg)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .disabled(store.isRefreshing)
            .accessibilityLabel(L10n.t("새로고침"))

            if store.auth == .ready {
                Text("\(store.login) · \(AppVersion.current)")
                    .font(IOSFont.caption)
                    .foregroundStyle(IOSTheme.fgMuted)
                    .padding(.horizontal, 10)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .overlay(alignment: .top) {
            Rectangle().fill(IOSTheme.divider).frame(height: 1)
        }
    }

    private func select(_ next: IOSSidebarDestination) {
        destination = next
        onSelect()
    }
}
