import ACENTProjectCore
import AppKit
import SwiftUI

/// 사이드바 토글을 창 제목 표시줄에 고정한다. SwiftUI 툴바 `.navigation`은
/// 사이드바가 펼쳐지면 상세 열 왼쪽으로 옮겨 가므로 쓰지 않는다.
struct SidebarToggleChrome: NSViewRepresentable {
    var visibility: SidebarVisibility
    var action: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let view = AnchorView()
        view.isHidden = true
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.action = action
        context.coordinator.visibility = visibility
        DispatchQueue.main.async {
            context.coordinator.attach(to: view.window)
        }
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.detach()
    }

    /// 창을 찾기만 하고, 사이드바 크기 조절이나 다른 클릭을 가로채지 않는다.
    private final class AnchorView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    @MainActor
    final class Coordinator {
        var visibility: SidebarVisibility = .expanded
        var action: () -> Void = {}
        private weak var window: NSWindow?
        private var hosting: NSHostingView<AnyView>?
        private var observers: [NSObjectProtocol] = []

        func attach(to window: NSWindow?) {
            guard let window else { return }
            if self.window !== window {
                detach()
                self.window = window
                observe(window)
            }
            render()
            layout()
        }

        func detach() {
            observers.forEach { NotificationCenter.default.removeObserver($0) }
            observers.removeAll()
            hosting?.removeFromSuperview()
            hosting = nil
            window = nil
        }

        private func observe(_ window: NSWindow) {
            let center = NotificationCenter.default
            let names: [Notification.Name] = [
                NSWindow.didResizeNotification,
                NSWindow.didEnterFullScreenNotification,
                NSWindow.didExitFullScreenNotification,
                NSWindow.didBecomeKeyNotification,
                NSWindow.didChangeScreenNotification
            ]
            observers = names.map { name in
                center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    Task { @MainActor in
                        self?.layout()
                    }
                }
            }
        }

        private func render() {
            let root = AnyView(
                SidebarToggleButton(visibility: visibility, action: { [weak self] in
                    self?.action()
                })
                .modifier(DeskTypography())
                .keyboardShortcut("s", modifiers: [.command, .control])
            )
            if let hosting {
                hosting.rootView = root
            } else {
                let view = NSHostingView(rootView: root)
                view.translatesAutoresizingMaskIntoConstraints = true
                hosting = view
            }
        }

        private func layout() {
            guard let window, let hosting else { return }
            guard let container = window.standardWindowButton(.closeButton)?.superview
                    ?? window.contentView?.superview else { return }

            if hosting.superview !== container {
                hosting.removeFromSuperview()
                container.addSubview(hosting, positioned: .above, relativeTo: nil)
            }

            hosting.frame = frame(in: container, window: window)
        }

        private func frame(in container: NSView, window: NSWindow) -> NSRect {
            let size = SidebarToggleChromeLayout.buttonSize
            let lightsVisible = trafficLightsVisible(in: window)
            let zoom = window.standardWindowButton(.zoomButton)
            let trafficMaxX = zoom.flatMap { button -> CGFloat? in
                guard lightsVisible else { return nil }
                let rect = button.convert(button.bounds, to: container)
                return rect.maxX
            }
            let x = SidebarToggleChromeLayout.leadingX(
                trafficLightMaxX: trafficMaxX,
                trafficLightsVisible: lightsVisible
            )

            let y: CGFloat
            if lightsVisible, let zoom {
                let rect = zoom.convert(zoom.bounds, to: container)
                y = rect.midY - size / 2
            } else if container.isFlipped {
                y = SidebarToggleChromeLayout.fullscreenTop
            } else {
                y = container.bounds.height - SidebarToggleChromeLayout.fullscreenTop - size
            }
            return NSRect(x: x, y: y, width: size, height: size)
        }

        private func trafficLightsVisible(in window: NSWindow) -> Bool {
            if window.styleMask.contains(.fullScreen) { return false }
            guard let close = window.standardWindowButton(.closeButton) else { return false }
            return !close.isHidden && close.alphaValue > 0 && close.frame.width > 0
        }
    }
}

/// 창 위쪽 사이드바 접기·펼치기. 아이콘만 보이고 테두리는 없다.
struct SidebarToggleButton: View {
    let visibility: SidebarVisibility
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(visibility.toggleTitle, systemImage: visibility.toggleSymbolName)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(ACENTIconButtonStyle(bordered: false))
        .help(visibility.toggleHelp)
        .accessibilityLabel(visibility.toggleAccessibilityLabel)
    }
}
