import ACENTProjectCore
import SwiftUI
import UniformTypeIdentifiers

struct IssuesView: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    @Bindable var desk: IssueWorkspace
    @State private var create = false
    @State private var filters = false
    @State private var detailWidth: CGFloat = UserDefaults.standard.object(forKey: "issuesDetailWidth") as? CGFloat ?? 0
    @State private var dropGroup: String?

    private var scope: String { desk.filter.repo + ":" + desk.filter.state.parameter }

    var body: some View {
        VStack(spacing: 0) {
            bar
            RuleLine()
            if let error = desk.saveError {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.danger)
                    Spacer()
                    Button(L10n.t("닫기")) { desk.saveError = nil }
                }
                .font(fonts.callout).padding(10)
                RuleLine()
            }
            GeometryReader { geometry in
                HStack(spacing: 0) {
                    list
                    if let id = desk.selectedID {
                        ResizeHandle(value: Binding(
                            get: { detailWidth > 0 ? detailWidth : min(660, max(388, geometry.size.width * 0.48)) },
                            set: { detailWidth = $0 }), range: 388...660, key: "issuesDetailWidth")
                        IssueDetail(desk: desk, id: id)
                            .id(id)
                            .frame(width: detailWidth > 0 ? detailWidth : min(660, max(388, geometry.size.width * 0.48)))
                    }
                }
            }
        }
        .navigationTitle(L10n.t("이슈"))
        .navigationSubtitle(desk.filter.repo.isEmpty ? L10n.t("모든 저장소") : desk.filter.repo)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button { store.section = store.issueOrigin } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.automatic)
                    .help(L10n.t("이전 화면"))
            }
        }
        .sheet(isPresented: $create) { IssueEditor(desk: desk, issue: nil) }
        .onChange(of: store.pendingNewIssueRepo) { _, repo in
            if let repo {
                desk.newRepository = repo
                desk.saveError = nil
                create = true
                store.pendingNewIssueRepo = nil
            }
        }
        .task(id: scope) { await desk.loadIfNeeded() }
        .task(id: desk.relations.summaryRevision) {
            await desk.relations.loadSummaries(desk.rows.map(\.id))
        }
        .onChange(of: desk.filter.state) { _, state in
            if state == .closed { desk.filter.blockedOnly = false }
        }
    }

    private var newIssueButton: some View {
        Button {
            desk.newRepository = desk.filter.repo
            desk.saveError = nil
            create = true
        } label: {
            Label(L10n.t("새 이슈"), systemImage: "plus")
        }
        .labelStyle(.titleAndIcon)
        .buttonStyle(ACENTButtonStyle(.accent, size: .sm))
        .disabled(desk.saving || desk.relations.saving || !store.visibleRepos.contains(where: { $0.canCreateIssue && !$0.isArchived }))
        .help(L10n.t("선택한 저장소에 새 이슈를 만듭니다."))
    }

    private var bar: some View {
        HStack(spacing: 10) {
            DeskSegments(title: L10n.t("상태"), selection: $desk.filter.state, options: IssueStateFilter.allCases.map { ($0, L10n.t($0.rawValue)) })
            RepoChoice(selection: Binding(get: { desk.filter.repo }, set: { repo in
                if !repo.isEmpty && repo != desk.filter.repo { desk.closeDetail() }
                desk.filter.repo = repo
            }), creating: false)
                .frame(maxWidth: 205)
            SearchField(L10n.t("제목, 저장소, #번호 검색"), text: $desk.filter.search)
            Button {
                filters.toggle()
            } label: {
                let n = [desk.filter.person, desk.filter.label, desk.filter.milestone].filter { !$0.isEmpty }.count
                Label(n > 0 ? L10n.filterCount(n) : L10n.t("필터"), systemImage: n > 0 ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle")
            }
            .fixedSize()
            .popover(isPresented: $filters) { IssueFilters(desk: desk) }
            Menu {
                Picker(L10n.t("그룹"), selection: $desk.filter.grouping) {
                    ForEach(IssueGrouping.allCases, id: \.self) { Text(L10n.t($0.rawValue)).tag($0) }
                }
                Divider()
                Picker(L10n.t("갱신 시각"), selection: $desk.filter.newest) {
                    Text(L10n.t("최근 변경순")).tag(true)
                    Text(L10n.t("오래된 변경순")).tag(false)
                }
            } label: { Image(systemName: "arrow.up.arrow.down") }
            .menuIndicator(.hidden).fixedSize().help(L10n.t("정렬과 그룹"))
        }
        .padding(.horizontal, Space.lg).padding(.vertical, 10)
        .background(Theme.bg)
    }

    private var list: some View {
        let blocked = desk.blockedRows
        let groups = desk.filter.groups(desk.filter.blockedOnly ? blocked : desk.rows)
        let count = groups.reduce(0) { $0 + $1.rows.count }
        return VStack(spacing: 0) {
            HStack {
                Text(L10n.loadedIssueCount(count)).fontWeight(.semibold)
                if desk.more { Text(L10n.loadedBasis(desk.rows.count)).foregroundStyle(Theme.fgMuted) }
                if desk.loading || desk.saving || desk.relations.fetchingSummaries { ProgressView().controlSize(.mini) }
                Spacer()
                if desk.filter.state != .closed {
                    let pending = desk.loading || desk.error != nil || desk.relations.fetchingSummaries || desk.relations.summaryWarning != nil
                    Toggle(isOn: $desk.filter.blockedOnly) {
                        Label(pending ? L10n.t("막힘") + " –" : L10n.blockedCount(blocked.filter(desk.filter.matches).count), systemImage: "exclamationmark.octagon")
                    }
                    .toggleStyle(ACENTChipToggleStyle())
                    .help(L10n.t("불러온 이슈 중 열린 선행 이슈가 남아 있는 작업만 표시합니다."))
                }
                if desk.filter != IssueFilter() {
                    Button(L10n.t("초기화")) { desk.filter = IssueFilter() }.buttonStyle(ACENTLinkButtonStyle())
                }
                newIssueButton
            }
            .font(fonts.callout).padding(.horizontal, 16).frame(minHeight: fonts.points + 24)
            RuleLine()
            if let warning = desk.relations.summaryWarning {
                HStack {
                    Label(L10n.t("관계 요약 · ") + warning, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Theme.warning).lineLimit(3).help(warning)
                    Spacer()
                    Button(L10n.t("다시 조회")) { desk.relations.refreshSummaries() }
                        .disabled(desk.relations.fetchingSummaries)
                }.font(fonts.caption).padding(10)
            }
            if let message = desk.error ?? desk.warnings.first {
                HStack {
                    Label(message, systemImage: "exclamationmark.triangle").lineLimit(3).textSelection(.enabled).help(message)
                    Spacer()
                    Button(L10n.t("다시 시도")) { Task { await desk.load(reset: !desk.retryPage) } }.disabled(desk.loading)
                }
                .font(fonts.caption).foregroundStyle(Theme.warning).padding(10)
            }
            if count == 0 {
                if desk.loading || (desk.filter.blockedOnly && desk.relations.fetchingSummaries) {
                    Spacer()
                    ProgressView(L10n.t("이슈를 불러오는 중")).controlSize(.small)
                    Spacer()
                } else if desk.filter.blockedOnly && desk.relations.summaryWarning != nil {
                    ContentUnavailableView(L10n.t("막힌 이슈를 모두 확인할 수 없습니다"), systemImage: "exclamationmark.triangle")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if desk.error != nil || !desk.warnings.isEmpty {
                    ContentUnavailableView(L10n.t("목록을 불러오지 못했습니다"), systemImage: "wifi.exclamationmark")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ContentUnavailableView(L10n.t("조건에 맞는 이슈가 없습니다"), systemImage: "magnifyingglass",
                        description: Text(desk.more ? L10n.t("다음 페이지를 불러오거나 필터를 조정하세요.") : L10n.t("다른 조건을 선택하거나 새 이슈를 만드세요.")))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(groups, id: \.name) { group in
                            issueGroup(group)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollPosition(id: $desk.scrollID, anchor: .top)
            }
            if desk.more {
                RuleLine()
                Button(L10n.t("다음 페이지 불러오기")) { Task { await desk.load(reset: false) } }
                    .buttonStyle(ACENTLinkButtonStyle()).disabled(desk.loading).padding(10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.surface)
    }

    @ViewBuilder
    private func issueGroup(_ group: (name: String, rows: [DeskIssue])) -> some View {
        let assigneeDrag = desk.filter.grouping == .assignee
        let targeted = assigneeDrag && dropGroup == group.name
        VStack(spacing: 0) {
            if !group.name.isEmpty {
                HStack {
                    Text(group.name == IssueAssigneeDrop.unassignedGroup ? L10n.t("담당자 없음") : group.name).lineLimit(1)
                    Spacer()
                    Text("\(group.rows.count)").monospacedDigit()
                }
                .font(fonts.caption.weight(.semibold))
                .padding(.horizontal, 16).padding(.vertical, 7)
                .background(targeted ? Theme.bgBlueTint : Theme.bgGrayTint)
            }
            if group.rows.isEmpty, assigneeDrag {
                Text(L10n.t("여기로 끌어 담당자를 바꿉니다"))
                    .font(fonts.caption).foregroundStyle(Theme.fgMuted)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16).padding(.vertical, 10)
            }
            ForEach(group.rows) { issue in
                IssueLine(desk: desk, issue: issue).id(issue.id)
            }
        }
        .overlay {
            if targeted { Rectangle().stroke(Theme.accent, lineWidth: 1) }
        }
        .modifier(AssigneeGroupDrop(enabled: assigneeDrag, group: group.name, desk: desk, dropGroup: $dropGroup))
    }
}

private struct IssueListDrag: Codable, Hashable, Transferable {
    var id: String

    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: .json)
    }
}

private struct AssigneeGroupDrop: ViewModifier {
    let enabled: Bool
    let group: String
    let desk: IssueWorkspace
    @Binding var dropGroup: String?

    func body(content: Content) -> some View {
        if enabled {
            content.dropDestination(for: IssueListDrag.self) { items, _ in
                guard let id = items.first?.id,
                      let issue = desk.rows.first(where: { $0.id == id }) ?? desk.details[id] else { return false }
                Task { await desk.moveToAssigneeGroup(issue, group: group) }
                return true
            } isTargeted: { targeted in
                if targeted { dropGroup = group }
                else if dropGroup == group { dropGroup = nil }
            }
        } else {
            content
        }
    }
}

struct RepoChoice: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    @Binding var selection: String
    let creating: Bool
    @State private var expanded = false
    @State private var search = ""

    var body: some View {
        Button {
            search = ""
            expanded = true
        } label: {
            HStack {
                Image(systemName: "books.vertical")
                Text(selection.isEmpty ? (creating ? L10n.t("저장소 선택") : L10n.t("모든 저장소")) : selection)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 2)
                Image(systemName: "chevron.up.chevron.down").font(fonts.badge)
            }
        }
        .help(selection)
        .popover(isPresented: $expanded) {
            VStack {
                SearchField(L10n.t("저장소 찾기"), text: $search)
                RepoLoadNotice()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 3) {
                        if !creating { option("", L10n.t("모든 저장소")) }
                        let matches = store.visibleRepos.filter {
                            (!creating || (!$0.isArchived && $0.canCreateIssue)) &&
                                (search.isEmpty || $0.nwo.localizedCaseInsensitiveContains(search))
                        }
                        if matches.isEmpty { Text(L10n.t("조건에 맞는 저장소가 없습니다.")).foregroundStyle(Theme.fgMuted) }
                        ForEach(matches) { repo in
                            option(repo.nwo, repo.nwo)
                        }
                    }
                }
            }
            .padding(12).frame(width: 320, height: 330)
        }
    }

    private func option(_ value: String, _ title: String) -> some View {
        Button {
            selection = value
            expanded = false
        } label: {
            HStack {
                Text(title).lineLimit(1).truncationMode(.middle)
                Spacer()
                if selection == value { Image(systemName: "checkmark").foregroundStyle(Theme.interactive) }
            }
            .padding(6).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct IssueFilters: View {
    @Environment(\.deskFonts) private var fonts
    @Bindable var desk: IssueWorkspace

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.t("불러온 이슈 필터")).font(fonts.headline)
            ForEach(IssueField.allCases) { field in
                let binding = selection(field)
                let names = Set(desk.rows.flatMap { $0.values(field).map(\.name) } + [binding.wrappedValue])
                let values = names.filter { !$0.isEmpty && (field != .assignees || $0 != "-") }.sorted()
                HStack {
                    Text(L10n.t(field.rawValue)).font(fonts.callout).foregroundStyle(Theme.fgMuted)
                    Spacer()
                    DeskMenu(title: L10n.t(field.rawValue), selection: binding,
                             options: [("", L10n.t("모두"))] + (field == .assignees ? [("-", L10n.t("담당자 없음"))] : []) + values.map { ($0, $0) })
                }
            }
            Button(L10n.t("필터 지우기")) {
                desk.filter.person = ""
                desk.filter.label = ""
                desk.filter.milestone = ""
            }
            .buttonStyle(ACENTLinkButtonStyle())
        }
        .padding(16).frame(width: 280)
    }

    private func selection(_ field: IssueField) -> Binding<String> {
        switch field {
        case .assignees: return $desk.filter.person
        case .labels: return $desk.filter.label
        case .milestone: return $desk.filter.milestone
        }
    }
}

struct IssueStatusIcon: View {
    let open: Bool

    var body: some View {
        Image(systemName: open ? "circle.circle" : "checkmark.circle")
            .foregroundStyle(open ? Theme.success : Theme.fgMuted)
            .accessibilityLabel(open ? L10n.t("열림") : L10n.t("닫힘"))
            .help(open ? L10n.t("열림") : L10n.t("닫힘"))
    }
}

private struct IssueLine: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    let desk: IssueWorkspace
    let issue: DeskIssue
    @State private var popover = false
    @State private var hovering = false

    var body: some View {
        let selected = desk.selectedID == issue.id
        HStack(spacing: 6) {
            Button { Task { await desk.show(issue.id) } } label: {
                HStack(alignment: .top, spacing: 10) {
                    IssueStatusIcon(open: issue.open).font(fonts.body.weight(.semibold))
                    VStack(alignment: .leading, spacing: 5) {
                        Text(issue.title).lineLimit(2).multilineTextAlignment(.leading).fontWeight(.semibold)
                        if let summary = desk.relations.summaries[issue.id] {
                            RelationBadges(summary: summary, open: issue.open)
                        }
                        HStack(spacing: 6) {
                            WorkNumberBadge(text: "#\(issue.number)")
                            Text(issue.repo.split(separator: "/").last.map(String.init) ?? issue.repo)
                                .lineLimit(1).truncationMode(.middle).layoutPriority(1)
                            if issue.comments.totalCount > 0 {
                                Label("\(issue.comments.totalCount)", systemImage: "bubble.left")
                            }
                            Spacer(minLength: 2)
                            Text(Fmt.rel(Fmt.date(issue.updatedAt))).lineLimit(1)
                        }
                        .font(fonts.caption).foregroundStyle(Theme.fgMuted)
                        HStack(spacing: 6) {
                            let names = issue.assignees.list.map { "@" + $0.name }
                            Text(names.isEmpty ? L10n.t("담당자 없음") : names.joined(separator: ", "))
                                .foregroundStyle(Theme.fgMuted).lineLimit(1)
                                .help(names.joined(separator: ", "))
                            if let milestone = issue.milestone { Chip(text: milestone.name) }
                            ForEach(issue.labels.list.prefix(2)) { IssueLabel(label: $0) }
                            if issue.labels.list.count > 2 { Text("+\(issue.labels.list.count - 2)") }
                        }
                        .font(fonts.caption)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button {
                popover = true
            } label: {
                Image(systemName: "ellipsis").frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .buttonStyle(.plain).foregroundStyle(Theme.fgMuted).help(L10n.t("이슈 속성"))
            .popover(isPresented: $popover) { IssueProperties(desk: desk, issue: issue).padding(16).frame(width: 340) }
        }
        .padding(.leading, 16).padding(.trailing, 8).padding(.vertical, 11)
        .background(selected ? Theme.bgBlueTint : (hovering ? Theme.bgGrayTint : Color.clear))
        .overlay(alignment: .leading) { if selected { Rectangle().fill(Theme.accent).frame(width: 3) } }
        .overlay(alignment: .bottom) { RuleLine() }
        .onHover { hovering = $0 }
        .help(IssueAssigneeDrop.dragHelp(for: issue, grouping: desk.filter.grouping))
        .modifier(IssueAssigneeDrag(desk: desk, issue: issue))
        .contextMenu {
            ForEach(ContextMenus.issueRow(issue: issue, saving: desk.saving)) { entry in
                if entry.dividerBefore { Divider() }
                switch entry.action {
                case .open:
                    Button(entry.title) { Task { await desk.show(issue.id) } }
                case .openGitHub:
                    Button(entry.title) { store.open(issue.url) }
                case .copyLink:
                    Button(entry.title) { store.copy(issue.url.absoluteString) }
                case .copyReference:
                    Button(entry.title) { store.copy(issue.reference) }
                case .assignee:
                    IssueMembershipMenu(desk: desk, issue: issue, field: .assignees, entry: entry)
                case .label:
                    IssueMembershipMenu(desk: desk, issue: issue, field: .labels, entry: entry)
                case .milestone:
                    IssueMembershipMenu(desk: desk, issue: issue, field: .milestone, entry: entry)
                case .issueProperties:
                    Button(entry.title) { popover = true }
                case .addSubIssue:
                    Button(entry.title) { Task { await desk.show(issue.id, viaRelation: true) } }
                case .toggleIssueState:
                    Button(entry.title) { Task { await desk.toggleState(issue) } }
                        .disabled(!entry.enabled)
                        .help(entry.help ?? "")
                default:
                    EmptyView()
                }
            }
        }
    }
}

private struct IssueAssigneeDrag: ViewModifier {
    let desk: IssueWorkspace
    let issue: DeskIssue

    func body(content: Content) -> some View {
        if desk.filter.grouping == .assignee, IssueAssigneeDrop.canDrag(issue), !desk.saving {
            content.draggable(IssueListDrag(id: issue.id))
        } else {
            content
        }
    }
}

struct IssueLabel: View {
    @Environment(\.deskFonts) private var fonts
    let label: IssueOption

    var body: some View {
        let rgb = Int(label.color ?? "", radix: 16) ?? 0x808080
        let color = Color(red: Double(rgb >> 16 & 255) / 255, green: Double(rgb >> 8 & 255) / 255, blue: Double(rgb & 255) / 255)
        HStack(spacing: 4) {
            Dot(color: color, size: 7)
            Text(label.name).lineLimit(1)
        }
        .font(fonts.pill).foregroundStyle(Theme.fg).padding(.horizontal, 8).padding(.vertical, 4)
        .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: Radius.sm))
    }
}
