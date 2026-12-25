import ACENTProjectCore
import SwiftUI

struct SettingsTab: View {
    @Environment(AppStore.self) private var store
    @Environment(LanguageStore.self) private var language

    var body: some View {
        NavigationStack {
            Form {
                Section(L10n.t("계정")) {
                    HStack(spacing: 12) {
                        AsyncImage(url: store.avatarURL) { image in
                            image.resizable().scaledToFill()
                        } placeholder: {
                            Image(systemName: "person.crop.circle.fill")
                                .resizable()
                                .foregroundStyle(IOSTheme.fgMuted)
                        }
                        .frame(width: 48, height: 48)
                        .clipShape(Circle())
                        VStack(alignment: .leading, spacing: 4) {
                            Text(store.displayName?.isEmpty == false ? store.displayName! : store.login)
                                .font(IOSFont.headline)
                            Text("@\(store.login)").font(IOSFont.caption).foregroundStyle(IOSTheme.fgMuted)
                            if !store.authLabel.isEmpty {
                                Text(store.authLabel).font(IOSFont.caption).foregroundStyle(IOSTheme.fgMuted)
                            }
                        }
                    }
                    if let scopes = store.scopes {
                        LabeledContent(L10n.t("토큰 스코프"), value: scopes.isEmpty ? L10n.t("없음") : scopes.joined(separator: ", "))
                    }
                }
                Section(L10n.t("언어")) {
                    Picker(L10n.t("언어"), selection: Binding(
                        get: { language.preference },
                        set: { language.apply($0) }
                    )) {
                        ForEach(AppLanguagePreference.allCases) { preference in
                            Text(preference.title).tag(preference)
                        }
                    }
                }
                Section {
                    LabeledContent(L10n.appVersion(AppIdentity.name), value: AppVersion.current)
                }
                Section {
                    Button(L10n.t("로그아웃"), role: .destructive) {
                        Task { await store.logout() }
                    }
                }
            }
            .navigationTitle(L10n.t("설정"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { OrganizationSwitcherMenu() }
            }
        }
    }
}
