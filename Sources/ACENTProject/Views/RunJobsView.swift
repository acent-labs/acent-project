import ACENTProjectCore
import SwiftUI

struct RunJobsView: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    let jobs: [ActionJob]
    let loading: Bool
    let problem: String?
    let logs: [Int: String]
    let logErrors: [Int: String]
    let logLoading: Int?
    @Binding var expandedJob: Int?
    let openLogs: (ActionJob) -> Void
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Space.md) {
            if let problem {
                Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.danger)
                    .font(fonts.callout)
            }
            if loading && jobs.isEmpty {
                ProgressView(L10n.t("작업 단계를 불러오는 중")).controlSize(.small)
            } else if jobs.isEmpty {
                Text(L10n.t("작업 단계가 없습니다")).foregroundStyle(Theme.fgMuted)
            } else {
                ForEach(jobs) { job in
                    jobCard(job)
                }
            }
        }
    }

    private func jobCard(_ job: ActionJob) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            HStack(spacing: Space.sm) {
                Dot(color: ciColor(job.state))
                Text(job.name).font(fonts.headline).lineLimit(1)
                Spacer()
                Text(ciLabel(job.state).isEmpty ? (job.status ?? "") : ciLabel(job.state))
                    .font(fonts.caption).foregroundStyle(Theme.fgMuted)
            }
            ProgressView(value: job.progress)
                .progressViewStyle(.linear)
            Text(L10n.jobProgress(done: job.stepList.filter(\.done).count, total: job.stepList.count))
                .font(fonts.caption).foregroundStyle(Theme.fgMuted)
            ForEach(job.stepList) { step in
                HStack(spacing: Space.sm) {
                    Dot(color: ciColor(step.state))
                    Text(step.name).lineLimit(1)
                    Spacer()
                    Text(ciLabel(step.state).isEmpty ? (step.status ?? "") : ciLabel(step.state))
                        .foregroundStyle(Theme.fgMuted)
                }
                .font(fonts.caption)
            }
            HStack(spacing: Space.sm) {
                if job.active {
                    Text(L10n.t("진행 중인 작업은 단계 상태만 보여 줍니다. 실시간 줄 단위 로그는 GitHub에서 확인하세요."))
                        .font(fonts.caption).foregroundStyle(Theme.fgMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if job.canReadLogs {
                    Button(L10n.t("로그 보기")) { openLogs(job) }
                        .buttonStyle(ACENTButtonStyle(.ghost, size: .sm))
                }
                if let url = job.html_url.flatMap(URL.init(string:)) {
                    Button(L10n.t("GitHub에서 실시간 로그 열기")) { store.open(url) }
                        .buttonStyle(ACENTButtonStyle(.ghost, size: .sm))
                }
            }
            if expandedJob == job.id {
                logPane(job)
            }
        }
        .acentCard(.border, padding: EdgeInsets(top: Space.md, leading: Space.lg, bottom: Space.md, trailing: Space.lg))
    }

    @ViewBuilder
    private func logPane(_ job: ActionJob) -> some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            TextField(L10n.t("로그 검색"), text: $query).acentField()
            if logLoading == job.id {
                ProgressView(L10n.t("로그를 불러오는 중")).controlSize(.small)
            } else if let error = logErrors[job.id] {
                Text(error).foregroundStyle(Theme.danger).font(fonts.caption)
            } else if let text = logs[job.id] {
                let lines = ActionLog.lines(text, matching: query)
                if lines.isEmpty {
                    Text(L10n.t("일치하는 로그가 없습니다")).foregroundStyle(Theme.fgMuted).font(fonts.caption)
                } else {
                    ScrollView {
                        Text(verbatim: lines.joined(separator: "\n"))
                            .font(.system(size: fonts.points - 1, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: 160, maxHeight: 280)
                }
            }
        }
    }
}

struct PullChecksPane: View {
    @Environment(\.deskFonts) private var fonts
    @Bindable var checks: PullChecksWorkspace

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.md) {
                if checks.runs.count > 1 {
                    Picker(L10n.t("워크플로"), selection: $checks.selectedRunID) {
                        ForEach(checks.runs) { run in
                            Text("\(run.name ?? L10n.t("워크플로")) #\(run.run_number)").tag(Optional(run.id))
                        }
                    }
                    .pickerStyle(.menu)
                }
                RunJobsView(
                    jobs: checks.selectedJobs,
                    loading: checks.loading,
                    problem: checks.problem,
                    logs: checks.logs,
                    logErrors: checks.logErrors,
                    logLoading: checks.logLoading,
                    expandedJob: $checks.expandedJob,
                    openLogs: { job in Task { await checks.loadLogs(for: job) } }
                )
            }
            .padding(Space.xxl)
        }
        .task {
            await poll()
        }
    }

    private func poll() async {
        await checks.load()
        while !Task.isCancelled && checks.shouldPoll {
            do { try await Task.sleep(for: ActionPoll.interval) } catch { return }
            guard !Task.isCancelled else { return }
            await checks.load()
        }
    }
}
