import ACENTProjectCore
import SwiftUI
import Charts

/// 5. 인사이트: 완료율·분포·추이. 추이는 앱이 매일 쌓는 로컬 스냅샷으로 그린다.
struct InsightView: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    let project: Project
    let items: [PItem]

    private struct Entry: Identifiable {
        let name: String
        let count: Int
        let color: Color
        var id: String { name }
    }

    private struct TrendPoint: Identifiable {
        let date: Date
        let series: String
        let value: Int
        var id: String { "\(series)-\(date.timeIntervalSince1970)" }
    }

    var body: some View {
        let p = project
        let cfg = store.spanConfig(p)
        let done = items.filter { p.isDone($0) }
        let open = items.filter { !p.isDone($0) }
        let readable = open.filter { $0.work.kind != .hidden }
        let unknownPRs = open.contains {
            ($0.type == "PULL_REQUEST" && p.cardAccess.restricted.contains($0.id)) ||
                ($0.work.kind == .hidden && $0.type != "ISSUE" && $0.type != "DRAFT_ISSUE")
        }
        let late = items.filter { p.isLate($0, cfg) }.count
        let pct = items.isEmpty ? 0 : done.count * 100 / items.count
        let recent = items.filter { ($0.lastChange.map { Date().timeIntervalSince($0) } ?? .infinity) < 7 * 86400 }.count
        let ciBad = open.filter { $0.work.kind == .pr && $0.work.ciFailing }.count
        let revWait = open.filter { $0.work.kind == .pr && $0.work.review == "REVIEW_REQUIRED" }.count

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 6), spacing: 10) {
                    Tile(value: "\(pct)%", label: L10n.completionRate(done: done.count, total: items.count))
                    Tile(value: "\(late)", label: L10n.t("기한 지남"), hot: late > 0)
                    Tile(value: "\(open.count)", label: L10n.t("진행 중·대기"))
                    Tile(value: "\(recent)", label: L10n.t("최근 7일 변경"))
                    Tile(value: unknownPRs && ciBad == 0 ? "—" : "\(ciBad)", label: L10n.t("CI 실패 PR"), hot: ciBad > 0)
                    Tile(value: unknownPRs && revWait == 0 ? "—" : "\(revWait)", label: L10n.t("리뷰 대기 PR"))
                }

                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 14, alignment: .top), count: 2), spacing: 14) {
                    box(L10n.trendDays(trend.isEmpty ? 0 : snapshotDays)) { trendChart }
                    box(L10n.t("상태별")) { bars(statusEntries) }
                    box(L10n.t("저장소별 미완료")) { bars(count(readable) { [$0.work.repo.map { $0.split(separator: "/").last.map(String.init) ?? $0 } ?? L10n.t("메모(초안)")] }) }
                    box(L10n.t("담당자별 미완료")) { bars(count(readable) { $0.work.assignees.isEmpty ? [L10n.t("담당자 없음")] : $0.work.assignees }) }
                }
            }
            .padding(18)
        }
    }

    // MARK: 데이터

    private var statusEntries: [Entry] {
        guard let gf = project.statusField else { return [] }
        var out = gf.options.map { o in Entry(name: o.name, count: items.filter { $0.single[gf.id] == o.id }.count, color: optionColor(o.color)) }
        out.append(Entry(name: L10n.t("미지정"), count: items.filter { $0.single[gf.id] == nil }.count, color: Theme.fgMuted))
        return out.filter { $0.count > 0 }
    }

    private func count(_ list: [PItem], _ key: (PItem) -> [String]) -> [Entry] {
        var m: [String: Int] = [:]
        for x in list { for k in key(x) { m[k, default: 0] += 1 } }
        return m.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .prefix(8)
            .map { Entry(name: $0.key, count: $0.value, color: $0.key == L10n.t("담당자 없음") ? Theme.warning : Theme.accent) }
    }

    private var snapshotDays: Int { min(store.snapshots[project.id]?.count ?? 0, 30) }

    private var trend: [TrendPoint] {
        let snaps = (store.snapshots[project.id] ?? []).suffix(30)
        return snaps.flatMap { s -> [TrendPoint] in
            guard let d = Fmt.day(s.day) else { return [] }
            return [TrendPoint(date: d, series: L10n.t("전체"), value: s.total),
                    TrendPoint(date: d, series: L10n.t("완료"), value: s.done)]
        }
    }

    // MARK: 보기

    private func box<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(fonts.headline)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Radius.md))
        .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(Theme.hairline))
    }

    @ViewBuilder
    private var trendChart: some View {
        let t = trend
        if Set(t.map(\.date)).count >= 2 {
            Chart(t) { pt in
                LineMark(x: .value(L10n.t("날짜"), pt.date, unit: .day), y: .value(L10n.t("항목"), pt.value))
                    .foregroundStyle(by: .value(L10n.t("구분"), pt.series))
                    .interpolationMethod(.monotone)
            }
            .chartForegroundStyleScale([L10n.t("전체"): Theme.fgMuted, L10n.t("완료"): Theme.success])
            .chartXAxis { AxisMarks { AxisGridLine(); AxisValueLabel().font(fonts.caption) } }
            .chartYAxis { AxisMarks { AxisGridLine(); AxisValueLabel().font(fonts.caption) } }
            .frame(height: 160)
        } else {
            Text(L10n.t("오늘부터 기록을 쌓기 시작했습니다. 이틀째부터 추이가 그려집니다."))
                .font(fonts.callout).foregroundStyle(Theme.fgMuted)
                .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
        }
        Text(L10n.t("GitHub API는 인사이트 차트 데이터를 주지 않아, 앱이 매일 스냅샷을 이 Mac에 쌓아 그립니다."))
            .font(fonts.caption).foregroundStyle(Theme.fgMuted)
    }

    @ViewBuilder
    private func bars(_ entries: [Entry]) -> some View {
        if entries.isEmpty {
            Text(L10n.t("데이터 없음")).font(fonts.callout).foregroundStyle(Theme.fgMuted)
        } else {
            Chart(entries) { e in
                BarMark(x: .value(L10n.t("수"), e.count), y: .value(L10n.t("이름"), e.name))
                    .foregroundStyle(e.color)
                    .annotation(position: .trailing) { Text("\(e.count)").font(fonts.caption).foregroundStyle(Theme.fgMuted) }
            }
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(preset: .aligned, position: .leading) {
                    AxisValueLabel(centered: false).font(fonts.caption)
                }
            }
            .frame(height: CGFloat(entries.count) * (fonts.points + 14) + 10)
        }
    }
}
