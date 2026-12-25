import ACENTProjectCore
import SwiftUI

struct OrganizationSwitcherMenu: View {
    @Environment(AppStore.self) private var store

    var body: some View {
        if OrganizationSwitcher.isVisible(auth: store.auth) {
            Menu {
                ForEach(OrganizationSwitcher.choices(login: store.login, organizationLogins: store.orgs.map(\.login)), id: \.filter) { choice in
                    Button {
                        store.selectOrganization(choice.filter)
                    } label: {
                        if store.organizationFilter == choice.filter {
                            Label(choice.title, systemImage: "checkmark")
                        } else {
                            Text(choice.title)
                        }
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    Text(OrganizationSwitcher.mark(for: store.organizationFilter))
                        .font(IOSFont.caption.weight(.semibold))
                        .frame(width: 22, height: 22)
                        .background(IOSTheme.bgBlueTint, in: Circle())
                    Text(OrganizationSwitcher.title(for: store.organizationFilter))
                        .font(IOSFont.callout.weight(.semibold))
                        .lineLimit(1)
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(IOSTheme.fgMuted)
                }
            }
            .accessibilityLabel(OrganizationSwitcher.menuTitle)
        }
    }
}

struct CIChip: View {
    let state: String?

    var body: some View {
        let label = iosCILabel(state)
        if !label.isEmpty {
            Text(label)
                .font(IOSFont.caption.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .foregroundStyle(iosCIColor(state))
                .background(iosCIColor(state).opacity(0.12), in: Capsule())
        }
    }
}

struct TagChip: View {
    let text: String
    var color: Color = IOSTheme.fgMuted

    var body: some View {
        Text(text)
            .font(IOSFont.caption)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(color)
            .background(IOSTheme.bgGrayTint, in: Capsule())
    }
}

struct LabelChip: View {
    let label: IssueOption

    var body: some View {
        let color = Color(githubHex: label.color) ?? IOSTheme.fgMuted
        Text(label.name)
            .font(IOSFont.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(color)
            .background(color.opacity(0.16), in: Capsule())
    }
}

struct MetadataChip: View {
    let title: String
    var value: String
    var tint: Color = IOSTheme.fg
    var editable = false

    var body: some View {
        HStack(spacing: 4) {
            Text(title)
                .foregroundStyle(IOSTheme.fgMuted)
            Text(value)
                .foregroundStyle(tint)
                .lineLimit(1)
            if editable {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(IOSTheme.fgMuted)
            }
        }
        .font(IOSFont.caption)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(IOSTheme.bgGrayTint, in: Capsule())
    }
}

struct MetadataGridCell: View {
    let title: String
    var value: String
    var tint: Color = IOSTheme.fg
    var editable = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(IOSFont.caption)
                .foregroundStyle(IOSTheme.fgMuted)
                .lineLimit(1)
            HStack(spacing: 4) {
                Text(value)
                    .font(IOSFont.callout)
                    .foregroundStyle(tint)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if editable {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(IOSTheme.fgMuted)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
        .background(IOSTheme.bgGrayTint, in: RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(IOSTheme.border.opacity(0.7))
        )
    }
}

struct IOSWrapLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal: proposal, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let result = arrange(proposal: ProposedViewSize(width: bounds.width, height: bounds.height), subviews: subviews)
        for (index, origin) in result.origins.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + origin.x, y: bounds.minY + origin.y),
                proposal: ProposedViewSize(result.sizes[index])
            )
        }
    }

    private func arrange(proposal: ProposedViewSize, subviews: Subviews) -> (size: CGSize, origins: [CGPoint], sizes: [CGSize]) {
        let limit = proposal.width ?? .infinity
        var origins: [CGPoint] = []
        var sizes: [CGSize] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var width: CGFloat = 0
        for subview in subviews {
            var size = subview.sizeThatFits(.unspecified)
            if size.width > limit {
                size = subview.sizeThatFits(ProposedViewSize(width: limit, height: nil))
            }
            if x > 0, x + size.width > limit {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            sizes.append(size)
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
            width = max(width, x - spacing)
        }
        return (CGSize(width: proposal.width ?? width, height: y + rowHeight), origins, sizes)
    }
}

extension Color {
    init?(githubHex: String?) {
        guard var hex = githubHex?.trimmingCharacters(in: .whitespacesAndNewlines), !hex.isEmpty else { return nil }
        if hex.hasPrefix("#") { hex.removeFirst() }
        guard hex.count == 6, let value = UInt32(hex, radix: 16) else { return nil }
        self.init(hex: value)
    }
}

struct MarkdownBody: View {
    let text: String
    var repository: String? = nil

    var body: some View {
        let blocks = MarkdownBlock.parse(text, repository: repository)
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            Text(L10n.t("본문이 없습니다."))
                .font(IOSFont.callout)
                .foregroundStyle(IOSTheme.fgMuted)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                    MarkdownBlockView(block: block)
                }
            }
        }
    }
}

private struct MarkdownBlockView: View {
    let block: MarkdownBlock

    var body: some View {
        switch block {
        case .paragraph(let text):
            Text(text).font(IOSFont.body).textSelection(.enabled)
        case .heading(let level, let text):
            Text(text).font(level <= 2 ? IOSFont.title : IOSFont.headline).textSelection(.enabled)
        case .list(let ordered, let items):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .top, spacing: 8) {
                        Text(ordered ? "\(item.number ?? index + 1)." : "•")
                            .font(IOSFont.body)
                            .foregroundStyle(IOSTheme.fgMuted)
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(Array(item.blocks.enumerated()), id: \.offset) { _, child in
                                MarkdownBlockView(block: child)
                            }
                        }
                    }
                }
            }
        case .quote(let blocks):
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, child in
                    MarkdownBlockView(block: child)
                }
            }
            .padding(.leading, 10)
            .overlay(alignment: .leading) { Rectangle().fill(IOSTheme.acentBlue).frame(width: 3) }
        case .code(_, let text):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(text)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
            }
            .padding(10)
            .background(IOSTheme.bgGrayTint, in: RoundedRectangle(cornerRadius: 8))
        case .table(let table):
            ScrollView(.horizontal, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(Array(table.header.enumerated()), id: \.offset) { _, cell in
                            Text(cell).font(IOSFont.caption.weight(.semibold)).frame(minWidth: 80, alignment: .leading)
                        }
                    }
                    ForEach(Array(table.rows.enumerated()), id: \.offset) { _, row in
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                Text(cell).font(IOSFont.caption).frame(minWidth: 80, alignment: .leading)
                            }
                        }
                    }
                }
            }
        case .rule:
            Divider()
        case .details(let summary, _, let blocks):
            DisclosureGroup {
                ForEach(Array(blocks.enumerated()), id: \.offset) { _, child in
                    MarkdownBlockView(block: child)
                }
            } label: {
                Text(summary).font(IOSFont.headline)
            }
        }
    }
}

struct JobsProgressView: View {
    @Bindable var workspace: RunJobsWorkspace
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let problem = workspace.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(IOSTheme.danger)
                    .font(IOSFont.callout)
            }
            if workspace.loading && workspace.jobs.isEmpty {
                ProgressView(L10n.t("작업 단계를 불러오는 중"))
            } else if workspace.jobs.isEmpty {
                Text(L10n.t("작업 단계가 없습니다")).foregroundStyle(IOSTheme.fgMuted)
            } else {
                ForEach(workspace.jobs) { job in
                    jobCard(job)
                }
            }
        }
        .task { await poll() }
    }

    private func jobCard(_ job: ActionJob) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Circle().fill(iosCIColor(job.state)).frame(width: 8, height: 8)
                Text(job.name).font(IOSFont.headline).lineLimit(2)
                Spacer()
                Text(iosCILabel(job.state).isEmpty ? (job.status ?? "") : iosCILabel(job.state))
                    .font(IOSFont.caption)
                    .foregroundStyle(IOSTheme.fgMuted)
            }
            ProgressView(value: job.progress)
            Text(L10n.jobProgress(done: job.stepList.filter(\.done).count, total: job.stepList.count))
                .font(IOSFont.caption)
                .foregroundStyle(IOSTheme.fgMuted)
            ForEach(job.stepList) { step in
                HStack {
                    Circle().fill(iosCIColor(step.state)).frame(width: 6, height: 6)
                    Text(step.name).font(IOSFont.caption).lineLimit(1)
                    Spacer()
                    Text(iosCILabel(step.state).isEmpty ? (step.status ?? "") : iosCILabel(step.state))
                        .font(IOSFont.caption)
                        .foregroundStyle(IOSTheme.fgMuted)
                }
            }
            if job.active {
                Text(L10n.t("진행 중인 작업은 단계 상태만 보여 줍니다. 실시간 줄 단위 로그는 GitHub에서 확인하세요."))
                    .font(IOSFont.caption)
                    .foregroundStyle(IOSTheme.fgMuted)
            }
            if job.canReadLogs {
                Button(L10n.t("로그 보기")) {
                    Task { await workspace.loadLogs(for: job) }
                }
                .buttonStyle(.bordered)
            }
            if workspace.expandedJob == job.id {
                logPane(job)
            }
        }
        .padding(12)
        .background(IOSTheme.bgElevated, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(IOSTheme.border))
    }

    @ViewBuilder
    private func logPane(_ job: ActionJob) -> some View {
        if workspace.logLoading == job.id {
            ProgressView(L10n.t("로그를 불러오는 중"))
        } else if let error = workspace.logErrors[job.id] {
            Text(error).font(IOSFont.caption).foregroundStyle(IOSTheme.danger)
        } else if let text = workspace.logs[job.id] {
            TextField(L10n.t("로그 검색"), text: $query)
                .textFieldStyle(.roundedBorder)
            let lines = ActionLog.lines(text, matching: query)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                        Text(line)
                            .font(.system(.caption2, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .frame(minHeight: 160, maxHeight: 320)
        }
    }

    private func poll() async {
        await workspace.load()
        while !Task.isCancelled, workspace.shouldPoll {
            try? await Task.sleep(for: ActionPoll.interval)
            await workspace.load()
        }
    }
}

struct PullChecksView: View {
    @Bindable var workspace: PullChecksWorkspace
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let problem = workspace.problem {
                Label(problem, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(IOSTheme.danger)
            }
            if workspace.loading && workspace.runs.isEmpty {
                ProgressView(L10n.t("작업 단계를 불러오는 중"))
            }
            ForEach(workspace.runs, id: \.id) { run in
                Button {
                    workspace.selectedRunID = run.id
                } label: {
                    HStack {
                        Circle().fill(iosCIColor(run.stateForDot)).frame(width: 8, height: 8)
                        VStack(alignment: .leading) {
                            Text(run.display_title ?? run.name ?? "Actions")
                                .font(IOSFont.headline)
                                .foregroundStyle(IOSTheme.fg)
                            Text(run.head_branch ?? "")
                                .font(IOSFont.caption)
                                .foregroundStyle(IOSTheme.fgMuted)
                        }
                        Spacer()
                        if workspace.selectedRunID == run.id {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
            ForEach(workspace.selectedJobs) { job in
                jobCard(job)
            }
        }
        .task { await poll() }
    }

    private func jobCard(_ job: ActionJob) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Circle().fill(iosCIColor(job.state)).frame(width: 8, height: 8)
                Text(job.name).font(IOSFont.headline)
                Spacer()
                Text(iosCILabel(job.state)).font(IOSFont.caption).foregroundStyle(IOSTheme.fgMuted)
            }
            ProgressView(value: job.progress)
            Text(L10n.jobProgress(done: job.stepList.filter(\.done).count, total: job.stepList.count))
                .font(IOSFont.caption).foregroundStyle(IOSTheme.fgMuted)
            ForEach(job.stepList) { step in
                HStack {
                    Circle().fill(iosCIColor(step.state)).frame(width: 6, height: 6)
                    Text(step.name).font(IOSFont.caption)
                    Spacer()
                    Text(iosCILabel(step.state)).font(IOSFont.caption).foregroundStyle(IOSTheme.fgMuted)
                }
            }
            if job.canReadLogs {
                Button(L10n.t("로그 보기")) { Task { await workspace.loadLogs(for: job) } }
                    .buttonStyle(.bordered)
            }
            if workspace.expandedJob == job.id {
                if workspace.logLoading == job.id {
                    ProgressView()
                } else if let error = workspace.logErrors[job.id] {
                    Text(error).foregroundStyle(IOSTheme.danger).font(IOSFont.caption)
                } else if let text = workspace.logs[job.id] {
                    TextField(L10n.t("로그 검색"), text: $query).textFieldStyle(.roundedBorder)
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(Array(ActionLog.lines(text, matching: query).enumerated()), id: \.offset) { _, line in
                                Text(line).font(.system(.caption2, design: .monospaced)).textSelection(.enabled)
                            }
                        }
                    }
                    .frame(maxHeight: 280)
                }
            }
        }
        .padding(12)
        .background(IOSTheme.bgElevated, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(IOSTheme.border))
    }

    private func poll() async {
        await workspace.load()
        while !Task.isCancelled, workspace.shouldPoll {
            try? await Task.sleep(for: ActionPoll.interval)
            await workspace.load()
        }
    }
}

struct DeploymentReviewSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let item: PendingApproval
    @State private var comment = ""
    @State private var working = false
    @State private var problem: String?
    @State private var confirm: Bool?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(item.deployment.environment.name).font(IOSFont.headline)
                    Text(L10n.deploymentReviewBody(
                        repo: item.repo,
                        branch: item.run.head_branch ?? "–",
                        sha: item.run.head_sha,
                        environment: item.deployment.environment.name
                    ))
                    .font(IOSFont.callout)
                    .foregroundStyle(IOSTheme.fgMuted)
                    TextField(L10n.t("선택 코멘트"), text: $comment, axis: .vertical)
                        .lineLimit(2...4)
                }
                if let problem {
                    Section { Text(problem).foregroundStyle(IOSTheme.danger) }
                }
                Section {
                    Button(L10n.t("승인")) { confirm = true }
                        .disabled(working || !item.canApprove)
                    Button(L10n.t("거절"), role: .destructive) { confirm = false }
                        .disabled(working || !item.canApprove)
                }
            }
            .iosThemedScrollBackground()
            .navigationTitle(L10n.t("배포 승인 대기"))
            .iosThemedNavigationBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("취소")) { dismiss() }
                }
            }
            .alert(confirm == true ? L10n.t("승인") : L10n.t("거절"), isPresented: Binding(
                get: { confirm != nil },
                set: { if !$0 { confirm = nil } }
            )) {
                Button(L10n.t("취소"), role: .cancel) { confirm = nil }
                Button(confirm == true ? L10n.t("승인") : L10n.t("거절"), role: confirm == true ? nil : .destructive) {
                    Task { await submit() }
                }
            }
        }
    }

    private func submit() async {
        guard let approve = confirm else { return }
        working = true
        defer { working = false }
        do {
            try await store.reviewPendingApproval(item, approve: approve, comment: comment)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
        confirm = nil
    }
}
