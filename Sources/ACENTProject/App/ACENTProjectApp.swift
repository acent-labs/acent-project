import ACENTProjectCore
import SwiftUI
import AppKit

@main
struct ACENTProjectApp: App {
    @State private var store: AppStore
    #if ACENT_PROJECT_UPDATER
    @StateObject private var updates = ACENTProjectUpdater()
    #endif

    init() {
        #if ACENT_PROJECT_SPARKLE_TEST
        ACENTProjectUpdater.verifyTestBundle()
        #else
        BrandFont.register()
        _ = LanguageStore.shared
        _store = State(initialValue: AppStore())
        // swift run 으로 띄울 때도 일반 앱처럼 Dock·메뉴가 보이게 한다.
        NSApplication.shared.setActivationPolicy(.regular)
        #endif
    }

    var body: some Scene {
        WindowGroup(AppIdentity.name) {
            ContentView()
                .commandPaletteHost()
                .environment(store)
                .modifier(DeskTypography())
                .frame(minWidth: 1100, minHeight: 700)
                #if ACENT_PROJECT_UPDATER
                .environmentObject(updates)
                .onAppear { updates.start() }
                #endif
        }
        .defaultSize(width: 1280, height: 820)
        .commands {
            let _ = LanguageStore.shared.language
            #if ACENT_PROJECT_UPDATER
            CommandGroup(after: .appInfo) {
                Button(L10n.t("업데이트 확인…")) { updates.check() }
                    .disabled(!updates.canCheck)
            }
            #endif
            CommandGroup(after: .toolbar) {
                Button(L10n.t("새로고침")) { Task { await store.refreshAll() } }
                    .keyboardShortcut("r")
                Button(L10n.t("명령 팔레트…")) { store.toggleCommandPalette() }
                    .keyboardShortcut("k")
                Divider()
                Button(L10n.t("현황·팔로업")) { store.section = .dashboard }.keyboardShortcut("1")
                Button(L10n.t("저장소")) { store.section = .repos }.keyboardShortcut("2")
            }
        }

        Settings {
            SettingsView()
                .commandPaletteHost()
                .environment(store)
                .modifier(DeskTypography())
        }
    }
}
