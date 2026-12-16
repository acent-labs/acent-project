import AppKit

@MainActor
final class DeviceCodeClipboard: NSObject {
    private let board: NSPasteboard
    private let write: (NSPasteboard, NSPasteboardItem) -> Bool
    private var ownChange: Int?

    init(board: NSPasteboard, write: @escaping (NSPasteboard, NSPasteboardItem) -> Bool = { $0.writeObjects([$1]) }) {
        self.board = board
        self.write = write
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(applicationWillTerminate(_:)),
                                               name: NSApplication.willTerminateNotification, object: nil)
    }

    func copy(_ prompt: GitHubDeviceFlow.Prompt) -> Bool {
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

    func clearIfOwned() {
        guard let change = ownChange else { return }
        ownChange = nil
        if board.changeCount == change { board.clearContents() }
    }
}
