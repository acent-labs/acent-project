import ACENTProjectCore
import SwiftUI

struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(LanguageStore.self) private var language

    var body: some View {
        let _ = language.language
        Group {
            switch store.auth {
            case .checking:
                ProgressView(L10n.pick("연결 확인 중", "Checking connection"))
                    .font(IOSFont.body)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(IOSTheme.bg)
            case .missing:
                SignInView()
            case .disconnected(let reason):
                VStack(spacing: 0) {
                    ConnectionBanner(message: reason)
                    if store.login.isEmpty {
                        SignInView()
                    } else {
                        MainShellView()
                    }
                }
            case .ready:
                MainShellView()
            }
        }
        .background(IOSTheme.bg)
    }
}

struct ConnectionBanner: View {
    @Environment(AppStore.self) private var store
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "wifi.exclamationmark")
            Text(message)
                .font(IOSFont.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button(L10n.t("다시 연결")) { Task { await store.connect() } }
                .font(IOSFont.callout.weight(.semibold))
        }
        .padding(12)
        .background(IOSTheme.bgGrayTint)
    }
}
