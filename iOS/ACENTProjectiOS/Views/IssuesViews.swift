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
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { OrganizationSwitcherMenu() }
            }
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
        List {
            Section {
                Picker(L10n.t("상태"), selection: $desk.filter.state) {
                    ForEach(IssueStateFilter.allCases, id: \.self) { state in
                        Text(L10n.t(state.rawValue)).tag(state)
                    }
                }
                .pickerStyle(.segmented)
                TextField(L10n.t("검색"), text: $search)
                    .textInputAutocapitalization(.never)
                    .onChange(of: search) { _, value in
                        desk.filter.search = value
                    }
            }
            if let error = desk.error {
                Text(error).foregroundStyle(IOSTheme.danger)
            }
            ForEach(desk.filter.groups(desk.rows), id: \.name) { group in
                Section(group.name) {
                    ForEach(group.rows) { issue in
                        Button {
                            path.append(.issue(issue.id))
                        } label: {
                            IssueRow(issue: issue)
                        }
                    }
                }
            }
            if desk.more {
                Button(L10n.t("더 보기")) { Task { await desk.load(reset: false) } }
            }
        }
        .overlay {
            if desk.loading && desk.rows.isEmpty { ProgressView() }
        }
        .refreshable { await desk.refresh() }
        .task {
            desk.organization = store.organizationFilter.selectedOrganization
            await desk.loadIfNeeded()
        }
        .onChange(of: store.organizationFilter) { _, _ in
            desk.organization = store.organizationFilter.selectedOrganization
            Task { await desk.load() }
        }
        .onChange(of: desk.filter.state) { _, _ in
            Task { await desk.load() }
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
        .navigationTitle(desk?.details[issueID]?.reference ?? L10n.t("이슈"))
        .navigationBarTitleDisplayMode(.inline)
        .task { await desk?.show(issueID) }
        .navigationDestination(isPresented: $pullPath) {
            if let pull = desk?.openedLinkedPull {
                PullDetailView(workspace: pull)
            }
        }
    }

    private func detail(_ issue: DeskIssue, desk: IssueWorkspace) -> some View {
        List {
            Section {
                Text(issue.title).font(IOSFont.title)
                HStack {
                    TagChip(text: issue.open ? L10n.t("열림") : L10n.t("닫힘"), color: issue.open ? IOSTheme.success : IOSTheme.fgMuted)
                    Text(issue.repo).font(IOSFont.caption).foregroundStyle(IOSTheme.fgMuted)
                }
            }
            Section(L10n.t("라벨")) {
                if issue.labels.list.isEmpty {
                    Text(L10n.t("없음")).foregroundStyle(IOSTheme.fgMuted)
                } else {
                    ForEach(issue.labels.list) { TagChip(text: $0.name) }
                }
            }
            Section(L10n.t("담당자")) {
                if issue.assignees.list.isEmpty {
                    Text(L10n.t("없음")).foregroundStyle(IOSTheme.fgMuted)
                } else {
                    ForEach(issue.assignees.list) { Text($0.name) }
                }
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
    }
}
