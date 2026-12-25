import ACENTProjectCore
import AppKit
import SwiftUI

extension View {
    /// 현재 키 창 위에 명령 팔레트를 올린다. 시트·설정 창에서도 같이 쓴다.
    func commandPaletteHost() -> some View {
        modifier(CommandPaletteHost())
    }
}

private struct CommandPaletteHost: ViewModifier {
    @Environment(AppStore.self) private var store
    @State private var window: NSWindow?
    @State private var isKey = false

    func body(content: Content) -> some View {
        content
            .background {
                CommandPaletteWindowReader { next in
                    window = next
                    isKey = next?.isKeyWindow == true
                }
            }
            .overlay {
                if store.commandPalettePresented, window == nil || isKey || window?.isKeyWindow == true {
                    CommandPaletteOverlay()
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { note in
                guard let changed = note.object as? NSWindow else { return }
                if changed == window { isKey = true }
                else if window != nil { isKey = window?.isKeyWindow == true }
            }
            .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
                guard let changed = note.object as? NSWindow, changed == window else { return }
                isKey = false
            }
    }
}

private struct CommandPaletteWindowReader: NSViewRepresentable {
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

struct CommandPaletteOverlay: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    @FocusState private var searchFocused: Bool
    @State private var selectedIndex = 0

    private var results: [CommandPaletteItem] { store.commandPaletteResults }

    var body: some View {
        @Bindable var store = store
        ZStack(alignment: .top) {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture { store.dismissCommandPalette() }
                .accessibilityLabel(L10n.t("명령 팔레트 닫기"))

            palette(query: $store.commandPaletteQuery)
                .padding(.top, 72)
        }
        .onAppear {
            selectedIndex = 0
            focusSearch()
        }
        .onChange(of: store.commandPaletteQuery) { _, _ in
            selectedIndex = 0
        }
        .onChange(of: results.map(\.id)) { _, _ in
            if selectedIndex >= results.count { selectedIndex = max(0, results.count - 1) }
        }
        .onExitCommand { store.dismissCommandPalette() }
        .onKeyPress(.upArrow) {
            moveSelection(-1)
            return .handled
        }
        .onKeyPress(.downArrow) {
            moveSelection(1)
            return .handled
        }
        .onKeyPress(.return) {
            openSelected()
            return .handled
        }
        .accessibilityAddTraits(.isModal)
    }

    private func palette(query: Binding<String>) -> some View {
        VStack(spacing: 0) {
            searchRow(query: query)
            RuleLine()
            resultList
            RuleLine()
            footer
        }
        .frame(width: 580)
        .background(Theme.bgElevated, in: RoundedRectangle(cornerRadius: Radius.lg))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.lg).strokeBorder(Theme.border)
        }
        .acentShadow(.md)
        .onTapGesture {}
    }

    private func searchRow(query: Binding<String>) -> some View {
        HStack(spacing: Space.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: fonts.px(14)))
                .foregroundStyle(Theme.fgMuted)
            TextField(L10n.t("이슈 번호, 제목, 저장소 검색"), text: query)
                .textFieldStyle(.plain)
                .font(fonts.body)
                .foregroundStyle(Theme.fg)
                .focused($searchFocused)
                .onSubmit { openSelected() }
            Text("⌘K")
                .font(.system(size: fonts.px(11), weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.fgMuted)
                .padding(.horizontal, 6)
                .padding(.vertical, 3)
                .background(Theme.bgGrayTint, in: RoundedRectangle(cornerRadius: Radius.sm))
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.md)
    }

    @ViewBuilder
    private var resultList: some View {
        if results.isEmpty {
            VStack(alignment: .leading, spacing: Space.sm) {
                Text(emptyTitle)
                    .font(fonts.callout.weight(.semibold))
                    .foregroundStyle(Theme.fg)
                Text(emptyDetail)
                    .font(fonts.caption)
                    .foregroundStyle(Theme.fgMuted)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.lg)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        if store.commandPaletteQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Text(L10n.t("최근 열린 항목 · 번호나 제목을 입력하면 바로 찾습니다"))
                                .font(fonts.caption)
                                .foregroundStyle(Theme.fgMuted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, Space.md)
                                .padding(.top, Space.sm)
                                .padding(.bottom, Space.xs)
                        }
                        ForEach(Array(results.enumerated()), id: \.element.id) { index, item in
                            CommandPaletteRow(item: item, selected: index == selectedIndex) {
                                store.openCommandPaletteItem(item)
                            }
                            .id(item.id)
                        }
                    }
                    .padding(.horizontal, Space.sm)
                    .padding(.vertical, Space.sm)
                }
                .frame(maxHeight: 360)
                .onChange(of: selectedIndex) { _, index in
                    guard results.indices.contains(index) else { return }
                    proxy.scrollTo(results[index].id, anchor: .center)
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: Space.md) {
            hint("↑↓", L10n.t("이동"))
            hint("↩", L10n.t("열기"))
            hint("esc", L10n.t("닫기"))
            Spacer()
            Text(L10n.t("불러온 이슈·PR·프로젝트 항목"))
                .font(fonts.caption)
                .foregroundStyle(Theme.fgSubtle)
        }
        .padding(.horizontal, Space.lg)
        .padding(.vertical, Space.sm)
    }

    private func hint(_ key: String, _ label: String) -> some View {
        HStack(spacing: 4) {
            Text(key)
                .font(.system(size: fonts.px(11), weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.fgMuted)
            Text(label)
                .font(fonts.caption)
                .foregroundStyle(Theme.fgSubtle)
        }
    }

    private var emptyTitle: String {
        store.commandPaletteQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? L10n.t("아직 불러온 항목이 없습니다")
            : L10n.t("일치하는 항목이 없습니다")
    }

    private var emptyDetail: String {
        store.commandPaletteQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? L10n.t("로그인한 뒤 프로젝트와 이슈를 불러오면 여기에서 번호로 찾을 수 있습니다.")
            : L10n.t("다른 번호나 제목으로 다시 찾아 보세요. 아직 불러오지 않은 항목은 목록에 없습니다.")
    }

    private func moveSelection(_ delta: Int) {
        guard !results.isEmpty else { return }
        selectedIndex = (selectedIndex + delta + results.count) % results.count
    }

    private func openSelected() {
        guard results.indices.contains(selectedIndex) else { return }
        store.openCommandPaletteItem(results[selectedIndex])
    }

    private func focusSearch() {
        searchFocused = true
        DispatchQueue.main.async { searchFocused = true }
    }
}

private struct CommandPaletteRow: View {
    @Environment(\.deskFonts) private var fonts
    let item: CommandPaletteItem
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: Space.md) {
                Text(item.numberLabel)
                    .font(.system(size: fonts.px(13), weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.fg)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Theme.bgBlueTint, in: RoundedRectangle(cornerRadius: Radius.sm))
                    .frame(minWidth: fonts.px(52), alignment: .leading)
                statusIcon
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(fonts.callout.weight(.semibold))
                        .foregroundStyle(Theme.fg)
                        .lineLimit(1)
                    HStack(spacing: Space.sm) {
                        Text(item.kind.label)
                        if !item.repoName.isEmpty {
                            Text(item.repoName)
                        }
                    }
                    .font(fonts.caption)
                    .foregroundStyle(Theme.fgMuted)
                    .lineLimit(1)
                }
                Spacer(minLength: Space.sm)
            }
            .padding(.horizontal, Space.md)
            .padding(.vertical, 8)
            .background {
                RoundedRectangle(cornerRadius: Radius.md)
                    .fill(selected ? Theme.navActive : (hovering ? Theme.hoverFill : .clear))
            }
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: Radius.md).strokeBorder(Theme.interactive.opacity(0.35))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: Radius.md))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityLabel("\(item.numberLabel) \(item.title)")
        .accessibilityValue("\(item.kind.label) \(item.repoName) \(item.isOpen ? L10n.t("열림") : L10n.t("닫힘"))")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch item.kind {
        case .pr:
            Image(systemName: item.state == "MERGED" ? "arrow.triangle.merge" : "arrow.triangle.pull")
                .foregroundStyle(item.isClosed ? Theme.fgMuted : Theme.accent)
                .help(item.state == "MERGED" ? L10n.t("병합됨") : (item.isOpen ? L10n.t("열린 PR") : L10n.t("닫힌 PR")))
        case .issue:
            Image(systemName: item.isOpen ? "smallcircle.filled.circle" : "checkmark.circle")
                .foregroundStyle(item.isOpen ? Theme.success : Theme.fgMuted)
                .help(item.isOpen ? L10n.t("열린 이슈") : L10n.t("닫힌 이슈"))
        case .draft:
            Image(systemName: "note.text")
                .foregroundStyle(Theme.fgMuted)
                .help(L10n.t("메모"))
        case .hidden:
            Image(systemName: "lock")
                .foregroundStyle(Theme.fgMuted)
        }
    }
}
