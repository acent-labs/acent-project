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
                .task {
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("-ACENTIssueDetailPreview") {
                        LanguageStore.shared.pin(.korean)
                        store.applyIssueDetailPreview()
                        return
                    }
                    if ProcessInfo.processInfo.arguments.contains("-ACENTProjectIssueDetailPreview") {
                        LanguageStore.shared.pin(.korean)
                        store.applyProjectIssueDetailPreview()
                        return
                    }
                    if ProcessInfo.processInfo.arguments.contains("-ACENTStatusBoardPreview") {
                        LanguageStore.shared.pin(.korean)
                        store.applyStatusBoardPreview()
                        if ProcessInfo.processInfo.arguments.contains("-ACENTStatusBoardPreviewIssues") {
                            store.section = .issues
                        }
                        return
                    }
                    #endif
                    await store.connectOnLaunch()
                }
        }
    }
}
