import ACENTProjectCore
import AppKit
import SwiftUI

/// 사이드바 프로젝트 우클릭 메뉴를 AppKit `NSMenu`로 띄운다.
/// SwiftUI `.contextMenu`는 추적 중에도 항목을 다시 넣고 빼며 `.help`·hover 트랜잭션을 돌려
/// 메인 스레드를 막아 바람개비와 항목 이동 지연을 만든다 (#124).
enum SidebarProjectNSMenu {
    static func make(entries: [ContextMenuEntry], target: AnyObject, action: Selector) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for entry in entries {
            if entry.dividerBefore {
                menu.addItem(.separator())
            }
            let item = NSMenuItem(title: entry.title, action: action, keyEquivalent: "")
            item.target = target
            item.isEnabled = entry.enabled
            item.representedObject = SidebarProjectMenuActionBox(entry.action)
            if let help = entry.help, !help.isEmpty {
                item.toolTip = help
            }
            menu.addItem(item)
        }
        return menu
    }
}

final class SidebarProjectMenuActionBox: NSObject {
    let action: ContextMenuAction
    init(_ action: ContextMenuAction) { self.action = action }
}

/// 행 위에 겹치지 않는 표식만 두고, 오른쪽 클릭은 지역 모니터가 AppKit 메뉴로 연다.
/// 왼쪽 클릭과 드래그 순서 변경은 기존 SwiftUI 행이 그대로 받는다.
struct SidebarProjectMenuOverlay: NSViewRepresentable {
    var entries: [ContextMenuEntry]
    var onSelect: (ContextMenuAction) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onSelect: onSelect) }

    func makeNSView(context: Context) -> MenuCatcherView {
        let view = MenuCatcherView()
        view.coordinator = context.coordinator
        view.entries = entries
        SidebarProjectMenuMonitor.shared.register(view)
        return view
    }

    func updateNSView(_ view: MenuCatcherView, context: Context) {
        context.coordinator.onSelect = onSelect
        view.coordinator = context.coordinator
        view.entries = entries
        SidebarProjectMenuMonitor.shared.register(view)
    }

    static func dismantleNSView(_ view: MenuCatcherView, coordinator: Coordinator) {
        SidebarProjectMenuMonitor.shared.unregister(view)
    }

    final class Coordinator: NSObject {
        var onSelect: (ContextMenuAction) -> Void
        init(onSelect: @escaping (ContextMenuAction) -> Void) { self.onSelect = onSelect }

        @objc func pick(_ sender: NSMenuItem) {
            guard let box = sender.representedObject as? SidebarProjectMenuActionBox else { return }
            onSelect(box.action)
        }
    }

    final class MenuCatcherView: NSView {
        var entries: [ContextMenuEntry] = []
        weak var coordinator: Coordinator?

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        func popUp(with event: NSEvent) {
            guard let coordinator else { return }
            let menu = SidebarProjectNSMenu.make(
                entries: entries, target: coordinator, action: #selector(Coordinator.pick(_:)))
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }
}

@MainActor
final class SidebarProjectMenuMonitor {
    static let shared = SidebarProjectMenuMonitor()
    private var catchers: [ObjectIdentifier: WeakCatcher] = [:]
    private var monitor: Any?

    private struct WeakCatcher {
        weak var view: SidebarProjectMenuOverlay.MenuCatcherView?
    }

    func register(_ view: SidebarProjectMenuOverlay.MenuCatcherView) {
        catchers[ObjectIdentifier(view)] = WeakCatcher(view: view)
        startIfNeeded()
    }

    func unregister(_ view: SidebarProjectMenuOverlay.MenuCatcherView) {
        catchers.removeValue(forKey: ObjectIdentifier(view))
        catchers = catchers.filter { $0.value.view != nil }
        if catchers.isEmpty { stop() }
    }

    private func startIfNeeded() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { [weak self] event in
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
        let controlClick = event.type == .leftMouseDown && event.modifierFlags.contains(.control)
        guard event.type == .rightMouseDown || controlClick else { return event }
        guard let window = event.window else { return event }
        let point = event.locationInWindow
        for entry in catchers.values {
            guard let view = entry.view, view.window === window else { continue }
            let local = view.convert(point, from: nil)
            if view.bounds.contains(local) {
                view.popUp(with: event)
                return nil
            }
        }
        return event
    }
}
