import ACENTProjectCore
import SwiftUI

struct SignInView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(AppIdentity.name)
                        .font(IOSFont.largeTitle)
                        .foregroundStyle(IOSTheme.fg)
                    Text(L10n.pick(
                        "GitHub 계정으로 로그인하면 프로젝트, 이슈, PR을 이어서 볼 수 있습니다.",
                        "Sign in with GitHub to open projects, issues, and pull requests."
                    ))
                        .font(IOSFont.body)
                        .foregroundStyle(IOSTheme.fgMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if case .missing(let reason) = store.auth, !reason.isEmpty {
                    Label(reason, systemImage: "exclamationmark.triangle")
                        .font(IOSFont.callout)
                        .foregroundStyle(IOSTheme.warning)
                }

                signInCard
            }
            .padding(24)
            .frame(maxWidth: 560, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .background(IOSTheme.bg)
    }

    @ViewBuilder
    private var signInCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch store.signIn {
            case .requesting:
                HStack {
                    ProgressView(L10n.t("인증 코드를 요청하는 중"))
                    Spacer()
                    Button(L10n.t("취소")) { store.cancelGitHubLogin() }
                }
            case .waiting(let prompt):
                waiting(prompt)
            case .verifying:
                ProgressView(L10n.t("GitHub 계정 확인 중"))
                Text(L10n.pick(
                    "GitHub에서 승인을 기다리는 동안 이 화면을 유지하세요.",
                    "Keep this screen open while GitHub confirms the approval."
                ))
                    .font(IOSFont.caption)
                    .foregroundStyle(IOSTheme.fgMuted)
            case .idle, .failed:
                idle
            }
        }
        .padding(20)
        .background(IOSTheme.bgElevated, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(IOSTheme.border))
    }

    private var idle: some View {
        VStack(alignment: .leading, spacing: 12) {
            if store.canRetryConnection {
                Button(L10n.t("다시 연결")) { Task { await store.connect() } }
                    .buttonStyle(.bordered)
            }
            Button {
                store.startGitHubLogin()
            } label: {
                Label(L10n.t("GitHub로 로그인"), systemImage: "person.crop.circle")
                    .font(IOSFont.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(IOSTheme.interactiveFill)
            .disabled(!store.canSignInWithGitHub || store.auth == .checking)

            if !store.canSignInWithGitHub {
                Text(GitHubLoginError.notConfigured.localizedDescription)
                    .font(IOSFont.callout)
                    .foregroundStyle(IOSTheme.fgMuted)
            }
            if case .failed(let reason) = store.signIn {
                Label(reason, systemImage: "exclamationmark.triangle")
                    .font(IOSFont.callout)
                    .foregroundStyle(IOSTheme.warning)
            }
        }
    }

    private func waiting(_ prompt: GitHubDeviceFlow.Prompt) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L10n.deviceCodePrompt(AppIdentity.githubAppName))
                .font(IOSFont.body)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 8) {
                Text(prompt.code)
                    .font(.system(size: 32, weight: .semibold, design: .monospaced))
                    .tracking(3)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity)
                HStack {
                    Text(L10n.t("만료"))
                    Text(prompt.expires, style: .time)
                }
                .font(IOSFont.caption)
                .foregroundStyle(IOSTheme.fgMuted)
            }
            .padding(16)
            .background(IOSTheme.bgGrayTint, in: RoundedRectangle(cornerRadius: 12))

            VStack(spacing: 10) {
                Button {
                    store.copyDeviceCode(prompt)
                } label: {
                    Label(L10n.t("복사"), systemImage: "doc.on.doc")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)

                Button {
                    store.openGitHubVerification(for: prompt) { openURL($0) }
                } label: {
                    Label(L10n.t("GitHub에서 코드 입력"), systemImage: "arrow.up.right.square")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(IOSTheme.interactiveFill)
            }

            if let copied = store.deviceCodeCopied {
                Label(
                    copied ? L10n.t("코드를 복사했습니다.") : L10n.t("자동 복사에 실패했습니다. 위 코드를 직접 복사해 주세요."),
                    systemImage: copied ? "checkmark.circle" : "exclamationmark.triangle"
                )
                .font(IOSFont.callout)
                .foregroundStyle(copied ? IOSTheme.success : IOSTheme.warning)
            }

            Text(GitHubDeviceFlow.verificationURL.absoluteString)
                .font(IOSFont.caption)
                .foregroundStyle(IOSTheme.fgMuted)
                .textSelection(.enabled)

            HStack {
                ProgressView()
                Text(L10n.pick("GitHub 승인을 확인하는 중", "Waiting for GitHub approval"))
                    .font(IOSFont.caption)
                    .foregroundStyle(IOSTheme.fgMuted)
                Spacer()
                Button(L10n.t("취소")) { store.cancelGitHubLogin() }
            }
        }
    }
}
