import SwiftUI

struct PullDetailView: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    @Bindable var desk: PullWorkspace
    @State private var filesTab = false
    @State private var method: MergeMethod?
    @State private var prompt: Prompt?

    private struct Prompt: Identifiable {
        let id = UUID()
        let action: PullAction
        let snapshot: PullDetail

        var title: String {
            if case let .merge(method) = action { return method.label }
            return "리뷰 승인"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "arrow.triangle.pull").foregroundStyle(Palette.green)
                Text(desk.target.reference).font(fonts.headline).textSelection(.enabled)
                Spacer()
                if desk.working { ProgressView().controlSize(.small) }
                if let pull = desk.detail {
                    Button("GitHub에서 열기") { store.open(pull.url) }.buttonStyle(.link)
                }
                Button {
                    Task {
                        await desk.refresh()
                        if filesTab && desk.files.isEmpty && !desk.needsRefresh { await desk.loadFiles() }
                    }
                } label: { Image(systemName: "arrow.clockwise") }.help("PR 새로고침")
                Button("닫기") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .disabled(desk.working)
            .padding(.horizontal, 20).padding(.vertical, 12)
            Divider()
            if let problem = desk.problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Palette.red)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 10)
                    .textSelection(.enabled)
            } else if let notice = desk.notice {
                Label(notice, systemImage: "checkmark.circle.fill").foregroundStyle(Palette.green)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 10)
            }
            if let pull = desk.detail {
                if let restriction = pull.checkRestriction {
                    Label(restriction.message, systemImage: "lock")
                        .font(fonts.caption).foregroundStyle(Palette.orange)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.top, 10)
                }
                header(pull)
                Divider()
                if filesTab {
                    files(pull)
                } else {
                    discussion(pull)
                }
                Divider()
                controls(pull)
            } else {
                Spacer()
                if desk.working { ProgressView("PR을 불러오는 중") }
                Spacer()
            }
        }
        .frame(width: 780, height: 610)
        .interactiveDismissDisabled(desk.working || !desk.draft.isEmpty)
        .task { await desk.refresh() }
        .onChange(of: filesTab) { _, show in
            if show && desk.files.isEmpty { Task { await desk.loadFiles() } }
        }
        .alert(item: $prompt) { item in
            let p = item.snapshot
            let message = "\(p.target.reference)\n\(p.headRefName) → \(p.baseRefName)\n커밋 \(p.headRefOid)\n\nGitHub에 바로 반영됩니다."
            return Alert(title: Text("\(item.title)을 진행할까요?"), message: Text(message),
                         primaryButton: .default(Text(item.title)) {
                             Task { await desk.submit(item.action, confirmed: p) }
                         }, secondaryButton: .cancel(Text("취소")))
        }
    }

    private func header(_ pull: PullDetail) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(pull.title).font(fonts.title.weight(.semibold)).lineLimit(2).textSelection(.enabled)
            HStack {
                Chip(text: pull.state == "MERGED" ? "병합됨" : pull.state == "CLOSED" ? "닫힘" : pull.isDraft ? "초안" : "열림")
                Text("@" + (pull.author?.login ?? "ghost"))
                CIChip(state: pull.statusCheckRollup?.state)
                ReviewChip(decision: pull.reviewDecision)
                if pull.approved { Chip(text: "내 승인 완료", tone: .ok) }
                Spacer()
                Picker("내용", selection: $filesTab) {
                    Text("대화 \(pull.comments.totalCount)").tag(false)
                    Text("변경 파일 \(pull.changedFiles)").tag(true)
                }
                .labelsHidden().pickerStyle(.segmented).fixedSize().disabled(desk.working)
            }
            HStack {
                Text("\(pull.headRefName) → \(pull.baseRefName)").lineLimit(1).truncationMode(.middle)
                Text(String(pull.headRefOid.prefix(10))).monospaced().help(pull.headRefOid)
                Spacer()
                Text("+\(pull.additions)").foregroundStyle(Palette.green)
                Text("−\(pull.deletions)").foregroundStyle(Palette.red)
            }
            .font(fonts.callout).foregroundStyle(.secondary).textSelection(.enabled)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
    }

    private func discussion(_ pull: PullDetail) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    IssueBody(text: pull.body)
                    Divider()
                    if desk.comments.isEmpty {
                        Text(pull.comments.totalCount > 0 ? "댓글을 모두 불러오지 못했습니다." : "등록된 일반 댓글이 없습니다.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(desk.comments) { comment in
                        VStack(alignment: .leading, spacing: 7) {
                            HStack {
                                Text("@" + (comment.author?.login ?? "ghost")).fontWeight(.semibold)
                                Text(Fmt.rel(Fmt.date(comment.updatedAt))).foregroundStyle(.secondary)
                            }.font(fonts.callout)
                            IssueBody(text: comment.body)
                        }
                        .padding(12)
                        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                    }
                }
                .padding(20)
            }
            if pull.canComment {
                HStack(alignment: .bottom, spacing: 12) {
                    TextField("PR에 댓글 작성", text: $desk.draft, axis: .vertical)
                        .lineLimit(2...5).textFieldStyle(.plain).padding(10)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                    Button("댓글 등록") {
                        Task { await desk.submit(.comment, confirmed: pull) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(desk.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.horizontal, 20).padding(.bottom, 14)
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
                            Text("변경 내용은 GitHub에서 확인하세요.").foregroundStyle(.secondary).padding(10)
                        }
                    } label: {
                        HStack {
                            Text(file.previous_filename.map { "\($0) → \(file.filename)" } ?? file.filename)
                                .lineLimit(1).truncationMode(.middle).help(file.filename)
                            Spacer()
                            Text("+\(file.additions)").foregroundStyle(Palette.green)
                            Text("−\(file.deletions)").foregroundStyle(Palette.red)
                        }
                    }
                    .padding(12)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                }
                if desk.nextPage != nil && !desk.working && !desk.needsRefresh {
                    Button("변경 파일 더 보기") { Task { await desk.loadFiles() } }
                } else if !desk.working && desk.files.count != pull.changedFiles {
                    Text("전체 파일을 확인하려면 GitHub에서 열어 주세요.").foregroundStyle(.secondary)
                }
                if pull.changedFiles == 0 { Text("변경된 파일이 없습니다.") }
            }.padding(18)
        }
    }

    private func controls(_ pull: PullDetail) -> some View {
        let selected = method.flatMap { pull.methods.contains($0) ? $0 : nil } ?? pull.methods.first
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                if let reason = pull.approvalBlock { Text(reason) }
                Text(pull.mergeBlock ?? "\(pull.baseRefName) 브랜치에 병합할 수 있습니다.")
            }
            .font(fonts.caption).foregroundStyle(.secondary)
            Spacer()
            Button("리뷰 승인") { prompt = Prompt(action: .approve, snapshot: pull) }
                .disabled(pull.approvalBlock != nil)
            if let selected {
                Picker("병합 방식", selection: Binding(get: { selected }, set: { method = $0 })) {
                    ForEach(pull.methods) { Text($0.label).tag($0) }
                }
                .labelsHidden().fixedSize().disabled(pull.mergeBlock != nil)
                Button("병합") { prompt = Prompt(action: .merge(selected), snapshot: pull) }
                    .disabled(pull.mergeBlock != nil)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .disabled(desk.working || desk.needsRefresh)
    }
}
