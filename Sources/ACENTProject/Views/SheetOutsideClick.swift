import ACENTProjectCore
import AppKit
import SwiftUI

extension View {
    /// macOS 시트는 부모 창 클릭을 기본적으로 무시한다. 부모 콘텐츠를 누르면 시트를 닫는다.
    /// `enabled`가 false이면 닫지 않고, 기존 Esc·닫기 버튼은 그대로 둔다.
    func dismissSheetOnOutsideClick(enabled: Bool = true) -> some View {
        modifier(SheetOutsideClickDismiss(enabled: enabled))
    }
}

private struct SheetOutsideClickDismiss: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    let enabled: Bool
    @State private var token = UUID()

    func body(content: Content) -> some View {
        content.background {
            SheetWindowReader { window in
                SheetOutsideClickMonitor.shared.register(
                    token: token,
                    window: window,
                    canDismiss: { enabled },
                    dismiss: { dismiss() }
                )
            }
        }
        .onDisappear {
            SheetOutsideClickMonitor.shared.unregister(token: token)
        }
        .onChange(of: enabled) { _, newValue in
            SheetOutsideClickMonitor.shared.update(token: token, canDismiss: { newValue })
        }
    }
}

private struct SheetWindowReader: NSViewRepresentable {
    var onWindow: (NSWindow?) -> Void

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.onWindow = onWindow
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) {
        view.onWindow = onWindow
        onWindow(view.window)
    }

    final class ReaderView: NSView {
        var onWindow: ((NSWindow?) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            onWindow?(window)
        }
    }
}

/// 앱 전역에서 시트 바깥 클릭을 한 모니터로 처리한다.
@MainActor
final class SheetOutsideClickMonitor {
    static let shared = SheetOutsideClickMonitor()

    private struct Entry {
        weak var window: NSWindow?
        var canDismiss: () -> Bool
        var dismiss: () -> Void
    }

    private var entries: [UUID: Entry] = [:]
    private var monitor: Any?

    func register(token: UUID, window: NSWindow?, canDismiss: @escaping () -> Bool, dismiss: @escaping () -> Void) {
        entries[token] = Entry(window: window, canDismiss: canDismiss, dismiss: dismiss)
        startIfNeeded()
    }

    func update(token: UUID, canDismiss: @escaping () -> Bool) {
        guard var entry = entries[token] else { return }
        entry.canDismiss = canDismiss
        entries[token] = entry
    }

    func unregister(token: UUID) {
        entries.removeValue(forKey: token)
        if entries.isEmpty { stop() }
    }

    private func startIfNeeded() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            self?.handle(event) ?? event
        }
    }

    private func stop() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    private func handle(_ event: NSEvent) -> NSEvent? {
        guard let clicked = event.window else { return event }
        guard let sheet = clicked.attachedSheet else { return event }
        let nested = sheet.attachedSheet != nil
        let modal = NSApp.modalWindow != nil
        let child = sheet.childWindows?.contains(where: \.isVisible) == true
        let inContent = clicked.contentLayoutRect.contains(event.locationInWindow)
        guard SheetOutsideClickHit.isOutsideClick(
            clickedParent: true,
            clickInParentContent: inContent,
            sheetHasNestedSheet: nested,
            modalPresented: modal,
            sheetHasVisibleChildWindow: child
        ) else { return event }

        guard let entry = entries.values.first(where: { $0.window === sheet }) else { return event }
        if entry.canDismiss() {
            entry.dismiss()
        } else {
            NSSound.beep()
        }
        return nil
    }
}
