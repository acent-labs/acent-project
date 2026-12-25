import ACENTProjectCore
import SwiftUI

struct RelationBadges: View {
    @Environment(\.deskFonts) private var fonts
    let summary: RelationSummary
    let open: Bool

    var body: some View {
        let progress = summary.subIssuesSummary
        let counts = summary.issueDependenciesSummary
        if summary.hasLinks {
            HStack(spacing: 9) {
                if open && counts.blockedBy > 0 {
                    Label(L10n.blockedCount(counts.blockedBy), systemImage: "exclamationmark.octagon")
                        .foregroundStyle(Theme.danger)
                }
                if progress.total > 0 {
                    Label(L10n.subIssueProgress(progress.completed, progress.total), systemImage: "list.bullet.indent")
                        .help(L10n.subIssuePercent(progress.percentCompleted))
                }
                if counts.totalBlocking > 0 {
                    Label(L10n.blockingCount(counts.totalBlocking), systemImage: "arrow.right")
                }
                if let parent = summary.parent {
                    Label("#\(parent.number)", systemImage: "arrow.turn.up.left")
                        .help(L10n.parentHelp("\(parent.repository.nameWithOwner)#\(parent.number)"))
                }
                if counts.totalBlockedBy > 0 && (!open || counts.blockedBy == 0) {
                    Text(L10n.blockedByCount(counts.totalBlockedBy))
                }
            }
            .font(fonts.caption.weight(.semibold)).foregroundStyle(Theme.fgMuted).lineLimit(1)
        }
    }
}

struct IssueRelationsView: View {
    @Environment(\.deskFonts) private var fonts
    let desk: IssueWorkspace
    let issue: DeskIssue
    @State private var adding: RelationKind?
    @State private var removing: RelationChange?
    @State private var creating = false

    private var links: RelationWorkspace { desk.relations }
    private var editable: Bool { !desk.saving && desk.detailErrors[issue.id] == nil && desk.busyID == nil }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .top) {
                    IssueStatusIcon(open: issue.open)
                    Text(issue.title).font(fonts.headline).textSelection(.enabled)
                    Spacer()
                    Button { Task { await links.load(issue.id); links.refreshSummaries() } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .buttonStyle(ACENTIconButtonStyle())
                    .help(L10n.t("계층과 의존성 다시 조회")).disabled(links.saving || links.loading)
                }
                if let problem = links.problem {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.danger)
                        .font(fonts.callout).textSelection(.enabled)
                } else if let notice = links.notice {
                    Label(notice, systemImage: "checkmark.circle").foregroundStyle(Theme.success).font(fonts.callout)
                }
                if links.loading { ProgressView(L10n.t("관계 확인 중")).controlSize(.small) }
                if let value = links.groups.values.first?.issue, !value.canManage {
                    Label(value.repository.isArchived ? L10n.t("보관된 저장소 · 읽기 전용") : L10n.t("읽기 전용 · 관계를 변경하려면 Triage 이상 권한이 필요합니다."), systemImage: "lock")
                        .font(fonts.callout).foregroundStyle(Theme.fgMuted)
                }
                ForEach(RelationKind.allCases) { kind in
                    if let group = links.groups[kind.section] {
                        section(kind, group)
                    } else if kind != .parent, let error = links.errors[kind] {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(kind == .child ? L10n.t("상위·하위 이슈") : L10n.t(kind.rawValue)).font(fonts.headline)
                            Label(error, systemImage: "exclamationmark.triangle")
                                .font(fonts.callout).foregroundStyle(Theme.danger).textSelection(.enabled)
                            Button(L10n.t("다시 조회")) { Task { await links.load(issue.id) } }
                                .buttonStyle(ACENTLinkButtonStyle()).disabled(links.loading || links.saving)
                        }
                    }
                }
                Text(L10n.t("선행 이슈가 열려 있으면 작업이 막힙니다. 관계를 해제해도 원본 이슈는 삭제되지 않습니다."))
                    .font(fonts.caption).foregroundStyle(Theme.fgMuted)
            }
            .padding(16)
        }
        .task(id: desk.relationRevision) { await links.load(issue.id) }
        .sheet(item: $adding) { kind in
            if let source = links.groups[kind.section]?.issue {
                RelationPicker(desk: desk, source: source, kind: kind)
            }
        }
        .sheet(isPresented: $creating) {
            if let parent = links.groups[.child]?.issue {
                IssueEditor(desk: desk, issue: nil, parent: parent)
            }
        }
        .alert(item: $removing) { change in
            Alert(title: Text(L10n.t("이 관계를 해제할까요?")),
                  message: Text(change.description + L10n.t("\n\n두 이슈는 그대로 유지됩니다.")),
                  primaryButton: .destructive(Text(L10n.t("연결 해제"))) {
                      Task { await links.submit(change) }
                  }, secondaryButton: .cancel(Text(L10n.t("취소"))))
        }
    }

    private func section(_ kind: RelationKind, _ group: RelationGroup) -> some View {
        let items = group.links(kind)
        let canEdit = links.canEdit(kind) && editable
        let atLimit = kind == .child && (group.issue.subIssuesSummary?.total ?? items.count) >= 100
        return VStack(alignment: .leading, spacing: 8) {
            RuleLine()
            HStack {
                Text(L10n.t(kind.rawValue)).font(fonts.headline)
                if kind != .parent { Text("\(items.count)").foregroundStyle(Theme.fgMuted).monospacedDigit() }
                Spacer()
                if canEdit && !atLimit && (kind != .parent || items.isEmpty) {
                    if kind == .child {
                        Button(L10n.t("새 하위 이슈")) {
                            desk.newRepository = issue.repo
                            desk.saveError = nil
                            creating = true
                        }
                    }
                    Button(kind == .child ? L10n.t("기존 이슈 연결") : L10n.t("연결")) { adding = kind }
                }
            }
            if let warning = group.warning, kind != .parent {
                Label(warning + L10n.t(" 이 영역은 읽기 전용입니다."), systemImage: "exclamationmark.triangle")
                    .font(fonts.caption).foregroundStyle(Theme.warning)
            }
            if kind == .child, let progress = group.issue.subIssuesSummary, progress.total > 0 {
                HStack(spacing: 10) {
                    ProgressView(value: Double(progress.completed), total: Double(progress.total)).tint(Theme.success)
                    Text(L10n.progressLine(progress.completed, progress.total, progress.percentCompleted))
                        .font(fonts.caption).monospacedDigit()
                }
                if atLimit { Text(L10n.t("하위 이슈는 최대 100개입니다.")).font(fonts.caption).foregroundStyle(Theme.fgMuted) }
            }
            if kind == .blockedBy, let counts = group.dependencies, counts.totalBlockedBy > 0 {
                if counts.blockedBy > 0 {
                    Label(issue.open ? L10n.blockedOpen(counts.blockedBy) : L10n.openBlockers(counts.blockedBy),
                          systemImage: "exclamationmark.octagon")
                        .font(fonts.callout).foregroundStyle(issue.open ? Theme.danger : Theme.fgMuted)
                } else {
                    Label(L10n.t("선행 이슈가 모두 닫혔습니다."), systemImage: "checkmark.circle")
                        .font(fonts.callout).foregroundStyle(Theme.success)
                }
            }
            if kind == .blocking, let counts = group.dependencies, counts.totalBlocking > 0 {
                Text(issue.open ? L10n.waitingIssues(counts.blocking) : L10n.t("이 이슈가 닫혀 후속 작업을 막지 않습니다."))
                    .font(fonts.callout).foregroundStyle(Theme.fgMuted)
            }
            if items.isEmpty {
                Text(group.warning == nil ? kind.empty : L10n.t("표시할 수 있는 관계를 확인하지 못했습니다."))
                    .font(fonts.callout).foregroundStyle(Theme.fgMuted)
            }
            ForEach(items) { target in
                HStack(alignment: .top, spacing: 6) {
                    if kind == .child {
                        ChildBranch(desk: desk, child: target, path: [issue.id])
                            .id(BranchID(issue: target.id, revision: links.treeRevision))
                    } else {
                        RelationRow(desk: desk, issue: target)
                    }
                    if canEdit && !target.repository.isArchived && (!kind.reversed || target.canManage) {
                        Menu {
                            if kind == .child, let index = items.firstIndex(where: { $0.id == target.id }) {
                                if index > 0 {
                                    Button(L10n.t("위로 이동")) {
                                        changeOrder(group.issue, target, .before(items[index - 1].id))
                                    }
                                }
                                if index + 1 < items.count {
                                    Button(L10n.t("아래로 이동")) {
                                        changeOrder(group.issue, target, .after(items[index + 1].id))
                                    }
                                }
                            }
                            Button(L10n.t("연결 해제"), role: .destructive) {
                                removing = RelationChange(source: group.issue, target: target, kind: kind, action: .remove)
                            }
                        } label: { Image(systemName: "ellipsis") }
                        .menuIndicator(.hidden).fixedSize().help(L10n.manageRelation(target.reference))
                    } else if !target.canManage || target.repository.isArchived {
                        Image(systemName: "lock").foregroundStyle(Theme.fgMuted).help(L10n.t("대상 저장소 권한을 확인하세요."))
                    }
                }
            }
        }
    }

    private func changeOrder(_ source: RelatedIssue, _ target: RelatedIssue, _ action: RelationAction) {
        let change = RelationChange(source: source, target: target, kind: .child, action: action)
        Task { await links.submit(change) }
    }

    private struct BranchID: Hashable {
        let issue: String
        let revision: Int
    }
}

private struct RelationRow: View {
    @Environment(\.deskFonts) private var fonts
    let desk: IssueWorkspace
    let issue: RelatedIssue

    var body: some View {
        Button {
            Task { await desk.follow(issue) }
        } label: {
            HStack(alignment: .top, spacing: 7) {
                IssueStatusIcon(open: issue.open)
                VStack(alignment: .leading, spacing: 3) {
                    Text(issue.title).fontWeight(.semibold).lineLimit(2).multilineTextAlignment(.leading)
                    Text(issue.reference).font(fonts.caption).foregroundStyle(Theme.fgMuted).truncationMode(.middle).lineLimit(1)
                    if let progress = issue.subIssuesSummary, progress.total > 0 {
                        Text(L10n.subIssueDone(progress.completed, progress.total)).font(fonts.caption).foregroundStyle(Theme.fgMuted)
                    }
                }
            }
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(desk.relations.saving || desk.saving)
        .help(L10n.openDetails(issue.reference))
    }
}

private struct ChildBranch: View {
    @Environment(\.deskFonts) private var fonts
    let desk: IssueWorkspace
    let child: RelatedIssue
    let path: [String]
    @State private var expanded = false
    @State private var children: RelationGroup?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                if (child.subIssuesSummary?.total ?? 0) > 0 {
                    Button { expanded.toggle() } label: {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right").frame(width: 14)
                    }
                    .buttonStyle(.plain).help(expanded ? L10n.t("하위 이슈 접기") : L10n.t("하위 이슈 펼치기"))
                }
                RelationRow(desk: desk, issue: child)
            }
            if expanded {
                VStack(alignment: .leading, spacing: 4) {
                    if path.contains(child.id) || path.count >= 8 {
                        Text(L10n.t("계층이 깊거나 반복됩니다. 이슈를 열어 확인하세요.")).font(fonts.caption)
                    } else if let children {
                        if let warning = children.warning { Text(warning).foregroundStyle(Theme.warning) }
                        if children.items.isEmpty && children.warning == nil {
                            Text(RelationKind.child.empty).font(fonts.caption).foregroundStyle(Theme.fgMuted)
                        }
                        ForEach(children.items) { item in
                            ChildBranch(desk: desk, child: item, path: path + [child.id])
                        }
                    } else if let error {
                        Text(error).font(fonts.caption).foregroundStyle(Theme.danger)
                        Button(L10n.t("다시 조회")) { Task { await load() } }.buttonStyle(ACENTLinkButtonStyle())
                    } else {
                        ProgressView().controlSize(.mini).task { await load() }
                    }
                }
                .padding(.leading, 12)
                .overlay(alignment: .leading) { BorderLineVertical() }
            }
        }
    }

    private func load() async {
        error = nil
        do { children = try await desk.relations.children(child.id) }
        catch { if !LoadCancellation.shouldIgnore(error) { self.error = RelationError.explain(error) } }
    }
}

private struct RelationPicker: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(\.dismiss) private var dismiss
    let desk: IssueWorkspace
    let source: RelatedIssue
    let kind: RelationKind
    @State private var query = ""
    @State private var target: RelatedIssue?
    @State private var error: String?
    @State private var loading = false

    private var candidates: [DeskIssue] {
        let existing = Set(desk.relations.groups[kind.section]?.links(kind).map(\.id) ?? [])
        return desk.rows.filter { row in
            row.id != source.id && !existing.contains(row.id) &&
                (query.isEmpty || "\(row.reference) \(row.title)".localizedCaseInsensitiveContains(query))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.linkKind(L10n.t(kind.rawValue))).font(fonts.title)
            Text(source.reference + " · " + source.title).foregroundStyle(Theme.fgMuted).lineLimit(2)
            HStack {
                TextField(L10n.t("#번호, 소유자/저장소#번호 또는 GitHub 이슈 URL"), text: $query)
                    .acentField()
                    .onChange(of: query) { _, _ in target = nil; error = nil }
                    .onSubmit { resolve(query) }
                Button(L10n.t("조회")) { resolve(query) }.buttonStyle(ACENTButtonStyle(.ghost, size: .md)).disabled(query.isEmpty)
            }.disabled(loading)
            if let error { Text(error).foregroundStyle(Theme.danger).font(fonts.callout) }
            if loading {
                ProgressView().controlSize(.small)
            } else if let target {
                let change = RelationChange(source: source, target: target, kind: kind, action: .add)
                VStack(alignment: .leading, spacing: 8) {
                    Label(target.title, systemImage: target.open ? "circle.circle" : "checkmark.circle")
                    Text(change.description).font(fonts.callout).textSelection(.enabled)
                    if (!target.canManage && kind.reversed) || target.repository.isArchived {
                        Text(L10n.t("대상 저장소의 변경 권한이 없거나 보관된 저장소입니다.")).foregroundStyle(Theme.warning)
                    }
                    Button(L10n.t("GitHub에 연결")) {
                        dismiss()
                        Task { await desk.relations.submit(change) }
                    }
                    .buttonStyle(ACENTButtonStyle(.accent, size: .sm))
                    .disabled(!desk.relations.canEdit(kind) || (!target.canManage && kind.reversed) || target.repository.isArchived)
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.bgGrayTint, in: RoundedRectangle(cornerRadius: Radius.md))
            } else {
                Text(L10n.t("불러온 이슈에서 선택하거나 번호와 URL로 직접 조회하세요.")).font(fonts.caption).foregroundStyle(Theme.fgMuted)
                ScrollView {
                    LazyVStack(alignment: .leading) {
                        if candidates.isEmpty {
                            Text(L10n.t("목록에 후보가 없습니다. 이슈 번호나 주소로 조회하세요."))
                                .foregroundStyle(Theme.fgMuted)
                        }
                        ForEach(candidates) { row in
                            Button { resolve(row.reference) } label: {
                                HStack {
                                    IssueStatusIcon(open: row.open)
                                    Text(row.title).lineLimit(1)
                                    Spacer()
                                    Text(row.reference).font(fonts.caption).foregroundStyle(Theme.fgMuted)
                                }.padding(6).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button(L10n.t("닫기")) { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(20).frame(width: 510, height: 390)
        .dismissSheetOnOutsideClick(enabled: !loading)
    }

    private func resolve(_ text: String) {
        guard !loading else { return }
        guard let address = IssueAddress(text, defaultRepo: source.repository.nameWithOwner) else {
            error = L10n.t("이슈 번호 또는 github.com의 이슈 주소를 입력하세요.")
            return
        }
        loading = true
        error = nil
        target = nil
        Task {
            defer { loading = false }
            do { target = try await desk.relations.find(address, source: source) }
            catch { if !LoadCancellation.shouldIgnore(error) { self.error = RelationError.explain(error) } }
        }
    }
}
