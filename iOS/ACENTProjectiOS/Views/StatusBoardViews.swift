import ACENTProjectCore
import SwiftUI

struct StatusBoardCard: Identifiable {
    let id: String
    let kind: String
    let number: String
    let title: String
    let subtitle: String
}

struct StatusBoardColumn: Identifiable {
    let id: String
    let name: String
    let cards: [StatusBoardCard]
    var complete: Bool = true
    var count: Int { cards.count }
    var countLabel: String { IssueBoardLoad.countLabel(count, complete: complete) }
}

struct StatusKanbanBoard: View {
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    let columns: [StatusBoardColumn]
    var warning: String? = nil
    var canLoadMore = false
    var loadingMore = false
    var onLoadMore: (() -> Void)? = nil
    let onOpen: (StatusBoardCard) -> Void
    @State private var focusedColumnID = ""

    private var isCompact: Bool { horizontalSizeClass != .regular }

    var body: some View {
        VStack(spacing: 0) {
            if let warning, !warning.isEmpty {
                Text(warning)
                    .font(IOSFont.caption)
                    .foregroundStyle(IOSTheme.warning)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12)
                    .padding(.top, 4)
            }
            overview
            if isCompact {
                compactPager
            } else {
                regularBoard
            }
        }
        .onAppear { syncFocus() }
        .onChange(of: columns.map(\.id)) { _, _ in syncFocus() }
    }

    private var overview: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(columns) { column in
                    Button {
                        focusedColumnID = column.id
                    } label: {
                        Text("\(column.name) \(column.countLabel)")
                            .font(IOSFont.caption.weight(.semibold))
                            .foregroundStyle(focusedColumnID == column.id ? IOSTheme.interactive : IOSTheme.fg)
                            .padding(.horizontal, 8)
                            .frame(minHeight: 36)
                            .background(focusedColumnID == column.id ? IOSTheme.bgBlueTint : IOSTheme.bgGrayTint, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(column.name), \(column.countLabel)")
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 4)
        }
        .frame(height: 44)
    }

    private var compactPager: some View {
        TabView(selection: $focusedColumnID) {
            ForEach(columns) { column in
                columnView(column)
                    .tag(column.id)
            }
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
    }

    private var regularBoard: some View {
        GeometryReader { proxy in
            let width = columnWidth(available: proxy.size.width)
            ScrollViewReader { reader in
                ScrollView(.horizontal, showsIndicators: true) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(columns) { column in
                            columnView(column)
                                .frame(width: width)
                                .id(column.id)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                }
                .onChange(of: focusedColumnID) { _, id in
                    withAnimation { reader.scrollTo(id, anchor: .leading) }
                }
            }
        }
    }

    private func columnView(_ column: StatusBoardColumn) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(column.name)
                    .font(IOSFont.callout.weight(.semibold))
                    .foregroundStyle(IOSTheme.fg)
                Spacer()
                Text(column.countLabel)
                    .font(IOSFont.caption.weight(.semibold))
                    .foregroundStyle(IOSTheme.fgMuted)
            }
            .padding(.horizontal, 4)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if column.cards.isEmpty {
                        Text(L10n.t("이 상태에 항목이 없습니다"))
                            .font(IOSFont.caption)
                            .foregroundStyle(IOSTheme.fgMuted)
                            .padding(.vertical, 8)
                    }
                    ForEach(column.cards) { card in
                        Button {
                            onOpen(card)
                        } label: {
                            compactCard(card)
                        }
                        .buttonStyle(.plain)
                    }
                    if canLoadMore {
                        Button {
                            onLoadMore?()
                        } label: {
                            if loadingMore {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                            } else {
                                Text(L10n.t("더 보기"))
                                    .font(IOSFont.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(loadingMore)
                        .padding(.vertical, 8)
                        .onAppear { onLoadMore?() }
                    }
                }
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(IOSTheme.bgGrayTint, in: RoundedRectangle(cornerRadius: 12))
    }

    private func compactCard(_ card: StatusBoardCard) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(card.kind)
                    .font(IOSFont.caption.weight(.semibold))
                    .foregroundStyle(IOSTheme.fgMuted)
                if !card.number.isEmpty {
                    Text(card.number)
                        .font(IOSFont.caption.weight(.semibold))
                        .foregroundStyle(IOSTheme.fg)
                }
                Spacer(minLength: 0)
            }
            Text(card.title)
                .font(IOSFont.callout)
                .foregroundStyle(IOSTheme.fg)
                .multilineTextAlignment(.leading)
                .lineLimit(3)
            if !card.subtitle.isEmpty {
                Text(card.subtitle)
                    .font(IOSFont.caption)
                    .foregroundStyle(IOSTheme.fgMuted)
                    .lineLimit(1)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(IOSTheme.bgElevated, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(IOSTheme.border))
    }

    private func columnWidth(available: CGFloat) -> CGFloat {
        let visible = min(max(columns.count, 1), available >= 1100 ? 5 : available >= 800 ? 4 : 3)
        let spacing: CGFloat = 12
        let inset: CGFloat = 24
        return max(220, (available - inset - spacing * CGFloat(visible - 1)) / CGFloat(visible))
    }

    private func syncFocus() {
        if focusedColumnID.isEmpty || !columns.contains(where: { $0.id == focusedColumnID }) {
            focusedColumnID = columns.first?.id ?? ""
        }
    }
}

extension StatusBoardCard {
    static func project(_ item: PItem) -> StatusBoardCard {
        StatusBoardCard(
            id: item.id,
            kind: item.work.kind.label,
            number: item.work.numberLabel,
            title: item.work.title,
            subtitle: item.work.repo ?? ""
        )
    }

    static func issue(_ issue: DeskIssue) -> StatusBoardCard {
        StatusBoardCard(
            id: issue.id,
            kind: L10n.t("이슈"),
            number: "#\(issue.number)",
            title: issue.title,
            subtitle: issue.repo
        )
    }
}
