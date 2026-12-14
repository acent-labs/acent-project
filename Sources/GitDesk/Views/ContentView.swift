import SwiftUI

struct ContentView: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        @Bindable var store = store
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        } detail: {
            switch store.auth {
            case .ready:
                detail
            case .checking:
                ProgressView("GitHub에 연결하는 중").frame(maxWidth: .infinity, maxHeight: .infinity)
            case let .missing(msg):
                ConnectView(message: msg)
            }
        }
        .toolbar {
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
            await store.connect()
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

struct Sidebar: View {
    @Environment(AppStore.self) private var store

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
            Section("Git Desk") {
                Label("프로젝트 홈", systemImage: "square.grid.2x2.fill")
                    .tag(Selection.page(.home))
                Label("현황·팔로업", systemImage: "tray.full")
                    .badge(hot)
                    .tag(Selection.page(.dashboard))
                Label("이슈", systemImage: "circle.circle")
                    .tag(Selection.page(.issues))
                Label("저장소", systemImage: "books.vertical")
                    .badge(store.repos?.count ?? 0)
                    .tag(Selection.page(.repos))
            }
            if !store.home.views.isEmpty {
                Section("저장한 보기") {
                    ForEach(store.home.views) { view in
                        Label(view.name, systemImage: "bookmark").lineLimit(1)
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
                    Text(err).font(.caption).foregroundStyle(Palette.red)
                } else if open.isEmpty {
                    Text("열린 프로젝트가 없습니다").foregroundStyle(.secondary)
                }
                ForEach(open) { p in
                    Label(p.title, systemImage: "rectangle.split.3x1")
                        .help("\(p.owner) · 항목 \(p.itemCount)")
                        .tag(Selection.page(.project(p.id)))
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Git Desk  \(AppVersion.current)").font(.caption.weight(.semibold)).monospacedDigit()
                if store.auth == .ready {
                    Text("\(store.login) · \(store.authLabel)")
                    Text("조직 \(store.orgs.count)곳 · " + (store.lastRefresh.map { Fmt.rel($0) + " 동기화" } ?? "동기화 중"))
                    if !store.hasProjectScope {
                        Text("프로젝트 권한 없음 (설정 참고)").foregroundStyle(Palette.orange)
                    }
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
        }
    }
}

/// 연결 전 화면 (토큰 없음 · 거부됨)
struct ConnectView: View {
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("저장소와 프로젝트를 한 창에서").font(.title.bold())
            Text("이 Mac의 gh CLI 로그인이나 개인 토큰으로 연결합니다. 저장한 이슈와 댓글, 프로젝트 상태는 GitHub에 반영됩니다.")
                .foregroundStyle(.secondary)
            Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(Palette.orange)
            AuthSettings()
        }
        .padding(32)
        .frame(maxWidth: 640, maxHeight: .infinity, alignment: .topLeading)
    }
}

/// 인증 설정 (설정 창과 연결 화면에서 함께 씀)
struct AuthSettings: View {
    @Environment(AppStore.self) private var store
    @State private var pat = ""

    var body: some View {
        @Bindable var store = store
        Form {
            LabeledContent("Git Desk 버전", value: AppVersion.current)
            Picker("인증 방식", selection: $store.authSource) {
                ForEach(AuthSource.allCases) { Text($0.label).tag($0) }
            }

            LabeledContent("gh CLI") {
                if let gh = Auth.ghExecutable() {
                    Text(gh).foregroundStyle(.secondary)
                } else {
                    Text("설치되지 않음 (brew install gh)").foregroundStyle(.secondary)
                }
            }

            LabeledContent("개인 토큰") {
                HStack {
                    SecureField("ghp_… 또는 github_pat_…", text: $pat)
                    Button("키체인에 저장하고 연결") { Task { await store.savePATAndConnect(pat); pat = "" } }
                        .disabled(pat.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("삭제") { Auth.deletePAT() }
                }
            }

            if store.auth == .ready {
                LabeledContent("연결됨") { Text("\(store.login) · \(store.authLabel)") }
                if let scopes = store.scopes {
                    LabeledContent("토큰 스코프") { Text(scopes.isEmpty ? "없음" : scopes.joined(separator: ", ")).foregroundStyle(.secondary) }
                }
            }

            if !store.hasProjectScope {
                VStack(alignment: .leading, spacing: 6) {
                    Text("프로젝트를 읽으려면 read:project 권한이 필요합니다. 터미널에서 아래 명령을 실행한 뒤 다시 연결하세요.")
                    HStack {
                        Text("gh auth refresh -s read:project").font(.system(.body, design: .monospaced)).textSelection(.enabled)
                        Button("복사") { store.copy("gh auth refresh -s read:project") }
                    }
                }
                .font(.callout)
            }

            Button("다시 연결") { Task { await store.connect() } }
        }
        .formStyle(.grouped)
    }
}

struct SettingsView: View {
    var body: some View {
        AuthSettings()
            .frame(width: 560)
            .padding(.vertical, 8)
    }
}
