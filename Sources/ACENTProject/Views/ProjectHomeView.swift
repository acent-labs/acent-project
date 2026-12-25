import ACENTProjectCore
import SwiftUI

private extension HomeMetric {
    /// follow up 대상 지표만 포인트 색을 쓴다. 완료는 상태색, 나머지는 기본 글자색
    var tint: Color {
        switch self {
        case .blocked, .late, .soon, .high, .review, .unassigned, .stale, .changed: return Theme.followUpText
        case .done: return Theme.success
        case .open, .active, .all: return .primary
        }
    }

    var symbol: String {
        switch self {
        case .blocked: return "exclamationmark.octagon"
        case .late: return "calendar.badge.exclamationmark"
        case .soon: return "calendar"
        case .high: return "flag"
        case .review: return "eye"
        case .changed: return "clock.arrow.circlepath"
        default: return "circle"
        }
    }
}

struct ProjectHomeView: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    @Bindable var home: HomePreferences
    @State private var saving = false
    @State private var viewName = ""
    @State private var projectSearch = ""
    @State private var pinnedOnly = false
    private let metrics: [HomeMetric] = [.blocked, .late, .soon, .high, .review, .changed]
    private let columns: [HomeMetric] = [.active, .blocked, .late, .soon, .review]
    private var progressWidth: CGFloat { max(116, fonts.points * 7.5) }
    private var metricWidth: CGFloat { max(68, fonts.points * 4.4) }

    var body: some View {
        let all = store.homeProjects
        let count = store.visibleProjects.filter { !$0.closed }.count
        let hidden = all.reduce(0) { $0 + $1.hidden }
        let complete = all.count == count && store.projectsError == nil && !store.isRefreshing && all.allSatisfy(\.canReview)
        VStack(spacing: 0) {
            HStack {
                DeskSegments(title: L10n.t("보기"), selection: $home.showWork, options: [(false, L10n.t("프로젝트")), (true, L10n.t("통합 업무"))])
                Spacer()
                Group {
                    if store.projects == nil {
                        Text(L10n.t("프로젝트를 불러오는 중"))
                    } else if count == 0, store.projectsError != nil {
                        Text(L10n.t("프로젝트 조회 미완료"))
                    } else {
                        Text(L10n.openProjects(open: all.count, total: count, cards: all.reduce(0) { $0 + $1.cards.count }))
                    }
                }
                .font(fonts.callout).monospacedDigit().foregroundStyle(Theme.fgMuted)
                if store.isRefreshing { ProgressView().controlSize(.small) }
                Button {
                    home.review(all)
                } label: {
                    Label(home.checked.isEmpty ? L10n.t("확인 기준 설정") : L10n.t("여기까지 확인"), systemImage: "checkmark.circle")
                }
                .disabled(store.isRefreshing || store.projectsError != nil || !all.contains(where: \.canReview))
                .help(L10n.t("조회에 성공한 프로젝트별로 마지막으로 불러온 시점 이후 변경된 카드를 모아 봅니다."))
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(Theme.bg)
            RuleLine()
            if !store.homeWarnings.isEmpty || hidden > 0 {
                WarningBanner(messages: store.homeWarnings + (hidden > 0 ? [L10n.hiddenCardsExcluded(hidden)] : []))
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.top, 8)
            }
            if store.projects == nil || (all.isEmpty && store.projectsWarming) {
                ProgressView(L10n.t("프로젝트를 불러오는 중")).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if all.isEmpty {
                ContentUnavailableView {
                    Label(count == 0 && store.projectsError == nil ? L10n.t("열린 프로젝트가 없습니다") : L10n.t("프로젝트를 확인할 수 없습니다"),
                          systemImage: "rectangle.3.group")
                } description: {
                    if count == 0, store.orgs.isEmpty, (store.scopes ?? []).isEmpty {
                        Text(L10n.t("조직이 보이지 않으면 토큰의 리소스 소유자, 조직 승인 상태, 저장소 접근 범위와 조직 Projects 읽기 권한을 확인해 주세요."))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                metricsBar(all, complete: complete)
                if home.showWork {
                    work(all)
                } else {
                    GeometryReader { geometry in
                        overview(all, compact: geometry.size.width < progressWidth + metricWidth * CGFloat(columns.count) + 350)
                    }
                }
            }
        }
        .navigationTitle(L10n.t("프로젝트 홈"))
        .navigationSubtitle(store.lastRefresh.map { Fmt.rel($0) + L10n.t(" 동기화") } ?? "GitHub Projects")
        .sheet(isPresented: $saving) {
            let name = viewName.trimmingCharacters(in: .whitespacesAndNewlines)
            VStack(alignment: .leading, spacing: 14) {
                Text(L10n.t("현재 보기 저장")).font(fonts.headline)
                TextField(L10n.t("보기 이름"), text: $viewName).acentField()
                Text(L10n.t("이 계정에서 선택한 프로젝트와 필터를 이 Mac에 저장합니다.")).font(fonts.caption).foregroundStyle(Theme.fgMuted)
                HStack {
                    Spacer()
                    Button(L10n.t("취소")) { saving = false }.keyboardShortcut(.cancelAction)
                    Button(L10n.t("저장")) { home.save(name: name); saving = false }
                        .keyboardShortcut(.defaultAction)
                        .buttonStyle(ACENTButtonStyle(.accent, size: .sm))
                        .disabled(name.isEmpty || home.views.contains { $0.name == name })
                }
            }.padding(20).frame(width: 370)
            .dismissSheetOnOutsideClick(enabled: !ModalOutsideClick.saveViewHasUnsavedInput(viewName))
        }
    }

    private func metricsBar(_ all: [HomeProject], complete: Bool) -> some View {
        HStack(spacing: 9) {
            ForEach(metrics) { metric in
                let count = all.reduce(0) { $0 + $1.count(metric) }
                let enabled = metric != .changed || !home.checked.isEmpty
                let active = home.showWork && home.filter == HomeFilter(metric: metric)
                Button {
                    home.open(HomeFilter(metric: metric))
                } label: {
                    VStack(alignment: .leading, spacing: 7) {
                        ViewThatFits(in: .horizontal) {
                            Label(L10n.t(metric.rawValue), systemImage: metric.symbol).fixedSize()
                            Text(L10n.t(metric.rawValue))
                        }
                        .font(fonts.callout.weight(.semibold)).foregroundStyle(active ? metric.tint : Theme.fgMuted)
                        Text(enabled && (count > 0 || complete) ? "\(count)" : "—")
                            .font(fonts.metric)
                            .monospacedDigit().foregroundStyle(count > 0 ? metric.tint : Theme.fgMuted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(active ? Theme.followUpFill : Theme.surface, in: RoundedRectangle(cornerRadius: Radius.md))
                    .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(active ? Theme.followUp : Theme.hairline))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(enabled ? L10n.viewMetricCards(L10n.t(metric.rawValue)) : L10n.t("먼저 확인 기준을 설정하세요."))
                .disabled(!enabled)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
    }

    private func overview(_ all: [HomeProject], compact: Bool) -> some View {
        let pins = home.pins
        let rows = all.filter { row in
            (!pinnedOnly || pins.contains(row.id)) &&
            (projectSearch.isEmpty || "\(row.project.owner) \(row.project.title)".localizedCaseInsensitiveContains(projectSearch))
        }.sorted { a, b in
            if pins.contains(a.id) != pins.contains(b.id) { return pins.contains(a.id) }
            let left = a.count(.blocked) + a.count(.late)
            let right = b.count(.blocked) + b.count(.late)
            if left != right { return left > right }
            if a.count(.open) != b.count(.open) { return a.count(.open) > b.count(.open) }
            return a.project.title.localizedStandardCompare(b.project.title) == .orderedAscending
        }
        return VStack(spacing: 0) {
            HStack {
                Text(L10n.t("프로젝트별 현황")).font(fonts.headline)
                Button(L10n.openCount(rows.reduce(0) { $0 + $1.count(.open) })) {
                    home.open(HomeFilter(search: projectSearch, pinnedOnly: pinnedOnly))
                }
                .buttonStyle(ACENTLinkButtonStyle())
                .disabled(!projectSearch.isEmpty)
                Spacer()
                Toggle(isOn: $pinnedOnly) { Label(L10n.t("고정만"), systemImage: "pin") }
                    .toggleStyle(ACENTChipToggleStyle())
                SearchField(L10n.t("프로젝트 또는 소유자 검색"), text: $projectSearch).frame(maxWidth: 240)
            }
            .padding(.bottom, 10)
            HStack(spacing: 6) {
                Text(L10n.t("프로젝트")).frame(maxWidth: .infinity, alignment: .leading)
                if !compact { Text(L10n.t("완료율")).frame(width: progressWidth, alignment: .leading) }
                ForEach(columns) { metric in
                    Text(L10n.t(metric.rawValue)).frame(width: metricWidth)
                }
                Color.clear.frame(width: 30, height: 1)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .font(fonts.caption.weight(.semibold)).foregroundStyle(Theme.fgMuted)
            .background(Theme.bgGrayTint, in: RoundedRectangle(cornerRadius: Radius.sm))
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { row in
                        projectRow(row, compact: compact)
                        RuleLine()
                    }
                    if rows.isEmpty {
                        Text(L10n.t("조건에 맞는 프로젝트가 없습니다.")).foregroundStyle(Theme.fgMuted).padding(30)
                    }
                }
            }
            Text(L10n.t("프로젝트 이름은 보드를, 숫자는 해당 업무를 엽니다. 여러 프로젝트에 포함된 이슈는 카드별로 집계합니다."))
                .font(fonts.caption).foregroundStyle(Theme.fgMuted)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
        }
        .padding(.horizontal, 18)
    }

    private func projectRow(_ row: HomeProject, compact: Bool) -> some View {
        let pinned = home.pins.contains(row.id)
        let total = row.cards.count
        let done = row.count(.done)
        let name = Button { store.section = .project(row.id) } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(row.project.title).fontWeight(.semibold).lineLimit(2)
                Text(L10n.ownerTotal(owner: row.project.owner, total: total)).font(fonts.caption).foregroundStyle(Theme.fgMuted).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .help(row.project.title)
        let progress = Button { home.open(HomeFilter(projectID: row.id, metric: .done)) } label: {
            VStack(alignment: .leading, spacing: 5) {
                Text(total == 0 ? "—" : "\(done * 100 / total)%  ·  \(done)/\(total)")
                    .font(fonts.caption).monospacedDigit().foregroundStyle(Theme.fgMuted)
                ProgressView(value: Double(done), total: Double(max(1, total)))
                    .tint(done == total ? Theme.success : Theme.fgMuted).controlSize(.small)
            }
            .padding(.trailing, 10).frame(width: progressWidth, alignment: .leading).contentShape(Rectangle())
        }
        return HStack(spacing: 6) {
            Button { home.togglePin(row.id) } label: {
                Image(systemName: pinned ? "pin.fill" : "pin")
                    .foregroundStyle(pinned ? Theme.fg : Theme.fgMuted)
                    .frame(width: 22, height: 24)
            }
            .help(pinned ? L10n.t("고정 해제") : L10n.t("맨 위에 고정"))
            if compact {
                VStack(alignment: .leading, spacing: 5) { name; progress }
            } else {
                name
                progress
            }
            ForEach(columns) { metric in
                let value = row.count(metric)
                Button { home.open(HomeFilter(projectID: row.id, metric: metric)) } label: {
                    Text("\(value)").font(fonts.body.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(value == 0 ? Theme.fgMuted.opacity(0.65) : metric.tint)
                        .frame(width: metricWidth, height: 34).contentShape(Rectangle())
                }
                .help(L10n.metricHelp(project: row.project.title, metric: L10n.t(metric.rawValue), value: value))
            }
            Button { home.open(HomeFilter(projectID: row.id, metric: .all)) } label: {
                Image(systemName: "list.bullet").foregroundStyle(Theme.fgMuted).frame(width: 30, height: 28)
            }
            .help(L10n.t("프로젝트의 전체 업무 보기"))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12).padding(.vertical, 12)
        .contextMenu {
            Button(L10n.t("보드로 열기")) { store.openProject(row.id, mode: .board) }
            Button(L10n.t("표로 열기")) { store.openProject(row.id, mode: .table) }
            Divider()
            if let url = row.project.url {
                Button(L10n.t("GitHub에서 열기")) { store.open(url) }
                Button(L10n.t("링크 복사")) { store.copy(url.absoluteString) }
            }
            Divider()
            Button(pinned ? L10n.t("고정 해제") : L10n.t("맨 위에 고정")) { home.togglePin(row.id) }
        }
    }

    private func work(_ all: [HomeProject]) -> some View {
        let cards = all.flatMap(\.cards)
        let matches = cards.filter { home.filter.matches($0, pins: home.pins) }.sorted { a, b in
            let left = a.due ?? .distantFuture, right = b.due ?? .distantFuture
            if left != right { return left < right }
            if a.priority != b.priority {
                return !a.priority.isEmpty && (b.priority.isEmpty || a.priority < b.priority)
            }
            return (a.ref.item.lastChange ?? .distantPast) > (b.ref.item.lastChange ?? .distantPast)
        }
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                DeskMenu(title: L10n.t("업무"), selection: $home.filter.metric, options: HomeMetric.allCases.map { ($0, L10n.t($0.rawValue)) })
                    .fixedSize()
                DeskMenu(title: L10n.t("프로젝트"), selection: $home.filter.projectID, options: projectOptions(all))
                    .frame(maxWidth: 210)
                SearchField(L10n.t("제목, 저장소, 번호 검색"), text: $home.filter.search)
                Button(L10n.t("초기화")) { home.filter = HomeFilter() }.buttonStyle(ACENTLinkButtonStyle())
                Button { viewName = ""; saving = true } label: { Label(L10n.t("보기 저장"), systemImage: "bookmark") }
            }
            WrapLayout(spacing: 8) {
                Toggle(L10n.t("고정만"), isOn: $home.filter.pinnedOnly).toggleStyle(ACENTChipToggleStyle())
                choices(L10n.t("모든 저장소"), cards.compactMap(\.work.repo), $home.filter.repo)
                choices(L10n.t("모든 담당자"), cards.flatMap(\.work.assignees), $home.filter.assignee)
                choices(L10n.t("모든 우선순위"), cards.map(\.priority), $home.filter.priority)
                Text(L10n.countItems(matches.count)).monospacedDigit().foregroundStyle(Theme.fgMuted)
            }.padding(.vertical, 10)
            RuleLine()
            if matches.isEmpty {
                ContentUnavailableView(L10n.t("조건에 맞는 카드가 없습니다"), systemImage: "line.3.horizontal.decrease.circle",
                    description: Text(home.filter.metric == .changed && home.checked.isEmpty ? L10n.t("확인 기준을 설정하면 이후 변경된 카드가 표시됩니다.") : L10n.t("필터를 조정하거나 다른 프로젝트를 선택하세요.")))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(matches) { card in
                            HomeWorkRow(card: card)
                            RuleLine()
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 18)
    }

    private func projectOptions(_ all: [HomeProject]) -> [(String, String)] {
        var options = [("", L10n.t("모든 프로젝트"))] + all.map { ($0.id, "\($0.project.owner) / \($0.project.title)") }
        if !options.contains(where: { $0.0 == home.filter.projectID }) {
            options.append((home.filter.projectID, L10n.t("조회되지 않은 프로젝트")))
        }
        return options
    }

    private func choices(_ title: String, _ values: [String], _ choice: Binding<String>) -> some View {
        let items = Set(values + [choice.wrappedValue]).filter { !$0.isEmpty }.sorted()
        return DeskMenu(title: title, selection: choice, options: [("", title)] + items.map { ($0, $0) })
            .frame(maxWidth: 184)
    }
}

private struct HomeWorkRow: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    let card: HomeCard

    var body: some View {
        Button { store.openProjectItem(card.ref) } label: {
            HStack(spacing: 12) {
                KindIcon(kind: card.work.kind).frame(width: 18)
                VStack(alignment: .leading, spacing: 5) {
                    Text(card.work.title).lineLimit(1).fontWeight(.semibold)
                    HStack(spacing: 6) {
                        if !card.work.numberLabel.isEmpty { WorkNumberBadge(text: card.work.numberLabel) }
                        Text(card.ref.project.title).lineLimit(1)
                        if !card.work.repoShortName.isEmpty { Text(card.work.repoShortName).lineLimit(1) }
                        if card.metrics.contains(.blocked) { Chip(text: L10n.t("막힘"), tone: .bad) }
                        if card.metrics.contains(.review) { Chip(text: L10n.t("리뷰 대기")) }
                    }
                    .font(fonts.caption).foregroundStyle(Theme.fgMuted)
                }
                Spacer()
                if !card.priority.isEmpty { Chip(text: card.priority, tone: card.metrics.contains(.high) ? .warn : .plain) }
                if !card.status.isEmpty { Chip(text: card.status) }
                Text(card.work.assignees.isEmpty ? L10n.t("담당자 없음") : card.work.assignees.joined(separator: ", "))
                    .frame(width: fonts.points * 6, alignment: .trailing).lineLimit(1).font(fonts.callout).foregroundStyle(Theme.fgMuted)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(card.due.map { Fmt.md($0) + L10n.t(" 마감") } ?? L10n.t("기한 없음"))
                        .foregroundStyle(card.metrics.contains(.late) ? Theme.followUpText : Theme.fgMuted)
                    Text(Fmt.rel(card.ref.item.lastChange)).foregroundStyle(Theme.fgSubtle)
                }
                .font(fonts.caption).frame(width: fonts.points * 5, alignment: .trailing)
            }
            .padding(.vertical, 11).padding(.horizontal, 10).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
