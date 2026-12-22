import SwiftUI

/// 4. 간트: 날짜 필드(시작·종료) 또는 반복 주기 필드 기준 막대
struct GanttView: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    let project: Project
    let items: [PItem]
    var searching = false
    @State private var undatedExpanded = false
    @State private var labelWidthOverride: CGFloat = UserDefaults.standard.object(forKey: "ganttLabelWidth") as? CGFloat ?? 0
    @State private var timelineWidth: CGFloat = 0
    @State private var dragPreview: (itemID: String, span: Span)?
    @State private var dropTargeted = false
    @State private var suppressOpen = false

    private var labelWidth: CGFloat { labelWidthOverride > 0 ? labelWidthOverride : max(250, fonts.points * 17) }
    private var rowHeight: CGFloat { fonts.points * 2.5 + 14 }
    private var axisHeight: CGFloat { fonts.points + 14 }
    private var handleWidth: CGFloat { max(8, fonts.points * 0.55) }

    static func tickOffsets(days: Int, width: CGFloat, labelWidth: CGFloat) -> [Int] {
        guard days > 0, labelWidth > 0, width >= labelWidth else { return [] }
        let dayWidth = width / CGFloat(days)
        let weeks = max(1, Int(ceil(labelWidth / (7 * dayWidth))))
        return stride(from: 0, to: days, by: weeks * 7).filter { CGFloat($0) * dayWidth + labelWidth <= width }
    }

    private struct Bar: Identifiable {
        let item: PItem
        let span: Span
        let late: Bool
        let color: Color
        var id: String { item.id }
    }

    private struct BarGroup: Identifiable {
        let name: String
        let bars: [Bar]
        var id: String { name }
    }

    var body: some View {
        let cfg = store.spanConfig(project)
        VStack(alignment: .leading, spacing: 12) {
            picker(cfg)
            if let cfg {
                chart(cfg)
            } else {
                ContentUnavailableView("간트를 그릴 날짜가 없습니다", systemImage: "calendar",
                                       description: Text("프로젝트에 날짜 필드(예: Start date, Target date)나 반복 주기 필드를 GitHub에서 추가하면 여기에 막대로 나옵니다."))
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 14)
    }

    // MARK: 기간 기준 선택

    private func picker(_ cfg: SpanConfig?) -> some View {
        let ds = project.dateFields, its = project.iterationFields
        let isIter: Bool = { if case .iteration = cfg { return true }; return false }()
        let (a, b): (PField?, PField?) = { if case let .dates(a, b) = cfg { return (a, b) }; return (nil, nil) }()
        return WrapLayout(spacing: 10) {
            Text("기간 기준").foregroundStyle(Theme.fgMuted)
            DeskMenu(title: "기간 기준", selection: Binding(
                get: { isIter ? (cfg?.key ?? "") : "dates" },
                set: { v in
                    if v == "dates" {
                        store.spanPrefs[project.id] = SpanConfig.dates(start: ds.first, end: ds.count > 1 ? ds[1] : ds.first).key
                    } else {
                        store.spanPrefs[project.id] = v
                    }
                }),
                options: (ds.isEmpty ? [] : [("dates", "날짜 필드")]) + its.map { ("it:" + $0.id, "\($0.name) (반복 주기)") })
                .frame(maxWidth: 240)
            if !isIter, !ds.isEmpty {
                DeskMenu(title: "시작 필드", selection: Binding(
                    get: { a?.id ?? "" },
                    set: { store.spanPrefs[project.id] = SpanConfig.dates(start: project.field($0), end: b).key }),
                    options: ds.map { ($0.id, "시작: \($0.name)") })
                    .frame(maxWidth: 240)
                DeskMenu(title: "종료 필드", selection: Binding(
                    get: { b?.id ?? "" },
                    set: { store.spanPrefs[project.id] = SpanConfig.dates(start: a, end: project.field($0)).key }),
                    options: ds.map { ($0.id, "종료: \($0.name)") })
                    .frame(maxWidth: 240)
            }
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 3).fill(Theme.fgMuted).frame(width: 14, height: 8)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Theme.followUp, lineWidth: 2).padding(-2))
                Text("기한 지남")
            }
            HStack(spacing: 4) {
                Rectangle().fill(Theme.fg.opacity(0.45)).frame(width: 2, height: 12)
                Text("오늘")
            }
        }
        .font(fonts.callout)
    }

    // MARK: 차트

    @ViewBuilder
    private func chart(_ cfg: SpanConfig) -> some View {
        let gf = project.statusField
        let bars: [Bar] = items.compactMap { x in
            guard let sp = project.span(x, cfg) else { return nil }
            let shown = dragPreview.flatMap { $0.itemID == x.id ? $0.span : nil } ?? sp
            return Bar(item: x, span: shown, late: project.isLate(x, cfg), color: project.option(gf, x).map { optionColor($0.color) } ?? Theme.fgMuted)
        }
        let undated = GanttUndatedDisplay.split(items, project: project, config: cfg).undated
        let visibleUndated = GanttUndatedDisplay.visible(undated, searching: searching, expanded: undatedExpanded)
        let remainingUndated = GanttUndatedDisplay.remaining(undated, searching: searching, expanded: undatedExpanded)
        let today = Day.today
        let lo = min(Day.add(today, -7), bars.map { Day.add($0.span.start, -2) }.min() ?? today)
        let hi = max(Day.add(today, 21), bars.map { Day.add($0.span.end, 3) }.max() ?? today)
        let total = Double(max(Day.between(lo, hi) + 1, 1))
        let groups: [BarGroup] = {
            let byStart: ([Bar]) -> [Bar] = { list in list.sorted { $0.span.start < $1.span.start } }
            guard let gf else { return [BarGroup(name: "", bars: byStart(bars))] }
            var out = gf.options.map { o in BarGroup(name: o.name, bars: byStart(bars.filter { $0.item.single[gf.id] == o.id })) }
            out.append(BarGroup(name: "미지정", bars: byStart(bars.filter { $0.item.single[gf.id] == nil })))
            return out.filter { !$0.bars.isEmpty }
        }()

        ScrollView {
            VStack(spacing: 0) {
                // 축
                HStack(spacing: 0) {
                    Text(GanttUndatedDisplay.headerCount(bars: bars.count, undated: undated.count))
                        .font(fonts.caption).foregroundStyle(Theme.fgMuted)
                        .lineLimit(1)
                        .frame(width: labelWidth, alignment: .leading).padding(.leading, 12)
                    GeometryReader { geo in
                        let ticks = Self.tickOffsets(days: Int(total), width: geo.size.width, labelWidth: fonts.points * 3.5)
                        ForEach(ticks, id: \.self) { day in
                            Text(Fmt.md(Day.add(lo, day)))
                                .font(fonts.caption).monospacedDigit().foregroundStyle(Theme.fgMuted)
                                .padding(.leading, 4)
                                .frame(height: axisHeight)
                                .overlay(alignment: .leading) { Rectangle().fill(Theme.fg.opacity(0.12)).frame(width: 1) }
                                .offset(x: geo.size.width * Double(day) / total)
                        }
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { timelineWidth = $0 }
                }
                .frame(height: axisHeight)
                .background(Theme.fgMuted.opacity(0.06))

                ForEach(groups) { g in
                    if !g.name.isEmpty {
                        Text("\(g.name) · \(g.bars.count)")
                            .font(fonts.headline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(Theme.fgMuted.opacity(0.07))
                    }
                    ForEach(g.bars) { bar in
                        row(bar, cfg: cfg, lo: lo, total: total, today: today)
                    }
                }
            }
            .background(Theme.surface)
            .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(Theme.hairline))
            .overlay(alignment: .leading) {
                ResizeHandle(value: Binding(
                    get: { labelWidth },
                    set: { labelWidthOverride = $0 }), range: 200...420, key: "ganttLabelWidth")
                    .offset(x: labelWidth)
            }
            .overlay {
                if dropTargeted {
                    RoundedRectangle(cornerRadius: Radius.md)
                        .strokeBorder(Theme.interactive, lineWidth: 2)
                        .allowsHitTesting(false)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: Radius.md))
            .dropDestination(for: String.self) { ids, location in
                dropUndated(ids, at: location, cfg: cfg, lo: lo, total: total)
            } isTargeted: { dropTargeted = $0 }

            if !undated.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text(undatedHeader(total: undated.count, remaining: remainingUndated))
                        .font(fonts.caption).foregroundStyle(Theme.fgMuted)
                        .padding(.vertical, 8)
                    ForEach(visibleUndated) { x in
                        undatedRow(x, cfg: cfg, status: gf)
                    }
                    if remainingUndated > 0 {
                        Button("\(remainingUndated)개 더 보기") { undatedExpanded = true }
                            .buttonStyle(ACENTLinkButtonStyle())
                            .padding(.vertical, 8)
                    } else if undatedExpanded, !searching, undated.count > GanttUndatedDisplay.previewLimit {
                        Button("접기") { undatedExpanded = false }
                            .buttonStyle(ACENTLinkButtonStyle())
                            .padding(.vertical, 8)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            }
        }
        .onChange(of: searching) { _, _ in undatedExpanded = false }
    }

    private func undatedHeader(total: Int, remaining: Int) -> String {
        if remaining > 0 {
            return "날짜가 없는 항목 \(total)개 · \(GanttUndatedDisplay.previewLimit)개 표시 · \(remaining)개 남음"
        }
        return "날짜가 없는 항목 \(total)개"
    }

    private func undatedRow(_ item: PItem, cfg: SpanConfig, status: PField?) -> some View {
        let block = dragBlock(item, cfg: cfg)
        let row = Button { store.openProjectItem(FollowRef(project: project, item: item, span: nil)) } label: {
            HStack(spacing: 8) {
                KindIcon(kind: item.work.kind).font(fonts.caption)
                Text(item.work.title).lineLimit(1)
                Spacer()
                Text(project.optionName(status, item)).font(fonts.caption).foregroundStyle(Theme.fgMuted)
            }
            .padding(.vertical, 5)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(block?.help ?? "타임라인으로 끌어 날짜를 지정합니다.")

        return Group {
            if block == nil {
                row.draggable(item.id) {
                    Text(item.work.title).padding(6)
                }
            } else {
                row
            }
        }
    }

    private func row(_ bar: Bar, cfg: SpanConfig, lo: Date, total: Double, today: Date) -> some View {
        let original = project.span(bar.item, cfg) ?? bar.span
        let block = dragBlock(bar.item, cfg: cfg)
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text(bar.item.work.title)
                    .font(fonts.body)
                    .fontWeight(bar.late ? .semibold : .regular)
                    .foregroundStyle(bar.late ? Theme.followUpText : Theme.fg)
                Text(barLabel(bar)).font(fonts.caption).foregroundStyle(Theme.fgMuted)
            }
            .lineLimit(1)
            .padding(.trailing, 10)
            .frame(width: labelWidth, alignment: .leading)
            .padding(.leading, 12)
            GeometryReader { geo in
                let w = geo.size.width
                let x0 = w * Double(Day.between(lo, bar.span.start)) / total
                let x1 = w * Double(Day.between(lo, bar.span.end) + 1) / total
                let origin0 = w * Double(Day.between(lo, original.start)) / total
                let origin1 = w * Double(Day.between(lo, original.end) + 1) / total
                let tx = w * Double(Day.between(lo, today)) / total
                let barWidth = max(x1 - x0, 4)
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: Radius.sm)
                        .fill(bar.color)
                        .overlay(RoundedRectangle(cornerRadius: Radius.sm).stroke(bar.late ? Theme.followUp : .clear, lineWidth: 2).padding(-1.5))
                        .frame(width: barWidth, height: fonts.points + 4)
                        .offset(x: x0, y: (rowHeight - fonts.points - 4) / 2)
                    Rectangle().fill(Theme.fg.opacity(0.45)).frame(width: 2, height: rowHeight).offset(x: tx)
                    if dragPreview?.itemID == bar.item.id {
                        Text("\(Fmt.md(bar.span.start))–\(Fmt.md(bar.span.end))")
                            .font(fonts.caption).monospacedDigit()
                            .padding(.horizontal, 4)
                            .background(Theme.surface.opacity(0.92), in: RoundedRectangle(cornerRadius: 3))
                            .offset(x: min(x1 + 6, max(w - 72, 0)), y: (rowHeight - fonts.points) / 2)
                    }
                    Color.clear
                        .frame(width: max(origin1 - origin0, 4), height: rowHeight)
                        .offset(x: origin0)
                        .contentShape(Rectangle())
                        .gesture(barDrag(bar, original: original, cfg: cfg, width: w, total: total,
                                         barStart: 0, barEnd: max(origin1 - origin0, 4), enabled: block == nil))
                }
            }
        }
        .frame(height: rowHeight)
        .overlay(alignment: .top) { RuleLine() }
        .contentShape(Rectangle())
        .onTapGesture {
            if suppressOpen { suppressOpen = false; return }
            store.openProjectItem(FollowRef(project: project, item: bar.item, span: original))
        }
        .help(helpText(bar, cfg: cfg, block: block))
        .contextMenu {
            Button("상세 열기") { store.openProjectItem(FollowRef(project: project, item: bar.item, span: original)) }
            if let url = bar.item.work.url ?? project.url {
                Button("GitHub에서 열기") { store.open(url) }
                Button("링크 복사") { store.copy(url.absoluteString) }
            }
            Button("속성 편집") { store.openProjectItem(FollowRef(project: project, item: bar.item, span: original)) }
                .help("상태·우선순위·날짜는 상세에서 바꿉니다.")
        }
    }

    private func barDrag(_ bar: Bar, original: Span, cfg: SpanConfig, width: CGFloat, total: Double,
                         barStart: CGFloat, barEnd: CGFloat, enabled: Bool) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { value in
                guard enabled else { return }
                let kind = GanttDrag.kind(at: value.startLocation.x, barStart: barStart, barEnd: barEnd,
                                          handle: handleWidth, canResize: GanttDrag.canResize(cfg))
                let days = GanttDrag.dayDelta(translation: value.translation.width, width: width, totalDays: total)
                dragPreview = (bar.item.id, GanttDrag.preview(original, kind: kind, days: days, canResize: GanttDrag.canResize(cfg)))
            }
            .onEnded { value in
                defer { dragPreview = nil }
                guard enabled else { return }
                let kind = GanttDrag.kind(at: value.startLocation.x, barStart: barStart, barEnd: barEnd,
                                          handle: handleWidth, canResize: GanttDrag.canResize(cfg))
                let days = GanttDrag.dayDelta(translation: value.translation.width, width: width, totalDays: total)
                guard days != 0 else { return }
                suppressOpen = true
                let next = GanttDrag.preview(original, kind: kind, days: days, canResize: GanttDrag.canResize(cfg))
                commit(bar.item, cfg: cfg, span: next)
            }
    }

    private func dropUndated(_ ids: [String], at location: CGPoint, cfg: SpanConfig, lo: Date, total: Double) -> Bool {
        dropTargeted = false
        guard let id = ids.first,
              let item = items.first(where: { $0.id == id }),
              project.span(item, cfg) == nil,
              dragBlock(item, cfg: cfg) == nil,
              location.x >= labelWidth,
              timelineWidth > 0
        else { return false }
        let date = GanttDrag.date(at: location.x - labelWidth, lo: lo, width: timelineWidth, totalDays: total)
        commit(item, cfg: cfg, span: GanttDrag.dropped(on: date))
        return true
    }

    private func commit(_ item: PItem, cfg: SpanConfig, span: Span) {
        let writes = GanttDrag.writes(config: cfg, item: item, span: span)
        guard !writes.isEmpty else { return }
        Task { await store.changeDates(project, item: item, writes: writes) }
    }

    private func dragBlock(_ item: PItem, cfg: SpanConfig) -> GanttDragBlock? {
        GanttDrag.block(config: cfg, item: item, canEdit: store.canEditFields(project),
                        partial: project.cardAccess.isPartial, saving: store.isSavingStatus(project.id))
    }

    private func helpText(_ bar: Bar, cfg: SpanConfig, block: GanttDragBlock?) -> String {
        var s = "\(bar.item.work.title)\n\(barLabel(bar))"
        if let block { s += "\n\(block.help)" }
        else if GanttDrag.canResize(cfg) {
            s += "\n막대를 끌어 날짜를 옮기고, 양 끝을 끌어 기간을 바꿉니다."
        } else {
            s += "\n막대를 끌어 날짜를 옮깁니다."
        }
        return s
    }

    private func barLabel(_ bar: Bar) -> String {
        var s = "\(Fmt.md(bar.span.start))–\(Fmt.md(bar.span.end))"
        if let a = bar.item.work.assignees.first { s += " @\(a)" }
        return s
    }
}
