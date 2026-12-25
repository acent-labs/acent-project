import Foundation

#if os(macOS)
import AppKit

@MainActor
package final class DeviceCodeClipboard: NSObject {
    private let board: NSPasteboard
    private let write: (NSPasteboard, NSPasteboardItem) -> Bool
    private var ownChange: Int?

    package init(board: NSPasteboard, write: @escaping (NSPasteboard, NSPasteboardItem) -> Bool = { $0.writeObjects([$1]) }) {
        self.board = board
        self.write = write
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(applicationWillTerminate(_:)),
                                               name: NSApplication.willTerminateNotification, object: nil)
    }

    package func copy(_ prompt: GitHubDeviceFlow.Prompt) -> Bool {
        let item = NSPasteboardItem()
        guard item.setData(Data(), forType: .init("org.nspasteboard.TransientType")),
              item.setData(Data(), forType: .init("org.nspasteboard.ConcealedType")),
              item.setString(prompt.code, forType: .string) else { return false }
        let change = board.prepareForNewContents(with: .currentHostOnly)
        guard write(board, item), board.changeCount == change else { return false }
        ownChange = change
        return true
    }

    @objc private func applicationWillTerminate(_ notification: Notification) {
        clearIfOwned()
    }

    package func clearIfOwned() {
        guard let change = ownChange else { return }
        ownChange = nil
        if board.changeCount == change { board.clearContents() }
    }
}
#elseif os(iOS)
import UIKit

@MainActor
package final class DeviceCodeClipboard: NSObject {
    private let board: UIPasteboard
    private let write: (UIPasteboard, [[String: Any]]) -> Bool
    private var ownChange: Int?

    package init(board: UIPasteboard, write: @escaping (UIPasteboard, [[String: Any]]) -> Bool = { board, items in
        board.setItems(items, options: [.localOnly: true])
        return board.string != nil
    }) {
        self.board = board
        self.write = write
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(applicationWillTerminate(_:)),
                                               name: UIApplication.willTerminateNotification, object: nil)
    }

    package func copy(_ prompt: GitHubDeviceFlow.Prompt) -> Bool {
        let items: [[String: Any]] = [[
            "public.utf8-plain-text": prompt.code,
            "org.nspasteboard.TransientType": Data(),
            "org.nspasteboard.ConcealedType": Data()
        ]]
        guard write(board, items), board.string == prompt.code else { return false }
        ownChange = board.changeCount
        return true
    }

    @objc private func applicationWillTerminate(_ notification: Notification) {
        clearIfOwned()
    }

    package func clearIfOwned() {
        guard let change = ownChange else { return }
        ownChange = nil
        if board.changeCount == change { board.items = [] }
    }
}
#endif
