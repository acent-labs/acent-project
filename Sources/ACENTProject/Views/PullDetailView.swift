import ACENTProjectCore
import SwiftUI

struct PullDetailView: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @Bindable var desk: PullWorkspace
    var project: FollowRef? = nil
    private enum PullPane: Hashable { case conversation, files, checks }
    @State private var pane: PullPane = .conversation
    @State private var checks: PullChecksWorkspace?
    @State private var pullSize: CGSize = {
        let saved = UserDefaults.standard.array(forKey: "pullDetailSize") as? [CGFloat]
        return saved?.count == 2 ? CGSize(width: saved![0], height: saved![1]) : CGSize(width: 780, height: 610)
    }()
    @State private var method: MergeMethod?
    @State private var prompt: Prompt?

    private struct Prompt: Identifiable {
        let id = UUID()
        let action: PullAction
        let snapshot: PullDetail

        var title: String {
            if case let .merge(method) = action { return method.label }
            return L10n.t("리뷰 승인")
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            detail
            if let project {
                BorderLineVertical()
                ProjectFieldsInspector(ref: project)
            }
        }
        .background(Theme.bgElevated)
        .frame(width: pullSize.width + (project == nil ? 0 : 300), height: pullSize.height)
        .overlay(alignment: .bottomTrailing) {
            ResizeCornerHandle(size: $pullSize, range: (width: 640...1100, height: 480...900), key: "pullDetailSize")
        }
        .interactiveDismissDisabled(desk.working || !desk.draft.isEmpty)
        .dismissSheetOnOutsideClick(enabled: ModalOutsideClick.allowsDismiss(
            unsavedInput: ModalOutsideClick.pullHasUnsavedInput(draft: desk.draft),
            busy: desk.working || (project.map { store.isSavingStatus($0.project.id) } ?? false)))
        .task { await desk.refresh() }
        .onChange(of: pane) { _, next in
            if next == .files && desk.files.isEmpty { Task { await desk.loadFiles() } }
            if next == .checks { ensureChecks() }
        }
        .onChange(of: desk.detail?.headRefOid) { _, _ in
            checks?.invalidate()
            checks = nil
            if pane == .checks { ensureChecks() }
        }
        .onDisappear { checks?.invalidate() }
        .alert(item: $prompt) { item in
            let p = item.snapshot
            let message = L10n.pullConfirm(reference: p.target.reference, head: p.headRefName, base: p.baseRefName, commit: p.headRefOid)
            return Alert(title: Text(L10n.approvePrompt(item.title)), message: Text(message),
                         primaryButton: .default(Text(item.title)) {
                             Task { await desk.submit(item.action, confirmed: p) }
                         }, secondaryButton: .cancel(Text(L10n.t("취소"))))
        }
    }

    private var detail: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.sm) {
                KindIcon(kind: .pr).font(.system(size: fonts.px(13)))
                Text(desk.target.reference).font(fonts.label).tracking(fonts.captionTracking)
                    .foregroundStyle(Theme.fgMuted).textSelection(.enabled)
                Spacer()
                if desk.working { ProgressView().controlSize(.small) }
                Button {
                    Task {
                        await desk.refresh()
                        if pane == .files && desk.files.isEmpty && !desk.needsRefresh { await desk.loadFiles() }
                        if pane == .checks { await checks?.load() }
                    }
                } label: { Label(L10n.t("PR 새로고침"), systemImage: "arrow.clockwise") }.help(L10n.t("PR 새로고침"))
                if let pull = desk.detail {
                    Button { store.open(pull.url) } label: { Label(L10n.t("GitHub에서 열기"), systemImage: "arrow.up.right.square") }
                        .help(L10n.t("GitHub에서 열기"))
                }
                Button { dismiss() } label: { Label(L10n.t("닫기"), systemImage: "xmark") }
                    .help(L10n.t("닫기")).keyboardShortcut(.cancelAction)
            }
            .buttonStyle(ACENTIconButtonStyle())
            .disabled(desk.working)
            .padding(.leading, Space.xxl).padding(.trailing, Space.lg).padding(.vertical, Space.md)
            BorderLine()
            if let problem = desk.problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.danger)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 10)
                    .textSelection(.enabled)
            } else if let notice = desk.notice {
                Label(notice, systemImage: "checkmark.circle.fill").foregroundStyle(Theme.success)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 10)
            }
            if let pull = desk.detail {
                if let restriction = pull.checkRestriction {
                    Label(restriction.message, systemImage: "lock")
                        .font(fonts.caption).foregroundStyle(Theme.warning)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 10)
                }
                header(pull)
                switch pane {
                case .files: files(pull)
                case .checks:
                    if let checks {
                        PullChecksPane(checks: checks)
                    } else {
                        ProgressView(L10n.t("작업 단계를 불러오는 중")).controlSize(.small)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                case .conversation: discussion(pull)
                }
                BorderLine()
                controls(pull)
            } else {
                Spacer()
                if desk.working { ProgressView(L10n.t("PR을 불러오는 중")) }
                Spacer()
            }
        }
    }

    private func header(_ pull: PullDetail) -> some View {
        VStack(alignment: .leading, spacing: Space.md) {
            Text(pull.title).font(fonts.title).foregroundStyle(Theme.fg).lineLimit(2).textSelection(.enabled)
            HStack(spacing: Space.sm) {
                let state = pull.state == "MERGED" ? L10n.t("병합됨") : pull.state == "CLOSED" ? L10n.t("닫힘") : pull.isDraft ? L10n.t("초안") : L10n.t("열림")
                Tag(text: state, tone: pull.state == "MERGED" ? .accent : (state == L10n.t("열림") ? .outline : .muted), dot: true)
                Text("@" + (pull.author?.login ?? "ghost")).font(fonts.callout).foregroundStyle(Theme.fgMuted)
                Button { pane = .checks } label: { CIChip(state: pull.statusCheckRollup?.state) }
                    .buttonStyle(.plain)
                    .help(L10n.t("검사"))
                ReviewChip(decision: pull.reviewDecision)
                if pull.approved { Chip(text: L10n.t("내 승인 완료"), tone: .ok) }
                Spacer()
            }
            HStack(spacing: Space.sm) {
                Text("\(pull.headRefName) → \(pull.baseRefName)").lineLimit(1).truncationMode(.middle)
                Text(String(pull.headRefOid.prefix(10))).monospaced().help(pull.headRefOid)
                Spacer()
                Text("+\(pull.additions)").foregroundStyle(Theme.success).monospacedDigit()
                Text("−\(pull.deletions)").foregroundStyle(Theme.danger).monospacedDigit()
            }
            .font(fonts.caption).foregroundStyle(Theme.fgMuted).textSelection(.enabled)
            UnderlineTabs(title: L10n.t("내용"), selection: $pane, options: [
                (.conversation, L10n.conversation(pull.comments.totalCount)),
                (.files, L10n.changedFiles(pull.changedFiles)),
                (.checks, L10n.t("검사"))
            ])
            .disabled(desk.working)
        }
        .padding(.horizontal, Space.xxl).padding(.top, Space.xl)
    }

    private func discussion(_ pull: PullDetail) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    IssueBody(text: pull.body, repository: pull.repository.nameWithOwner)
                    RuleLine()
                    if desk.comments.isEmpty {
                        Text(pull.comments.totalCount > 0 ? L10n.t("댓글을 모두 불러오지 못했습니다.") : L10n.t("등록된 일반 댓글이 없습니다."))
                            .foregroundStyle(Theme.fgMuted)
                    }
                    ForEach(desk.comments) { comment in
                        VStack(alignment: .leading, spacing: 7) {
                            HStack {
                                Text("@" + (comment.author?.login ?? "ghost")).font(fonts.font(13, .semibold)).foregroundStyle(Theme.fg)
                                Text(Fmt.rel(Fmt.date(comment.updatedAt))).font(fonts.caption).foregroundStyle(Theme.fgMuted)
                            }
                            IssueBody(text: comment.body, repository: pull.repository.nameWithOwner)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .acentCard(.border, padding: EdgeInsets(top: Space.md, leading: Space.lg, bottom: Space.md, trailing: Space.lg))
                    }
                }
                .padding(Space.xxl)
            }
            if pull.canComment {
                HStack(alignment: .bottom, spacing: Space.md) {
                    TextField(L10n.t("PR에 댓글 작성"), text: $desk.draft, axis: .vertical)
                        .lineLimit(2...5).acentField()
                    Button(L10n.t("댓글 등록")) {
                        Task { await desk.submit(.comment, confirmed: pull) }
                    }
                    .buttonStyle(ACENTButtonStyle(.primary, size: .md))
                    .disabled(desk.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, Space.xxl).padding(.bottom, Space.lg)
                .disabled(desk.working || desk.needsRefresh)
            }
        }
    }

    private func files(_ pull: PullDetail) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                ForEach(desk.files) { file in
                    DisclosureGroup {
                        if let patch = file.patch {
                            ScrollView(.horizontal) {
                                Text(verbatim: patch).font(.system(size: fonts.points - 1, design: .monospaced))
                                    .fixedSize().textSelection(.enabled).padding(10)
                            }
                        } else {
                            Text(L10n.t("변경 내용은 GitHub에서 확인하세요.")).foregroundStyle(Theme.fgMuted).padding(10)
                        }
                    } label: {
                        HStack {
                            Text(file.previous_filename.map { "\($0) → \(file.filename)" } ?? file.filename)
                                .lineLimit(1).truncationMode(.middle).help(file.filename)
                            Spacer()
                            Text("+\(file.additions)").foregroundStyle(Theme.success)
                            Text("−\(file.deletions)").foregroundStyle(Theme.danger)
                        }
                    }
                    .acentCard(.border, padding: EdgeInsets(top: Space.md, leading: Space.lg, bottom: Space.md, trailing: Space.lg))
                }
                if desk.nextPage != nil && !desk.working && !desk.needsRefresh {
                    Button(L10n.t("변경 파일 더 보기")) { Task { await desk.loadFiles() } }
                } else if !desk.working && desk.files.count != pull.changedFiles {
                    Text(L10n.t("전체 파일을 확인하려면 GitHub에서 열어 주세요.")).foregroundStyle(Theme.fgMuted)
                }
                if pull.changedFiles == 0 { Text(L10n.t("변경된 파일이 없습니다.")) }
            }.padding(Space.xxl)
        }
    }

    private func ensureChecks() {
        guard checks == nil, let sha = desk.detail?.headRefOid else { return }
        checks = desk.makeChecks(headSHA: sha)
    }

    private func controls(_ pull: PullDetail) -> some View {
        let selected = method.flatMap { pull.methods.contains($0) ? $0 : nil } ?? pull.methods.first
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                if let reason = pull.approvalBlock { Text(reason) }
                Text(pull.mergeBlock ?? L10n.canMerge(pull.baseRefName))
            }
            .font(fonts.caption).foregroundStyle(Theme.fgMuted)
            Spacer()
            Button(L10n.t("리뷰 승인")) { prompt = Prompt(action: .approve, snapshot: pull) }
                .buttonStyle(ACENTButtonStyle(.ghost, size: .md))
                .disabled(pull.approvalBlock != nil)
            if let selected {
                DeskMenu(title: L10n.t("병합 방식"), selection: Binding(get: { selected }, set: { method = $0 }),
                         options: pull.methods.map { ($0, $0.label) })
                    .disabled(pull.mergeBlock != nil)
                Button(L10n.t("병합")) { prompt = Prompt(action: .merge(selected), snapshot: pull) }
                    .buttonStyle(ACENTButtonStyle(.accent, size: .md))
                    .disabled(pull.mergeBlock != nil)
            }
        }
        .padding(.horizontal, Space.xxl).padding(.vertical, Space.lg)
        .background(Theme.bgGrayTint)
        .disabled(desk.working || desk.needsRefresh)
    }
}
