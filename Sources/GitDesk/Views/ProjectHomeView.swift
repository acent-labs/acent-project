import SwiftUI

private extension HomeMetric {
    var tint: Color {
        switch self {
        case .blocked, .late: return Palette.red
        case .soon, .high: return Palette.orange
        case .done: return Palette.green
        case .review: return .purple
        default: return .accentColor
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
    @Environment(AppStore.self) private var store
    @Bindable var home: HomePreferences
    @State private var saving = false
    @State private var viewName = ""
    @State private var projectSearch = ""
    @State private var pinnedOnly = false
    private let metrics: [HomeMetric] = [.blocked, .late, .soon, .high, .review, .changed]
    private let columns: [HomeMetric] = [.active, .blocked, .late, .soon, .review]

    var body: some View {
        let all = store.homeProjects
        let count = (store.projects ?? []).filter { !$0.closed }.count
        let hidden = all.reduce(0) { $0 + $1.hidden }
        let complete = all.count == count && store.projectsError == nil && !store.isRefreshing && hidden == 0
        VStack(spacing: 0) {
            HStack {
                Picker("보기", selection: $home.showWork) {
                    Text("프로젝트").tag(false)
                    Text("통합 업무").tag(true)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                Spacer()
                Text("열린 프로젝트 \(all.count)/\(count) · 카드 \(all.reduce(0) { $0 + $1.cards.count })")
                    .font(.callout).monospacedDigit().foregroundStyle(.secondary)
                if store.isRefreshing { ProgressView().controlSize(.small) }
                Button {
                    home.review(all)
                } label: {
                    Label(home.checked.isEmpty ? "확인 기준 설정" : "여기까지 확인", systemImage: "checkmark.circle")
                }
                .disabled(store.isRefreshing || store.projectsError != nil || all.isEmpty)
                .help("조회에 성공한 프로젝트별로 마지막으로 불러온 시점 이후 변경된 카드를 모아 봅니다.")
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(.bar)
            Divider()
            if !store.homeWarnings.isEmpty || hidden > 0 {
                WarningBanner(messages: store.homeWarnings + (hidden > 0 ? ["내용을 볼 수 없는 카드 \(hidden)건은 집계에서 제외했습니다."] : []))
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 18).padding(.top, 8)
            }
            if store.projects == nil || (all.isEmpty && store.projectsWarming) {
                ProgressView("프로젝트를 불러오는 중").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if all.isEmpty {
                ContentUnavailableView(count == 0 && store.projectsError == nil ? "열린 프로젝트가 없습니다" : "프로젝트를 확인할 수 없습니다", systemImage: "rectangle.3.group")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                metricsBar(all, complete: complete)
                if home.showWork {
                    work(all)
                } else {
                    overview(all)
                }
            }
        }
        .navigationTitle("프로젝트 홈")
        .navigationSubtitle(store.lastRefresh.map { Fmt.rel($0) + " 동기화" } ?? "GitHub Projects")
        .sheet(isPresented: $saving) {
            let name = viewName.trimmingCharacters(in: .whitespacesAndNewlines)
            VStack(alignment: .leading, spacing: 14) {
                Text("현재 보기 저장").font(.headline)
                TextField("보기 이름", text: $viewName)
                Text("이 계정에서 선택한 프로젝트와 필터를 이 Mac에 저장합니다.").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button("취소") { saving = false }.keyboardShortcut(.cancelAction)
                    Button("저장") { home.save(name: name); saving = false }
                        .keyboardShortcut(.defaultAction)
                        .disabled(name.isEmpty || home.views.contains { $0.name == name })
                }
            }.padding(20).frame(width: 370)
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
                        Label(metric.rawValue, systemImage: metric.symbol)
                            .font(.callout.weight(.medium)).foregroundStyle(active ? metric.tint : .secondary)
                            .lineLimit(1).minimumScaleFactor(0.8)
                        Text(enabled && (count > 0 || complete) ? "\(count)" : "—")
                            .font(.system(size: 23, weight: .semibold, design: .rounded))
                            .monospacedDigit().foregroundStyle(count > 0 ? metric.tint : .secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .background(active ? metric.tint.opacity(0.08) : Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(active ? metric.tint : Color.primary.opacity(0.1)))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(enabled ? "모든 프로젝트에서 \(metric.rawValue) 카드 보기" : "먼저 확인 기준을 설정하세요.")
                .disabled(!enabled)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
    }

    private func overview(_ all: [HomeProject]) -> some View {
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
                Text("프로젝트별 현황").font(.headline)
                Button("미완료 \(rows.reduce(0) { $0 + $1.count(.open) })건") {
                    home.open(HomeFilter(search: projectSearch, pinnedOnly: pinnedOnly))
                }
                .buttonStyle(.link)
                .disabled(!projectSearch.isEmpty)
                Spacer()
                Toggle(isOn: $pinnedOnly) { Label("고정만", systemImage: "pin") }
                    .toggleStyle(.button)
                TextField("프로젝트 또는 소유자 검색", text: $projectSearch)
                    .textFieldStyle(.roundedBorder).frame(maxWidth: 215)
            }
            .padding(.bottom, 10)
            HStack(spacing: 6) {
                Text("프로젝트").frame(maxWidth: .infinity, alignment: .leading)
                Text("완료율").frame(width: 116, alignment: .leading)
                ForEach(columns) { metric in
                    Text(metric.rawValue).frame(width: 68)
                }
                Color.clear.frame(width: 30, height: 1)
            }
            .padding(.horizontal, 12).frame(height: 32)
            .font(.caption.weight(.medium)).foregroundStyle(.secondary)
            .background(.quaternary.opacity(0.65), in: RoundedRectangle(cornerRadius: 7))
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { row in
                        projectRow(row)
                        Divider()
                    }
                    if rows.isEmpty {
                        Text("조건에 맞는 프로젝트가 없습니다.").foregroundStyle(.secondary).padding(30)
                    }
                }
            }
            Text("프로젝트 이름은 보드를, 숫자는 해당 업무를 엽니다. 여러 프로젝트에 포함된 이슈는 카드별로 집계합니다.")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 12)
        }
        .padding(.horizontal, 18)
    }

    private func projectRow(_ row: HomeProject) -> some View {
        let pinned = home.pins.contains(row.id)
        let total = row.cards.count
        let done = row.count(.done)
        return HStack(spacing: 6) {
            Button { home.togglePin(row.id) } label: {
                Image(systemName: pinned ? "pin.fill" : "pin")
                    .foregroundStyle(pinned ? Color.accentColor : .secondary)
                    .frame(width: 22, height: 24)
            }
            .help(pinned ? "고정 해제" : "맨 위에 고정")
            Button { store.section = .project(row.id) } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.project.title).fontWeight(.semibold).lineLimit(1)
                    Text("\(row.project.owner) · \(total)건").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
            }
            .help(row.project.title)
            Button { home.open(HomeFilter(projectID: row.id, metric: .done)) } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(total == 0 ? "—" : "\(done * 100 / total)%  ·  \(done)/\(total)")
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                    ProgressView(value: Double(done), total: Double(max(1, total)))
                        .tint(done == total ? Palette.green : Color.accentColor).controlSize(.small)
                }
                .frame(width: 102).frame(width: 116, alignment: .leading).contentShape(Rectangle())
            }
            ForEach(columns) { metric in
                let value = row.count(metric)
                Button { home.open(HomeFilter(projectID: row.id, metric: metric)) } label: {
                    Text("\(value)").font(.body.weight(.semibold)).monospacedDigit()
                        .foregroundStyle(value == 0 ? Color.secondary.opacity(0.65) : metric.tint)
                        .frame(width: 68, height: 34).contentShape(Rectangle())
                }
                .help("\(row.project.title) · \(metric.rawValue) \(value)건")
            }
            Button { home.open(HomeFilter(projectID: row.id, metric: .all)) } label: {
                Image(systemName: "list.bullet").foregroundStyle(.secondary).frame(width: 30, height: 28)
            }
            .help("프로젝트의 전체 업무 보기")
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 12).padding(.vertical, 12)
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
                Picker("업무", selection: $home.filter.metric) {
                    ForEach(HomeMetric.allCases) { Text($0.rawValue).tag($0) }
                }.labelsHidden().fixedSize()
                Picker("프로젝트", selection: $home.filter.projectID) {
                    Text("모든 프로젝트").tag("")
                    ForEach(all) { row in Text("\(row.project.owner) / \(row.project.title)").tag(row.id) }
                    if !home.filter.projectID.isEmpty && !all.contains(where: { $0.id == home.filter.projectID }) {
                        Text("조회되지 않은 프로젝트").tag(home.filter.projectID)
                    }
                }.labelsHidden().frame(maxWidth: 210)
                TextField("제목, 저장소, 번호 검색", text: $home.filter.search).textFieldStyle(.roundedBorder)
                Button("초기화") { home.filter = HomeFilter() }.buttonStyle(.link)
                Button { viewName = ""; saving = true } label: { Label("보기 저장", systemImage: "bookmark") }
            }
            HStack(spacing: 8) {
                Toggle("고정만", isOn: $home.filter.pinnedOnly).toggleStyle(.button)
                choices("모든 저장소", cards.compactMap(\.work.repo), $home.filter.repo)
                choices("모든 담당자", cards.flatMap(\.work.assignees), $home.filter.assignee)
                choices("모든 우선순위", cards.map(\.priority), $home.filter.priority)
                Spacer()
                Text("\(matches.count)건").monospacedDigit().foregroundStyle(.secondary)
            }.padding(.vertical, 10)
            Divider()
            if matches.isEmpty {
                ContentUnavailableView("조건에 맞는 카드가 없습니다", systemImage: "line.3.horizontal.decrease.circle",
                    description: Text(home.filter.metric == .changed && home.checked.isEmpty ? "확인 기준을 설정하면 이후 변경된 카드가 표시됩니다." : "필터를 조정하거나 다른 프로젝트를 선택하세요."))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(matches) { card in
                            HomeWorkRow(card: card)
                            Divider()
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 18)
    }

    private func choices(_ title: String, _ values: [String], _ choice: Binding<String>) -> some View {
        Picker(title, selection: choice) {
            Text(title).tag("")
            ForEach(Set(values + [choice.wrappedValue]).filter { !$0.isEmpty }.sorted(), id: \.self) { value in
                Text(value).tag(value)
            }
        }
        .labelsHidden().frame(maxWidth: 184)
    }
}

private struct HomeWorkRow: View {
    @Environment(AppStore.self) private var store
    let card: HomeCard

    var body: some View {
        Button { store.openItem = card.ref } label: {
            HStack(spacing: 12) {
                KindIcon(kind: card.work.kind).frame(width: 18)
                VStack(alignment: .leading, spacing: 5) {
                    Text(card.work.title).lineLimit(1).fontWeight(.medium)
                    HStack(spacing: 6) {
                        Text(card.ref.project.title).lineLimit(1)
                        if !card.work.ref.isEmpty { Text(card.work.ref).lineLimit(1) }
                        if card.metrics.contains(.blocked) { Chip(text: "막힘", tone: .bad) }
                        if card.metrics.contains(.review) { Chip(text: "리뷰 대기") }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if !card.priority.isEmpty { Chip(text: card.priority, tone: card.metrics.contains(.high) ? .warn : .plain) }
                if !card.status.isEmpty { Chip(text: card.status) }
                Text(card.work.assignees.isEmpty ? "담당자 없음" : card.work.assignees.joined(separator: ", "))
                    .frame(width: 96, alignment: .trailing).lineLimit(1).font(.callout).foregroundStyle(.secondary)
                VStack(alignment: .trailing, spacing: 3) {
                    Text(card.due.map { Fmt.md($0) + " 마감" } ?? "기한 없음")
                        .foregroundStyle(card.metrics.contains(.late) ? Palette.red : Color.secondary)
                    Text(Fmt.rel(card.ref.item.lastChange)).foregroundStyle(.tertiary)
                }
                .font(.caption).frame(width: 80, alignment: .trailing)
            }
            .padding(.vertical, 11).padding(.horizontal, 10).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
