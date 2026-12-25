import ACENTProjectCore
import SwiftUI

@main
struct ACENTProjectiOSApp: App {
    @State private var store = AppStore()
    @State private var language = LanguageStore.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(language)
                .environment(\.locale, language.language.locale)
                .environment(\.appLanguage, language.language)
                .font(IOSFont.body)
                .foregroundStyle(IOSTheme.fg)
                .tint(IOSTheme.interactive)
                .background(IOSTheme.bg)
                .task { await store.connectOnLaunch() }
        }
    }
}
