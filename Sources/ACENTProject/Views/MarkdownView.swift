import SwiftUI

struct MarkdownBlocks: View {
    let blocks: [MarkdownBlock]
    var spacing: CGFloat = Space.md

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(blocks.indices, id: \.self) { index in
                MarkdownBlockView(block: blocks[index])
            }
        }
    }
}

private struct MarkdownBlockView: View {
    @Environment(\.deskFonts) private var fonts
    let block: MarkdownBlock

    var body: some View {
        switch block {
        case .paragraph(let text):
            MarkdownLine(text: text)
        case .heading(let level, let text):
            MarkdownLine(text: text, size: level == 1 ? 20 : level == 2 ? 18 : level <= 4 ? 16 : 14, weight: .semibold)
                .foregroundStyle(level == 6 ? HierarchicalShapeStyle.secondary : .primary)
                .padding(.top, level <= 2 ? Space.xs : 0)
        case .list(let ordered, let items):
            MarkdownListView(ordered: ordered, items: items)
        case .quote(let blocks):
            MarkdownBlocks(blocks: blocks)
                .foregroundStyle(Theme.fgMuted)
                .padding(.leading, Space.md + 3)
                .overlay(alignment: .leading) { Rectangle().fill(Theme.border).frame(width: 3) }
        case .code(_, let text):
            ScrollView(.horizontal) {
                Text(verbatim: text)
                    .font(.system(size: fonts.px(14), design: .monospaced))
                    .lineSpacing(BrandFont.lineSpacing(size: fonts.px(14), lineHeight: 1.45))
                    .fixedSize()
                    .padding(Space.md)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.bgGrayTint, in: RoundedRectangle(cornerRadius: Radius.md))
        case .table(let table):
            MarkdownTableView(table: table)
        case .rule:
            RuleLine()
        case .details(let summary, let open, let blocks):
            MarkdownDetails(summary: summary, blocks: blocks, expanded: open)
        }
    }
}

private struct MarkdownDetails: View {
    @Environment(\.deskFonts) private var fonts
    let summary: AttributedString
    let blocks: [MarkdownBlock]
    @State var expanded: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.sm) {
            Button {
                withAnimation(Motion.fast) { expanded.toggle() }
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                    Image(systemName: "chevron.right")
                        .font(fonts.font(12, .semibold))
                        .foregroundStyle(Theme.fgMuted)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                        .frame(width: fonts.px(12))
                        .accessibilityHidden(true)
                    MarkdownLine(text: summary.characters.isEmpty ? AttributedString("Details") : summary, weight: .semibold)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .textSelection(.disabled)
            if expanded {
                MarkdownBlocks(blocks: blocks).padding(.leading, Space.lg)
            }
        }
    }
}

struct MarkdownLine: View {
    @Environment(\.deskFonts) private var fonts
    let text: AttributedString
    var size: CGFloat = 16
    var weight: DeskWeight = .regular

    var body: some View {
        styled
            .font(fonts.font(size, weight))
            .lineSpacing(BrandFont.lineSpacing(size: fonts.px(size), lineHeight: 1.5))
            .fixedSize(horizontal: false, vertical: true)
    }

    private var styled: Text {
        var result = Text(verbatim: "")
        var pending = AttributedString()
        for run in text.runs {
            var piece = AttributedString(text[run.range])
            let intent = run.inlinePresentationIntent ?? []
            if intent.contains(.code) {
                let bold = weight == .semibold || intent.contains(.stronglyEmphasized)
                piece.swiftUI.font = .system(size: fonts.px(size * 0.875), weight: bold ? .semibold : .regular, design: .monospaced)
                piece.swiftUI.backgroundColor = Theme.bgGrayTint
            }
            if run.imageURL != nil {
                result = result + Text(pending) + Text(Image(systemName: "photo")).foregroundStyle(Theme.interactive) + Text(verbatim: " ")
                pending = piece
            } else {
                pending.append(piece)
            }
        }
        return result + Text(pending)
    }
}

private struct MarkdownListView: View {
    @Environment(\.deskFonts) private var fonts
    let ordered: Bool
    let items: [MarkdownListItem]

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            ForEach(items.indices, id: \.self) { index in
                HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                    marker(items[index], position: index + 1)
                        .frame(minWidth: fonts.px(ordered ? 20 : 12), alignment: .trailing)
                    MarkdownBlocks(blocks: items[index].blocks, spacing: Space.xs)
                }
            }
        }
    }

    @ViewBuilder
    private func marker(_ item: MarkdownListItem, position: Int) -> some View {
        if let checked = item.checked {
            Image(systemName: checked ? "checkmark.square.fill" : "square")
                .font(fonts.body)
                .foregroundStyle(checked ? Theme.interactive : Theme.fgMuted)
        } else if ordered {
            Text(verbatim: "\(item.number ?? position).").font(fonts.body).monospacedDigit()
        } else {
            Text(verbatim: "•").font(fonts.body)
        }
    }
}

private struct MarkdownTableView: View {
    @Environment(\.deskFonts) private var fonts
    let table: MarkdownTable

    var body: some View {
        let cells = [table.header] + table.rows
        MarkdownTableLayout(columns: table.header.count, floor: fonts.px(72)) {
            ForEach(cells.indices, id: \.self) { row in
                ForEach(cells[row].indices, id: \.self) { column in
                    cell(cells[row][column], column: column, header: row == 0)
                }
            }
        }
        .overlay(Rectangle().strokeBorder(Theme.border))
    }

    private func cell(_ text: AttributedString, column: Int, header: Bool) -> some View {
        let alignment = table.alignments.indices.contains(column) ? table.alignments[column] : .leading
        return MarkdownLine(text: text, size: 14, weight: header ? .semibold : .regular)
            .multilineTextAlignment(alignment == .center ? .center : alignment == .trailing ? .trailing : .leading)
            .padding(.horizontal, Space.sm)
            .padding(.vertical, Space.xs + 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: alignment == .center ? .top : alignment == .trailing ? .topTrailing : .topLeading)
            .background(header ? Theme.bgGrayTint : Color.clear)
            .border(Theme.divider, width: 0.5)
    }
}

struct MarkdownTableLayout: Layout {
    let columns: Int
    let floor: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let (widths, heights) = measure(proposal.width, subviews)
        return CGSize(width: widths.reduce(0, +), height: heights.reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard columns > 0 else { return }
        let (widths, heights) = measure(bounds.width, subviews)
        for (index, subview) in subviews.enumerated() {
            let row = index / columns, column = index % columns
            let origin = CGPoint(x: bounds.minX + widths[..<column].reduce(0, +), y: bounds.minY + heights[..<row].reduce(0, +))
            subview.place(at: origin, anchor: .topLeading, proposal: ProposedViewSize(width: widths[column], height: heights[row]))
        }
    }

    func columnWidths(ideal: [CGFloat], available: CGFloat?) -> [CGFloat] {
        let total = ideal.reduce(0, +)
        guard let available, total > available else { return ideal }
        let minimum = ideal.map { min($0, floor) }
        let base = minimum.reduce(0, +)
        if base >= available { return minimum.map { $0 * available / base } }
        return zip(ideal, minimum).map { $1 + (available - base) * ($0 - $1) / (total - base) }
    }

    private func measure(_ available: CGFloat?, _ subviews: Subviews) -> ([CGFloat], [CGFloat]) {
        guard columns > 0 else { return ([], []) }
        var ideal = Array(repeating: CGFloat(0), count: columns)
        for (index, subview) in subviews.enumerated() {
            ideal[index % columns] = max(ideal[index % columns], subview.sizeThatFits(.unspecified).width)
        }
        let widths = columnWidths(ideal: ideal, available: available)
        var heights = Array(repeating: CGFloat(0), count: (subviews.count + columns - 1) / columns)
        for (index, subview) in subviews.enumerated() {
            let height = subview.sizeThatFits(ProposedViewSize(width: widths[index % columns], height: nil)).height
            heights[index / columns] = max(heights[index / columns], height)
        }
        return (widths, heights)
    }
}
