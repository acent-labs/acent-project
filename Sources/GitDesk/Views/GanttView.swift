import SwiftUI

/// 4. 간트: 날짜 필드(시작·종료) 또는 반복 주기 필드 기준 막대
struct GanttView: View {
    @Environment(AppStore.self) private var store
    let project: Project
    let items: [PItem]

    private let labelWidth: CGFloat = 250
    private let rowHeight: CGFloat = 30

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
        return HStack(spacing: 8) {
            Text("기간 기준").foregroundStyle(.secondary)
            Picker("기간 기준", selection: Binding(
                get: { isIter ? (cfg?.key ?? "") : "dates" },
                set: { v in
                    if v == "dates" {
                        store.spanPrefs[project.id] = SpanConfig.dates(start: ds.first, end: ds.count > 1 ? ds[1] : ds.first).key
                    } else {
                        store.spanPrefs[project.id] = v
                    }
                })) {
                if !ds.isEmpty { Text("날짜 필드").tag("dates") }
                ForEach(its) { f in Text("\(f.name) (반복 주기)").tag("it:" + f.id) }
            }
            .labelsHidden().fixedSize()
            if !isIter, !ds.isEmpty {
                Picker("시작 필드", selection: Binding(
                    get: { a?.id ?? "" },
                    set: { store.spanPrefs[project.id] = SpanConfig.dates(start: project.field($0), end: b).key })) {
                    ForEach(ds) { f in Text("시작: \(f.name)").tag(f.id) }
                }
                .labelsHidden().fixedSize()
                Picker("종료 필드", selection: Binding(
                    get: { b?.id ?? "" },
                    set: { store.spanPrefs[project.id] = SpanConfig.dates(start: a, end: project.field($0)).key })) {
                    ForEach(ds) { f in Text("종료: \(f.name)").tag(f.id) }
                }
                .labelsHidden().fixedSize()
            }
            Spacer()
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 3).fill(Palette.gray).frame(width: 14, height: 8)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Palette.red, lineWidth: 2).padding(-2))
                Text("기한 지남")
            }
            HStack(spacing: 4) {
                Rectangle().fill(Palette.red).frame(width: 2, height: 12)
                Text("오늘")
            }
        }
        .font(.caption)
        .controlSize(.small)
    }

    // MARK: 차트

    @ViewBuilder
    private func chart(_ cfg: SpanConfig) -> some View {
        let gf = project.statusField
        let bars: [Bar] = items.compactMap { x in
            guard let sp = project.span(x, cfg) else { return nil }
            return Bar(item: x, span: sp, late: project.isLate(x, cfg), color: project.option(gf, x).map { optionColor($0.color) } ?? Palette.gray)
        }
        let undated = items.filter { project.span($0, cfg) == nil }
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
        let step = total > 200 ? 30 : total > 70 ? 14 : 7
        let ticks = stride(from: 0, to: Int(total), by: step).map { Day.add(lo, $0) }

        ScrollView {
            VStack(spacing: 0) {
                // 축
                HStack(spacing: 0) {
                    Text("항목 \(bars.count)").font(.caption).foregroundStyle(.secondary)
                        .frame(width: labelWidth, alignment: .leading).padding(.leading, 12)
                    GeometryReader { geo in
                        ForEach(ticks, id: \.self) { d in
                            Text(Fmt.md(d))
                                .font(.caption2).foregroundStyle(.secondary)
                                .padding(.leading, 4)
                                .frame(height: 26)
                                .overlay(alignment: .leading) { Rectangle().fill(Color.primary.opacity(0.12)).frame(width: 1) }
                                .offset(x: geo.size.width * Double(Day.between(lo, d)) / total)
                        }
                    }
                }
                .frame(height: 26)
                .background(Color.secondary.opacity(0.06))

                ForEach(groups) { g in
                    if !g.name.isEmpty {
                        Text("\(g.name) · \(g.bars.count)")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .background(Color.secondary.opacity(0.07))
                    }
                    ForEach(g.bars) { bar in
                        row(bar, lo: lo, total: total, today: today)
                    }
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.primary.opacity(0.12)))
            .clipShape(RoundedRectangle(cornerRadius: 10))

            if !undated.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text("날짜가 없는 항목 \(undated.count)개")
                        .font(.caption).foregroundStyle(.secondary)
                        .padding(.vertical, 8)
                    ForEach(undated.prefix(30)) { x in
                        Button { store.openItem = FollowRef(project: project, item: x, span: nil) } label: {
                            HStack(spacing: 8) {
                                KindIcon(kind: x.work.kind).font(.caption)
                                Text(x.work.title).lineLimit(1)
                                Spacer()
                                Text(project.optionName(gf, x)).font(.caption).foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 5)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 8)
            }
        }
    }

    private func row(_ bar: Bar, lo: Date, total: Double, today: Date) -> some View {
        Button { store.openItem = FollowRef(project: project, item: bar.item, span: bar.span) } label: {
            HStack(spacing: 0) {
                Text(bar.item.work.title)
                    .font(.caption)
                    .fontWeight(bar.late ? .semibold : .regular)
                    .foregroundStyle(bar.late ? Palette.red : .primary)
                    .lineLimit(1)
                    .frame(width: labelWidth, alignment: .leading)
                    .padding(.leading, 12)
                GeometryReader { geo in
                    let w = geo.size.width
                    let x0 = w * Double(Day.between(lo, bar.span.start)) / total
                    let x1 = w * Double(Day.between(lo, bar.span.end) + 1) / total
                    let tx = w * Double(Day.between(lo, today)) / total
                    ZStack(alignment: .topLeading) {
                        RoundedRectangle(cornerRadius: 5)
                            .fill(bar.color)
                            .overlay(RoundedRectangle(cornerRadius: 5).stroke(bar.late ? Palette.red : .clear, lineWidth: 2).padding(-1.5))
                            .overlay(alignment: .leading) {
                                Text(barLabel(bar))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                                    .padding(.horizontal, 6)
                            }
                            .frame(width: max(x1 - x0, 4), height: 18)
                            .offset(x: x0, y: 6)
                        Rectangle().fill(Palette.red.opacity(0.8)).frame(width: 2, height: rowHeight).offset(x: tx)
                    }
                }
            }
            .frame(height: rowHeight)
            .overlay(alignment: .top) { Divider() }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(bar.item.work.title)
    }

    private func barLabel(_ bar: Bar) -> String {
        var s = "\(Fmt.md(bar.span.start))–\(Fmt.md(bar.span.end))"
        if let a = bar.item.work.assignees.first { s += " @\(a)" }
        return s
    }
}
