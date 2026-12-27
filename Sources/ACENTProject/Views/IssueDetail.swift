import ACENTProjectCore
import SwiftUI

struct IssueDetail: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @Bindable var desk: IssueWorkspace
    let id: String
    var closesSheet = false
    @State private var editing = false
    @State private var editingComment: String?

    private func close() {
        if closesSheet { dismiss() } else { desk.closeDetail() }
    }

    var body: some View {
        let row = desk.details[id]
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if !desk.relationHistory.isEmpty {
                    Button { Task { await desk.previousIssue() } } label: {
                        Image(systemName: "chevron.left")
                    }
                    .help(L10n.t("이전 이슈로 돌아가기")).disabled(desk.relations.saving)
                }
                if let row {
                    Text(row.reference).font(fonts.label).tracking(fonts.captionTracking).foregroundStyle(Theme.fgMuted)
                        .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                }
                Spacer()
                if desk.busyID == id || desk.saving || desk.relations.saving { ProgressView().controlSize(.small) }
                if let row {
                    Button { store.copy(row.url.absoluteString) } label: { Image(systemName: "link") }
                        .help(L10n.t("이슈 링크 복사"))
                    Button { store.open(row.url) } label: { Image(systemName: "arrow.up.right.square") }
                        .help(L10n.t("GitHub에서 열기"))
                }
                Button { close() } label: { Image(systemName: "xmark") }
                    .help(L10n.t("상세 닫기"))
                    .modifier(SheetCancelShortcut(enabled: closesSheet))
            }
            .buttonStyle(ACENTIconButtonStyle())
            .padding(.horizontal, 18).frame(minHeight: fonts.points + 24)
            RuleLine()
            if let problem = desk.detailErrors[id] {
                HStack {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.danger)
                    Spacer()
                    Button(L10n.t("다시 시도")) { Task { await desk.show(id) } }
                }
                .font(fonts.callout).padding()
            }
            if let row {
                UnderlineTabs(title: L10n.t("이슈 상세"), selection: $desk.showingRelations, options: [(false, L10n.t("본문·댓글")), (true, L10n.t("계층·의존성"))])
                    .padding(.horizontal, Space.xl).padding(.top, Space.sm)
                    .disabled(desk.saving || desk.relations.saving)
                if desk.showingRelations {
                    IssueRelationsView(desk: desk, issue: row)
                } else {
                    discussion(row)
                }
            } else {
                Spacer()
                if desk.busyID == id { ProgressView(L10n.t("이슈를 불러오는 중")).controlSize(.small) }
                Spacer()
            }
        }
        .background(Theme.canvas)
        .sheet(isPresented: $editing) {
            if let row { IssueEditor(desk: desk, issue: row) }
        }
        .sheet(item: $desk.openedLinkedPull, onDismiss: { desk.closeLinkedPull() }) { pullDesk in
            PullDetailView(desk: pullDesk)
                .environment(store)
        }
    }

    @ViewBuilder
    private func linkedPulls(_ row: DeskIssue) -> some View {
        let pulls = desk.linkedPulls[row.id] ?? []
        if let problem = desk.linkedPullErrors[row.id] {
            VStack(alignment: .leading, spacing: Space.sm) {
                Label(L10n.t("연결된 PR"), systemImage: "arrow.triangle.pull")
                    .font(fonts.headline)
                HStack {
                    Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.danger)
                    Spacer()
                    Button(L10n.t("연결된 PR 다시 시도")) { Task { await desk.show(row.id) } }
                }
                .font(fonts.callout)
            }
        } else if !pulls.isEmpty {
            VStack(alignment: .leading, spacing: Space.sm) {
                Label(L10n.linkedPulls(pulls.count), systemImage: "arrow.triangle.pull")
                    .font(fonts.headline)
                ForEach(pulls) { pull in
                    Button { desk.openLinkedPull(pull) } label: {
                        HStack(alignment: .top, spacing: Space.md) {
                            KindIcon(kind: .pr).font(.system(size: fonts.px(14))).padding(.top, 2)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(pull.title).font(fonts.body).foregroundStyle(Theme.fg).lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                WrapLayout(spacing: 6) {
                                    WorkNumberBadge(text: "#\(pull.number)")
                                    Text(pull.repo).lineLimit(1).truncationMode(.middle)
                                    Tag(text: pull.stateLabel,
                                        tone: pull.state == "MERGED" ? .accent : (pull.state == "OPEN" && !pull.isDraft ? .outline : .muted),
                                        dot: true)
                                    CIChip(state: pull.ci)
                                    ReviewChip(decision: pull.reviewDecision)
                                }
                                .font(fonts.caption)
                                .foregroundStyle(Theme.fgMuted)
                            }
                        }
                        .padding(.horizontal, Space.md)
                        .padding(.vertical, Space.sm)
                    }
                    .buttonStyle(ACENTRowButtonStyle())
                    .help(L10n.t("연결된 PR 열기"))
                    .accessibilityLabel("\(pull.reference) \(pull.title)")
                }
            }
        }
    }

    private func discussion(_ row: DeskIssue) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    summary(row)
                    if let summary = desk.relations.summaries[id], summary.hasLinks {
                        Button { desk.showingRelations = true } label: {
                            RelationBadges(summary: summary, open: row.open)
                        }
                        .buttonStyle(.plain).help(L10n.t("계층과 의존성 보기"))
                    }
                    IssueProperties(desk: desk, issue: row)
                    linkedPulls(row)
                    RuleLine()
                    IssueBody(text: row.body ?? "", repository: row.repo)
                    RuleLine()
                    Label(L10n.comments(row.comments.totalCount), systemImage: "bubble.left")
                        .font(fonts.headline)
                    ForEach(desk.threads[id] ?? []) { comment in
                        thread(comment, row)
                    }
                }
                .padding(20)
                .disabled(desk.saving || desk.detailErrors[id] != nil)
            }
            RuleLine()
            if row.canComment {
                CommentEditor(desk: desk, issue: row, comment: nil) {}
                    .padding(14)
                    .disabled(desk.saving || desk.detailErrors[id] != nil)
            } else {
                Label(L10n.t("읽기 전용"), systemImage: "lock").foregroundStyle(Theme.fgMuted).padding()
            }
        }
    }

    private func summary(_ row: DeskIssue) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(row.title).font(fonts.title).foregroundStyle(Theme.fg).textSelection(.enabled)
                .lineSpacing(fonts.lineSpacing(size: fonts.px(20), lineHeight: 1.3))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Space.sm) {
                Tag(text: row.open ? L10n.t("열림") : L10n.t("닫힘"), tone: row.open ? .outline : .muted, dot: true)
                Text("@" + (row.author?.login ?? "ghost")).foregroundStyle(Theme.fgMuted).lineLimit(1)
                Text(Fmt.rel(Fmt.date(row.updatedAt))).foregroundStyle(Theme.fgMuted).lineLimit(1)
                Spacer()
                Button(L10n.t("Claude로 구현")) {
                    store.openClaudeCode(for: row)
                }
                .buttonStyle(ACENTButtonStyle(.accent, size: .sm))
                .disabled(store.isLaunchingClaude(for: row))
                .help(L10n.t("설치된 Claude Code로 이 이슈의 클라우드 구현을 시작합니다."))
                .accessibilityHint(L10n.t("설치된 Claude Code로 이 이슈의 클라우드 구현을 시작합니다."))
                if row.editable {
                    Button(L10n.t("편집")) {
                        desk.saveError = nil
                        editing = true
                    }
                }
                if row.canSetState {
                    Button(row.open ? L10n.t("이슈 닫기") : L10n.t("다시 열기")) {
                        Task { await desk.toggleState(row) }
                    }
                    .fixedSize()
                }
            }
            .font(fonts.callout)
            ClaudeImplementationStatusRow(desk: desk, issue: row)
        }
        .task(id: row.id) {
            await store.refreshClaudeImplementation(for: row, force: true)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(ClaudeImplementation.pollInterval))
                guard store.claudeImplementation(for: row) != nil else { continue }
                await store.refreshClaudeImplementation(for: row)
            }
        }
    }

    private func thread(_ comment: IssueComment, _ row: DeskIssue) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("@" + (comment.author?.login ?? "ghost")).font(fonts.font(13, .semibold)).foregroundStyle(Theme.fg)
                Text(Fmt.rel(Fmt.date(comment.updatedAt))).font(fonts.caption).foregroundStyle(Theme.fgMuted)
                Spacer()
                if desk.canEditComment(comment, on: row), editingComment != comment.id {
                    Button(L10n.t("수정")) {
                        if desk.drafts[comment.id] == nil { desk.drafts[comment.id] = comment.body }
                        editingComment = comment.id
                    }.buttonStyle(ACENTLinkButtonStyle())
                }
            }
            .font(fonts.callout)
            if editingComment == comment.id {
                CommentEditor(desk: desk, issue: row, comment: comment) { editingComment = nil }
            } else {
                IssueBody(text: comment.body, repository: row.repo)
            }
        }
        .acentCard(.border, padding: EdgeInsets(top: Space.md, leading: Space.lg, bottom: Space.md, trailing: Space.lg))
    }
}

struct IssueBody: View {
    let text: String
    var repository: String? = nil
    var body: some View {
        let blocks = MarkdownBlock.parse(text, repository: repository)
        Group {
            if blocks.isEmpty {
                Text(L10n.t("본문이 없습니다.")).foregroundStyle(Theme.fgSubtle)
            } else {
                MarkdownBlocks(blocks: blocks)
            }
        }
        .environment(\.openURL, OpenURLAction { url in
            ["https", "http"].contains(url.scheme?.lowercased() ?? "") ? .systemAction : .discarded
        })
        .foregroundStyle(Theme.fg)
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct IssueProperties: View {
    @Environment(\.deskFonts) private var fonts
    let desk: IssueWorkspace
    let issue: DeskIssue
    @State private var choosing: IssueField?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(IssueField.allCases) { field in
                let values = issue.values(field)
                let editable = issue.canEdit(field) && !desk.saving
                PropertyRow(label: L10n.t(field.rawValue), icon: field.icon) {
                    Button {
                        choosing = field
                    } label: {
                        if field == .labels && !values.isEmpty {
                            WrapLayout(spacing: Space.xs) {
                                ForEach(values) { IssueLabel(label: $0) }
                            }
                            .padding(.horizontal, Space.sm).padding(.vertical, Space.xs)
                            .contentShape(Rectangle())
                        } else {
                            PropertyValueLabel(
                                text: values.isEmpty ? L10n.t("없음") : values.map { (field == .assignees ? "@" : "") + $0.name }.joined(separator: ", "),
                                placeholder: values.isEmpty, editable: editable)
                        }
                    }
                    .buttonStyle(.plain)
                    .disabled(!editable)
                    .help(issue.canEdit(field) ? L10n.changeField(L10n.t(field.rawValue)) : L10n.t("읽기 전용"))
                    .popover(isPresented: Binding(get: { choosing == field }, set: { if !$0 { choosing = nil } })) {
                        FieldPicker(desk: desk, issue: issue, field: field).modifier(DeskTypography())
                    }
                }
            }
        }
    }
}

private struct FieldPicker: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(\.dismiss) private var dismiss
    let desk: IssueWorkspace
    let issue: DeskIssue
    let field: IssueField
    @State private var options: IssueChoices?
    @State private var problem: String?
    @State private var search = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(L10n.t(field.rawValue)) · \(issue.reference)").lineLimit(1).font(fonts.headline).foregroundStyle(Theme.fg)
            if let options {
                let existing = issue.values(field)
                let all = existing + options.values.filter { candidate in !existing.contains { $0.id == candidate.id } }
                TextField(L10n.t("찾기"), text: $search).acentField()
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        if field == .milestone && !existing.isEmpty {
                            choice(nil, options, selected: false)
                        }
                        ForEach(all.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { item in
                            choice(item, options, selected: existing.contains { $0.id == item.id })
                        }
                        if all.isEmpty { Text(L10n.t("선택 가능한 항목이 없습니다.")).foregroundStyle(Theme.fgMuted) }
                    }
                }
            } else if let problem {
                Text(problem).foregroundStyle(Theme.danger)
            } else {
                ProgressView().controlSize(.small)
            }
            Spacer(minLength: 0)
        }
        .frame(width: 270, height: 260, alignment: .leading).padding(14)
        .task(id: issue.repository.id) {
            do { options = try await desk.choices(field, for: issue) }
            catch { if !LoadCancellation.shouldIgnore(error) { problem = error.localizedDescription } }
        }
    }

    private func choice(_ value: IssueOption?, _ options: IssueChoices, selected: Bool) -> some View {
        Button {
            dismiss()
            Task { await desk.set(value, from: options, on: issue) }
        } label: {
            HStack {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Theme.interactive : Theme.fgMuted)
                Text(value?.name ?? L10n.t("마일스톤 해제")).lineLimit(1)
                Spacer()
            }
            .padding(6).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct CommentEditor: View {
    @Environment(\.deskFonts) private var fonts
    @Bindable var desk: IssueWorkspace
    let issue: DeskIssue
    let comment: IssueComment?
    let finished: () -> Void

    var body: some View {
        let key = comment?.id ?? issue.id
        let draft = Binding(get: { desk.drafts[key] ?? "" }, set: { desk.drafts[key] = $0 })
        VStack(alignment: .trailing, spacing: 8) {
            TextField(comment == nil ? L10n.t("댓글 작성") : L10n.t("댓글 수정"), text: draft, axis: .vertical)
                .lineLimit(2...8).acentField()
            HStack {
                Text("@" + desk.login).font(fonts.caption).foregroundStyle(Theme.fgMuted)
                Spacer()
                if comment != nil {
                    Button(L10n.t("취소")) { desk.drafts[key] = nil; finished() }
                }
                Button(comment == nil ? L10n.t("댓글 등록") : L10n.t("수정 저장")) {
                    Task {
                        if await desk.submitComment(issue, editing: comment) { finished() }
                    }
                }
                .buttonStyle(ACENTButtonStyle(.accent, size: .sm))
                .disabled(desk.saving || draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }
}

struct IssueEditor: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Bindable var desk: IssueWorkspace
    let issue: DeskIssue?
    var parent: RelatedIssue? = nil
    @State private var edit = IssueText()
    @State private var original: DeskIssue?

    private var issueEditorAllowsOutsideDismiss: Bool {
        let unsaved = issue == nil
            ? ModalOutsideClick.issueCreateHasUnsavedInput(desk.newIssue)
            : ModalOutsideClick.issueEditHasUnsavedInput(
                current: edit,
                original: original.map { IssueText(title: $0.title, body: $0.body ?? "") })
        return ModalOutsideClick.allowsDismiss(unsavedInput: unsaved, busy: desk.saving)
    }

    var body: some View {
        let value = issue == nil ? $desk.newIssue : $edit
        let repo = store.repos?.first { $0.nwo == desk.newRepository && $0.canCreateIssue && !$0.isArchived }
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(parent != nil ? L10n.t("새 하위 이슈") : issue == nil ? L10n.t("새 이슈") : L10n.t("이슈 편집")).font(fonts.title)
                Spacer()
                if let issue {
                    Text(issue.reference).foregroundStyle(Theme.fgMuted)
                } else {
                    RepoChoice(selection: $desk.newRepository, creating: true).frame(width: 280)
                }
            }
            if let parent {
                Label(L10n.parentIssue(parent.reference, parent.title), systemImage: "arrow.turn.up.left")
                    .font(fonts.callout).lineLimit(2)
            }
            TextField(L10n.t("이슈 제목"), text: value.title).acentField()
            TextEditor(text: value.body).font(fonts.body).lineSpacing(fonts.bodyLineSpacing).padding(8)
                .scrollContentBackground(.hidden)
                .background(Theme.bgElevated, in: RoundedRectangle(cornerRadius: Radius.md))
                .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(Theme.border))
                .accessibilityLabel(L10n.t("이슈 본문"))
            if let message = desk.saveError {
                Text(message).foregroundStyle(Theme.danger).font(fonts.callout).textSelection(.enabled)
            }
            HStack {
                if desk.saving { ProgressView().controlSize(.small) }
                Text(issue == nil ? L10n.t("선택한 저장소에 GitHub 이슈를 만듭니다.") : L10n.t("변경 사항은 GitHub에 저장됩니다."))
                    .foregroundStyle(Theme.fgMuted).font(fonts.caption)
                Spacer()
                Button(L10n.t("취소")) {
                    if issue == nil { desk.newIssue = IssueText() }
                    desk.saveError = nil
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                Button(issue == nil ? L10n.t("이슈 만들기") : L10n.t("저장")) {
                    Task {
                        if let original {
                            if await desk.edit(original, text: edit) { dismiss() }
                        } else if issue == nil, let repo, await desk.create(in: repo, parent: parent) { dismiss() }
                    }
                }
                .buttonStyle(ACENTButtonStyle(.accent, size: .sm))
                .disabled(!value.wrappedValue.valid || (issue == nil && repo == nil))
            }
        }
        .padding(22).frame(width: 580, height: 400)
        .disabled(desk.saving)
        .interactiveDismissDisabled()
        .dismissSheetOnOutsideClick(enabled: issueEditorAllowsOutsideDismiss)
        .onAppear {
            original = issue
            if let issue { edit = IssueText(title: issue.title, body: issue.body ?? "") }
        }
    }
}

private struct ClaudeImplementationStatusRow: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    let desk: IssueWorkspace
    let issue: DeskIssue

    var body: some View {
        let _ = store.claudeImplementationRevision
        VStack(alignment: .leading, spacing: 6) {
            if store.isLaunchingClaude(for: issue) {
                HStack(spacing: Space.sm) {
                    ProgressView().controlSize(.small)
                    Text(L10n.t("Claude 클라우드 세션을 시작하는 중"))
                        .font(fonts.caption)
                        .foregroundStyle(Theme.fgMuted)
                }
            }
            if let error = store.claudeLaunchError(for: issue) {
                Text(error)
                    .font(fonts.caption)
                    .foregroundStyle(Theme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if store.needsClaudeSettingsChoice(for: issue) {
                HStack(spacing: Space.sm) {
                    Button(L10n.t("설정 보내지 않고 시작")) {
                        store.chooseClaudeHomeSettings(for: issue, send: false)
                    }
                    .buttonStyle(ACENTButtonStyle(.accent, size: .sm))
                    Button(L10n.t("이 Mac 설정 보내기")) {
                        store.chooseClaudeHomeSettings(for: issue, send: true)
                    }
                    .buttonStyle(ACENTButtonStyle(.ghost, size: .sm))
                }
            }
            if store.canRetryUnconfirmedClaudeLaunch(for: issue) {
                Button(L10n.t("세션이 시작되지 않았으면 다시 시도")) {
                    store.retryUnconfirmedClaudeLaunch(for: issue)
                }
                .buttonStyle(ACENTLinkButtonStyle())
            }
            if let request = store.claudeImplementation(for: issue) {
                HStack(spacing: Space.sm) {
                    Text(L10n.t("Claude 구현")).font(fonts.caption).foregroundStyle(Theme.fgMuted)
                    Tag(text: request.status.label, tone: tone(request.status), dot: true)
                    Spacer()
                    if let sessionURL = request.sessionURL {
                        Button(L10n.t("세션 열기")) { store.open(sessionURL) }
                            .buttonStyle(ACENTLinkButtonStyle())
                    }
                    if request.pullNumber != nil {
                        Button(L10n.t("해당 PR 열기")) { openPull(request) }
                            .buttonStyle(ACENTLinkButtonStyle())
                    } else if request.branchURL != nil {
                        Button(L10n.t("해당 브랜치 열기")) { store.open(request.branchURL) }
                            .buttonStyle(ACENTLinkButtonStyle())
                    }
                }
                Text(request.status.detail)
                    .font(fonts.caption)
                    .foregroundStyle(Theme.fgMuted)
                    .fixedSize(horizontal: false, vertical: true)
                if let reference = request.pullReference {
                    Text(reference).font(fonts.caption).foregroundStyle(Theme.fgMuted)
                } else if let branch = request.branchName {
                    Text(branch).font(fonts.caption).foregroundStyle(Theme.fgMuted)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(L10n.t("Claude 구현")) \(store.claudeImplementation(for: issue)?.status.label ?? "")")
    }

    private func tone(_ status: ClaudeImplementationStatus) -> TagTone {
        switch status {
        case .awaitingStart, .started: return .muted
        case .inProgress: return .info
        case .implemented: return .accent
        case .merged: return .success
        case .closedUnmerged: return .warning
        }
    }

    private func openPull(_ request: ClaudeImplementationRequest) {
        if let id = request.pullID, let number = request.pullNumber {
            desk.openTrackedPull(id: id, repo: request.repository, number: number)
        } else {
            store.open(request.pullURL)
        }
    }
}

private struct SheetCancelShortcut: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.keyboardShortcut(.cancelAction)
        } else {
            content
        }
    }
}
