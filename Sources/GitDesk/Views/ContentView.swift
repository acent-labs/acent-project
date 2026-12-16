import SwiftUI

struct ContentView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: Sidebar.minWidth, ideal: 230, max: 300)
        } detail: {
            ZStack {
                // 콘텐츠 영역을 가장 밝게: 디자인 시스템 바탕색
                Theme.canvas.ignoresSafeArea()
                switch store.auth {
                case .ready:
                    detail
                case .checking:
                    ProgressView("GitHub에 연결하는 중").frame(maxWidth: .infinity, maxHeight: .infinity)
                case let .missing(msg):
                    ConnectView(message: msg)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                SettingsLink { Label("설정", systemImage: "gearshape") }
                    .help("설정 (⌘,)")
            }
            ToolbarItem(placement: .primaryAction) {
                Button {
                    Task { await store.refreshAll() }
                } label: {
                    if store.isRefreshing { ProgressView().controlSize(.small) } else { Image(systemName: "arrow.clockwise") }
                }
                .help("새로고침 (⌘R)")
                .disabled(store.auth != .ready || store.isRefreshing)
            }
        }
        .sheet(item: $store.openItem, onDismiss: store.itemDismissed) { ref in
            ItemDetailSheet(ref: ref)
        }
        .sheet(item: $store.pull) { desk in
            PullDetailView(desk: desk)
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

    static func logoCapHeight(_ bodyPoints: CGFloat) -> CGFloat { bodyPoints * 0.5 }

    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store

    /// 사이드바는 콘텐츠보다 한 단계 낮춘다: 아이콘은 한 계열(외곽선 SF Symbols)·한 굵기·한 색(보조 회색)
    private func row(_ title: String, icon: SidebarIcon) -> some View {
        Label {
            Text(title).font(fonts.body).lineLimit(1)
        } icon: {
            Image(systemName: icon.rawValue)
                .symbolRenderingMode(.monochrome)
                .font(.system(size: fonts.points - 2, weight: .regular))
                .foregroundStyle(.secondary)
                .frame(width: fonts.points + 2)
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
        let fu = store.followups
        let hot = (store.dash?.review.count ?? 0) + store.failingRepos.count + fu.late.count
        let open = (store.projects ?? []).filter { !$0.closed }

        List(selection: selection) {
            Section {
                row("프로젝트 홈", icon: .home)
                    .tag(Selection.page(.home))
                row("현황·팔로업", icon: .dashboard)
                    .badge(hot)
                    .tag(Selection.page(.dashboard))
                row("이슈", icon: .issues)
                    .tag(Selection.page(.issues))
                row("저장소", icon: .repos)
                    .badge(store.repos?.count ?? 0)
                    .tag(Selection.page(.repos))
            }
            if !store.home.views.isEmpty {
                Section("저장한 보기") {
                    ForEach(store.home.views) { view in
                        row(view.name, icon: .savedView)
                            .tag(Selection.saved(view.id))
                            .contextMenu {
                                Button("보기 삭제") { store.home.remove(view.id) }
                            }
                    }
                }
            }
            Section("프로젝트") {
                if store.projects == nil, store.auth == .ready {
                    Text("불러오는 중").foregroundStyle(.secondary)
                } else if let err = store.projectsError, open.isEmpty {
                    Text(err).font(fonts.caption).foregroundStyle(Palette.red)
                } else if open.isEmpty {
                    Text("열린 프로젝트가 없습니다").foregroundStyle(.secondary)
                }
                ForEach(open) { p in
                    row(p.title, icon: .project)
                        .help("\(p.owner) · 항목 \(p.itemCount)")
                        .tag(Selection.page(.project(p.id)))
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .top, spacing: 0) {
            ACENTProjectWordmark(capHeight: Self.logoCapHeight(fonts.points))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, Self.logoInset)
                .padding(.top, 4)
                .padding(.bottom, 10)
        }
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(AppIdentity.name)  \(AppVersion.current)").font(fonts.caption.weight(.semibold)).monospacedDigit()
                if store.auth == .ready {
                    Text("\(store.login) · \(store.authLabel)")
                    let unknown = store.orgs.isEmpty && (store.projects == nil || store.projectsError != nil)
                    let organizationCount = unknown ? "조직 미확인" : "조직 \(store.orgs.count)곳"
                    Text(organizationCount + " · " + (store.lastRefresh.map { Fmt.rel($0) + " 동기화" } ?? "동기화 중"))
                    if !store.hasProjectScope {
                        Text("프로젝트 권한 없음 (설정 참고)").foregroundStyle(Palette.orange)
                    }
                }
            }
            .font(fonts.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        }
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
                .foregroundStyle(.secondary)
            if !message.isEmpty { Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(Palette.orange) }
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

    var body: some View {
        Form {
            if store.auth == .ready {
                Section {
                    LabeledContent("연결됨") { Text("\(store.login) · \(store.authLabel)") }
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
                            Text(prompt.code).font(.system(size: fonts.points + 8, weight: .bold, design: .monospaced))
                                .tracking(2).textSelection(.enabled)
                            Spacer()
                            Text("만료 \(prompt.expires, style: .time)").foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                        HStack {
                            Button {
                                store.openGitHubVerification(for: prompt) { openURL($0) }
                            } label: {
                                Label("GitHub에서 코드 입력", systemImage: "arrow.up.right.square")
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            Button("취소") { store.cancelGitHubLogin() }
                        }
                        if let copied = store.deviceCodeCopied {
                            Label(copied ? "코드를 복사했습니다." : "자동 복사에 실패했습니다. 위 코드를 직접 복사해 주세요.",
                                  systemImage: copied ? "checkmark.circle" : "exclamationmark.triangle")
                                .font(fonts.callout)
                                .foregroundStyle(copied ? Palette.green : Palette.orange)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Text(GitHubDeviceFlow.verificationURL.absoluteString)
                            .font(fonts.caption).foregroundStyle(.secondary).textSelection(.enabled)
                    }
                case .verifying:
                    ProgressView("GitHub 계정 확인 중").controlSize(.small)
                case .idle, .failed:
                    if store.canRetryConnection {
                        Button("다시 연결") { Task { await store.connect() } }
                    }
                    Button { store.startGitHubLogin() } label: {
                        Label("GitHub로 로그인", systemImage: "person.crop.circle")
                            .font(fonts.headline)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!store.canSignInWithGitHub || store.auth == .checking)
                    if !store.canSignInWithGitHub {
                        Text(GitHubLoginError.notConfigured.localizedDescription)
                            .font(fonts.callout).foregroundStyle(.secondary)
                    }
                    if case .failed(let reason) = store.signIn {
                        Label(reason, systemImage: "exclamationmark.triangle").foregroundStyle(Palette.orange)
                    }
                }
            }

            Section {
                DisclosureGroup("다른 로그인 방법", isExpanded: $showOptions) {
                    VStack(alignment: .leading, spacing: 10) {
                        if Auth.ghExecutable() != nil {
                            Button("gh CLI 로그인") { Task { await store.useAlternative(.gh) } }
                        } else {
                            Text("gh CLI가 설치되어 있지 않습니다.").foregroundStyle(.secondary)
                        }
                        Divider()
                        Text("개인 액세스 토큰(PAT)").font(fonts.callout.bold())
                        SecureField("ghp_… 또는 github_pat_…", text: $pat)
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .accessibilityLabel("개인 액세스 토큰(PAT)")
                        HStack {
                            Button("키체인에 저장하고 연결") {
                                let value = pat
                                pat = ""
                                Task { await store.useAlternative(.pat, newPAT: value) }
                            }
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
