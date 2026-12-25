import ACENTProjectCore
import SwiftUI

struct DeploymentApprovalRow: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    let item: PendingApproval
    @State private var reviewing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark.shield").foregroundStyle(Theme.warning)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.deployment.environment.name).font(fonts.headline)
                    Text("\(item.repo) · \(item.run.head_branch ?? "–") · \(String(item.run.head_sha.prefix(8)))")
                        .font(fonts.caption).foregroundStyle(Theme.fgMuted).lineLimit(1)
                }
                Spacer()
                if item.canApprove {
                    Button(L10n.t("배포 검토")) { reviewing = true }
                        .buttonStyle(ACENTButtonStyle(.accent, size: .sm))
                } else {
                    Button(L10n.t("GitHub에서 열기")) { store.open(item.githubURL) }
                        .buttonStyle(ACENTButtonStyle(.ghost, size: .sm))
                }
            }
            if !item.canApprove {
                Text(L10n.t("이 배포 환경을 승인하거나 거절할 권한이 없습니다."))
                    .font(fonts.caption).foregroundStyle(Theme.fgMuted)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .sheet(isPresented: $reviewing) {
            DeploymentReviewSheet(item: item)
                .environment(store)
        }
    }
}

struct DeploymentReviewSheet: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(\.dismiss) private var dismiss
    @Environment(AppStore.self) private var store
    let item: PendingApproval
    @State private var comment = ""
    @State private var working = false
    @State private var problem: String?
    @State private var confirm: Bool?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.t("배포 승인 대기")).font(fonts.title)
            Text(item.deployment.environment.name).font(fonts.headline)
            Text(L10n.deploymentReviewBody(
                repo: item.repo,
                branch: item.run.head_branch ?? "–",
                sha: item.run.head_sha,
                environment: item.deployment.environment.name))
                .font(fonts.callout).foregroundStyle(Theme.fgMuted)
                .fixedSize(horizontal: false, vertical: true)
            TextField(L10n.t("선택 코멘트"), text: $comment, axis: .vertical)
                .lineLimit(2...4).acentField()
            if let problem {
                Text(problem).foregroundStyle(Theme.danger).font(fonts.callout)
                Button(L10n.t("GitHub에서 열기")) { store.open(item.githubURL) }
                    .buttonStyle(ACENTLinkButtonStyle())
            }
            HStack {
                if working { ProgressView().controlSize(.small) }
                Spacer()
                Button(L10n.t("취소")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(L10n.t("거절")) { confirm = false }
                    .buttonStyle(ACENTButtonStyle(.danger, size: .sm))
                    .disabled(working || !item.canApprove)
                Button(L10n.t("승인")) { confirm = true }
                    .buttonStyle(ACENTButtonStyle(.accent, size: .sm))
                    .disabled(working || !item.canApprove)
            }
        }
        .padding(22).frame(width: 460)
        .alert(item: Binding(
            get: { confirm.map { ReviewChoice(approve: $0) } },
            set: { confirm = $0?.approve }
        )) { choice in
            Alert(
                title: Text(choice.approve ? L10n.t("이 배포를 승인할까요?") : L10n.t("이 배포를 거절할까요?")),
                message: Text(item.deployment.environment.name),
                primaryButton: .default(Text(choice.approve ? L10n.t("승인") : L10n.t("거절"))) {
                    Task { await submit(choice.approve) }
                },
                secondaryButton: .cancel(Text(L10n.t("취소"))))
        }
    }

    private func submit(_ approve: Bool) async {
        working = true
        problem = nil
        defer { working = false }
        do {
            try await store.reviewPendingApproval(item, approve: approve, comment: comment)
            dismiss()
        } catch {
            problem = error.localizedDescription
        }
    }
}

private struct ReviewChoice: Identifiable {
    let approve: Bool
    var id: Bool { approve }
}
