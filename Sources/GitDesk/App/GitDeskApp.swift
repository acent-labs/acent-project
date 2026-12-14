import SwiftUI
import AppKit

@main
struct GitDeskApp: App {
    @State private var store = AppStore()

    init() {
        // swift run 으로 띄울 때도 일반 앱처럼 Dock·메뉴가 보이게 한다.
        NSApplication.shared.setActivationPolicy(.regular)
    }

    var body: some Scene {
        WindowGroup("Git Desk") {
            ContentView()
                .environment(store)
                .frame(minWidth: 1100, minHeight: 700)
        }
        .defaultSize(width: 1280, height: 820)
        .commands {
            CommandGroup(after: .toolbar) {
                Button("새로고침") { Task { await store.refreshAll() } }
                    .keyboardShortcut("r")
                Divider()
                Button("현황·팔로업") { store.section = .dashboard }.keyboardShortcut("1")
                Button("저장소") { store.section = .repos }.keyboardShortcut("2")
            }
        }

        Settings {
            SettingsView().environment(store)
        }
    }
}
