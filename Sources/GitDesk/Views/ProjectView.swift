import SwiftUI
import Charts

enum ProjectMode: String, CaseIterable, Identifiable {
    case board = "보드", table = "표", gantt = "간트", insight = "인사이트"
    var id: String { rawValue }
}

/// 3~5. 프로젝트 (보드 · 표 · 간트 · 인사이트)
struct ProjectView: View {
    @Environment(AppStore.self) private var store
    let projectId: String
    @State private var mode: ProjectMode = .board
    @State private var repoFilter = ""
    @State private var whoFilter = ""

    private static let draftKey = "_draft", noneKey = "_none"

    var body: some View {
        Group {
            if let p = store.displayedProject(projectId) {
                content(p)
            } else if let err = store.projectErrors[projectId] {
                ContentUnavailableView("프로젝트를 불러오지 못했습니다", systemImage: "exclamationmark.triangle", description: Text(err))
            } else {
                ProgressView("항목을 불러오는 중").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: projectId) { await store.loadProject(projectId) }
    }

    private func filtered(_ p: Project) -> [PItem] {
        p.items.filter { x in
            (repoFilter.isEmpty || x.work.repo == repoFilter || (repoFilter == Self.draftKey && x.work.kind == .draft))
                && (whoFilter.isEmpty || (whoFilter == Self.noneKey ? x.work.assignees.isEmpty : x.work.assignees.contains(whoFilter)))
        }
    }

    @ViewBuilder
    private func content(_ p: Project) -> some View {
        let items = filtered(p)
        let done = p.items.filter { p.isDone($0) }.count
        VStack(spacing: 0) {
            filterBar(p)
            if mode == .board || store.statusErrors[p.id] != nil || store.isSavingStatus(p.id) {
                StatusNotice(project: p)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 5)
            }
            Divider()
            switch mode {
            case .board: BoardView(project: p, items: items)
            case .table: ProjectTableView(project: p, items: items)
            case .gantt: GanttView(project: p, items: items)
            case .insight: InsightView(project: p, items: items)
            }
        }
        .navigationTitle(p.title)
        .navigationSubtitle("\(p.owner) · 항목 \(p.items.count) · 완료 \(p.items.isEmpty ? 0 : done * 100 / p.items.count)%")
    }

    private func filterBar(_ p: Project) -> some View {
        let repos = p.itemRepos, who = p.assignees
        return HStack(spacing: 10) {
            Picker("보기", selection: $mode) {
                ForEach(ProjectMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            Picker("저장소", selection: $repoFilter) {
                Text("모든 저장소 (\(repos.count))").tag("")
                ForEach(repos, id: \.self) { Text($0).tag($0) }
                Text("메모(초안)만").tag(Self.draftKey)
            }
            .labelsHidden()
            .fixedSize()

            Picker("담당자", selection: $whoFilter) {
                Text("모든 담당자").tag("")
                ForEach(who, id: \.self) { Text("@" + $0).tag($0) }
                Text("담당자 없음").tag(Self.noneKey)
            }
            .labelsHidden()
            .fixedSize()

            if mode == .board, p.singleFields.count > 1 {
                Picker("그룹", selection: Binding(
                    get: { store.groupField(p)?.id ?? "" },
                    set: { store.groupPrefs[p.id] = $0 })) {
                    ForEach(p.singleFields) { Text("\($0.name)별").tag($0.id) }
                }
                .labelsHidden()
                .fixedSize()
            }

            if !p.repos.isEmpty {
                Text("연결 저장소: " + p.repos.map { $0.split(separator: "/").last.map(String.init) ?? $0 }.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("GitHub에서 열기") { store.open(p.url) }.buttonStyle(.link)
        }
        .controlSize(.small)
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .background(.bar)
    }
}

// MARK: - 보드

private struct StatusNotice: View {
    @Environment(AppStore.self) private var store
    let project: Project

    var body: some View {
        Group {
            if let error = store.statusErrors[project.id] ?? store.projectErrors[project.id] {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Palette.red)
            } else if store.isSavingStatus(project.id) {
                ProgressView().controlSize(.small)
            } else if project.explicitStatus != nil || project.priorityField != nil || !project.dateFields.isEmpty {
                if store.canEditFields(project) {
                    Label("프로젝트 필드 변경은 GitHub에 바로 반영됩니다.", systemImage: "arrow.triangle.2.circlepath")
                } else {
                    Label("읽기 전용 · 필드를 변경하려면 프로젝트 쓰기 권한이 필요합니다.", systemImage: "lock")
                }
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

struct BoardView: View {
    @GestureState private var drag: (item: String, point: CGPoint)?
    @State private var bounds: [String: CGRect] = [:]
    @State private var viewport: CGSize = .zero

    private struct ColumnFrames: PreferenceKey {
        static var defaultValue: [String: CGRect] { [:] }
        static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
            value.merge(nextValue()) { _, new in new }
        }
    }

    private func move(_ source: StatusCard) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named("statusBoard"))
            .updating($drag) { value, state, _ in
                state = (source.itemID, value.location)
            }
            .onEnded { value in
                guard CGRect(origin: .zero, size: viewport).contains(value.location),
                      source.fieldID == store.groupField(project)?.id,
                      let option = bounds.first(where: { $0.value.contains(value.location) })?.key,
                      !option.isEmpty, option != source.original else { return }
                Task { await store.changeStatus(source, to: option) }
            }
    }

    @Environment(AppStore.self) private var store
    let project: Project
    let items: [PItem]

    private struct Column: Identifiable {
        let id: String
        let name: String
        let color: Color
        let items: [PItem]
    }

    var body: some View {
        if let gf = store.groupField(project) {
            let cols: [Column] = gf.options.map { o in
                Column(id: o.id, name: o.name, color: optionColor(o.color), items: items.filter { $0.single[gf.id] == o.id })
            } + [Column(id: "", name: "미지정", color: .clear, items: items.filter { $0.single[gf.id] == nil })]
            let cfg = store.spanConfig(project)
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(cols.filter { !$0.id.isEmpty || !$0.items.isEmpty }) { c in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 6) {
                                Dot(color: c.color, size: 9)
                                Text(c.name).font(.system(size: 13, weight: .bold))
                                Spacer()
                                Text("\(c.items.count)").font(.caption).foregroundStyle(.secondary)
                            }
                            ScrollView {
                                LazyVStack(spacing: 8) {
                                    ForEach(c.items) { x in
                                        let card = BoardCard(project: project, item: x, span: project.span(x, cfg), late: project.isLate(x, cfg))
                                        if gf.id == project.explicitStatus?.id, let source = store.statusCard(project, x) {
                                            card.highPriorityGesture(move(source))
                                                .opacity(drag?.item == x.id ? 0.45 : 1)
                                        } else {
                                            card
                                        }
                                    }
                                }
                            }
                        }
                        .padding(10)
                        .frame(width: 250)
                        .frame(maxHeight: .infinity, alignment: .top)
                        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                        .background {
                            GeometryReader { proxy in
                                Color.clear.preference(key: ColumnFrames.self,
                                    value: [c.id: proxy.frame(in: .named("statusBoard"))])
                            }
                        }
                        .overlay {
                            if let drag, !c.id.isEmpty, bounds[c.id]?.contains(drag.point) == true {
                                RoundedRectangle(cornerRadius: 10)
                                    .strokeBorder(Color.accentColor, lineWidth: 2)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                }
                .padding(16)
            }
            .coordinateSpace(name: "statusBoard")
            .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
            .onPreferenceChange(ColumnFrames.self) { bounds = $0 }
            .overlay(alignment: .topLeading) {
                if let drag, let item = items.first(where: { $0.id == drag.item }) {
                    Text(item.work.title)
                        .lineLimit(1)
                        .padding(10)
                        .frame(width: 220, alignment: .leading)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
                        .shadow(radius: 4, y: 2)
                        .position(drag.point)
                        .allowsHitTesting(false)
                }
            }
            .clipped()
        } else {
            ContentUnavailableView("보드를 그릴 수 없습니다", systemImage: "rectangle.split.3x1",
                                   description: Text("이 프로젝트에는 단일 선택 필드(예: Status)가 없습니다. 표나 간트 보기를 쓰세요."))
        }
    }
}

struct BoardCard: View {
    @Environment(AppStore.self) private var store
    let project: Project
    let item: PItem
    let span: Span?
    let late: Bool

    var body: some View {
        let w = item.work
        Button { store.openItem = FollowRef(project: project, item: item, span: span) } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(w.title).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                FlowChips(work: w, span: span, late: late)
            }
            .padding(10)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(late ? Palette.red.opacity(0.45) : Color.primary.opacity(0.1)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// 카드 아래 메타 정보 (여러 줄로 감긴다)
struct FlowChips: View {
    let work: Work
    let span: Span?
    let late: Bool

    var body: some View {
        WrapLayout(spacing: 6) {
            if work.kind != .hidden { KindIcon(kind: work.kind).font(.caption) }
            if !work.shortRef.isEmpty { Text(work.shortRef) }
            CIChip(state: work.ci)
            ReviewChip(decision: work.review)
            if work.state == "MERGED" { Chip(text: "병합됨", tone: .ok) }
            else if work.state == "CLOSED" { Chip(text: "닫힘") }
            if let span {
                Text("~" + Fmt.md(span.end)).foregroundStyle(late ? Palette.red : .secondary).fontWeight(late ? .semibold : .regular)
            }
            if work.assignees.isEmpty {
                if work.kind == .issue || work.kind == .pr { Chip(text: "담당자 없음", tone: .warn) }
            } else {
                Text(work.assignees.map { "@" + $0 }.joined(separator: " "))
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// 간단한 줄바꿈 레이아웃
struct WrapLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxW = proposal.width ?? .infinity
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > maxW { y += rowH + spacing; x = 0; rowH = 0 }
            x += s.width + spacing
            rowH = max(rowH, s.height)
            widest = max(widest, x - spacing)
        }
        return CGSize(width: proposal.width ?? widest, height: y + rowH)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, rowH: CGFloat = 0
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > bounds.minX, x + s.width > bounds.maxX { y += rowH + spacing; x = bounds.minX; rowH = 0 }
            v.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
            x += s.width + spacing
            rowH = max(rowH, s.height)
        }
    }
}

// MARK: - 표

struct ProjectTableView: View {
    @Environment(AppStore.self) private var store
    let project: Project
    let items: [PItem]
    @State private var sortOrder = [KeyPathComparator(\Row.changedSort, order: .reverse)]
    @State private var selection: String?

    struct Row: Identifiable {
        let id: String
        let title: String
        let kind: String
        let repo: String
        let status: String
        let who: String
        let period: String
        let periodSort: Date
        let late: Bool
        let changed: String
        let changedSort: Date
    }

    private var rows: [Row] {
        let cfg = store.spanConfig(project), sf = project.statusField
        return items.map { x in
            let sp = project.span(x, cfg)
            return Row(id: x.id, title: x.work.title, kind: x.work.kind.label, repo: x.work.ref,
                       status: project.optionName(sf, x), who: x.work.assignees.joined(separator: ", "),
                       period: sp.map { "\(Fmt.md($0.start)) – \(Fmt.md($0.end))" } ?? "",
                       periodSort: sp?.end ?? .distantFuture, late: project.isLate(x, cfg),
                       changed: Fmt.rel(x.lastChange), changedSort: x.lastChange ?? .distantPast)
        }.sorted(using: sortOrder)
    }

    var body: some View {
        Table(rows, selection: $selection, sortOrder: $sortOrder) {
            TableColumn("제목", value: \.title) { r in
                HStack(spacing: 6) { Text(r.title); Chip(text: r.kind) }
            }
            .width(min: 220, ideal: 340)
            TableColumn("저장소", value: \.repo)
            TableColumn("상태", value: \.status)
            TableColumn("담당", value: \.who)
            TableColumn("기간", value: \.periodSort) { r in
                Text(r.period).foregroundStyle(r.late ? Palette.red : .primary)
            }
            TableColumn("변경", value: \.changedSort) { r in Text(r.changed) }
        }
        .contextMenu(forSelectionType: String.self) { _ in } primaryAction: { ids in
            guard let id = ids.first, let x = project.items.first(where: { $0.id == id }) else { return }
            store.openItem = FollowRef(project: project, item: x, span: project.span(x, store.spanConfig(project)))
        }
    }
}

// MARK: - 항목 상세 시트

struct ItemDetailSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let ref: FollowRef

    var body: some View {
        let p = store.displayedProject(ref.project.id) ?? ref.project
        let current = p.items.first { $0.id == ref.item.id }
        let x = current ?? ref.item, w = x.work
        let cfg = store.spanConfig(p)
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                Text(w.title).font(.system(size: 16, weight: .bold)).textSelection(.enabled)
                Spacer()
            }
            HStack(spacing: 6) {
                Chip(text: w.kind.label)
                if !w.ref.isEmpty { Chip(text: w.ref) }
                if let s = w.state { Chip(text: ["OPEN": "열림", "CLOSED": "닫힘", "MERGED": "병합됨"][s] ?? s) }
                CIChip(state: w.ci)
                ReviewChip(decision: w.review)
                if p.isLate(x, cfg), let sp = p.dueSpan(x, cfg) { Chip(text: "\(Day.between(sp.end, Day.today))일 지남", tone: .bad) }
            }
            Divider()
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                ForEach(p.singleFields) { f in
                    if f.id == p.explicitStatus?.id || f.id == p.priorityField?.id {
                        GridRow {
                            Text(f.id == p.explicitStatus?.id ? "상태" : "우선순위").foregroundStyle(.secondary)
                            let card = current.flatMap { store.fieldTarget(p, $0, f) }
                            let selected = p.option(f, x)
                            if store.canEditFields(p) && x.work.kind != .hidden {
                                Menu(selected?.name ?? "미지정") {
                                    ForEach(f.options) { option in
                                        Button(option.name) {
                                            if let card { Task { await store.changeField(card, to: option.id) } }
                                        }
                                        .disabled(option.id == selected?.id)
                                    }
                                }
                                .fixedSize()
                                .disabled(card == nil)
                            } else {
                                Text(selected?.name ?? "미지정")
                            }
                        }
                    } else if let name = p.option(f, x)?.name {
                        fieldRow(f.name, name)
                    }
                }
                ForEach(p.dateFields) { f in
                    GridRow {
                        Text(f.name).foregroundStyle(.secondary)
                        if let target = current.flatMap({ store.fieldTarget(p, $0, f) }) {
                            ProjectDateButton(target: target, name: f.name)
                        } else {
                            Text(x.dates[f.id] ?? "미지정")
                        }
                    }
                }
                ForEach(p.iterationFields) { f in
                    if let v = x.iters[f.id], let s = Fmt.day(v.start) {
                        fieldRow(f.name, "\(Fmt.md(s)) – \(Fmt.md(Day.add(s, v.duration - 1)))")
                    }
                }
                fieldRow("담당", w.assignees.isEmpty ? "없음" : w.assignees.map { "@" + $0 }.joined(separator: ", "))
                if !w.labels.isEmpty { fieldRow("라벨", w.labels.map(\.name).joined(separator: ", ")) }
                if w.blockedBy > 0 { fieldRow("선행 이슈", "미완료 \(w.blockedBy)건") }
                fieldRow("프로젝트", p.title)
                fieldRow("변경", Fmt.rel(x.lastChange))
            }
            .font(.callout)
            StatusNotice(project: p)
            Divider()
            HStack {
                if w.kind == .pr {
                    Button("PR 상세") { store.openPull(w) }.buttonStyle(.borderedProminent)
                } else if w.kind == .issue, let repo = w.repo {
                    Button("이슈 상세") {
                        dismiss()
                        store.openIssues(repo: repo, issueID: w.id)
                    }
                    .buttonStyle(.borderedProminent)
                }
                Button("GitHub에서 열기") { store.open(w.url ?? p.url) }
                Button("닫기") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    private func fieldRow(_ k: String, _ v: String) -> some View {
        GridRow {
            Text(k).foregroundStyle(.secondary)
            Text(v).textSelection(.enabled)
        }
    }
}


private struct ProjectDateButton: View {
    @Environment(AppStore.self) private var store
    let target: StatusCard
    let name: String
    @State private var date = Date()
    @State private var editing: StatusCard?

    var body: some View {
        Button {
            date = target.original.flatMap(Fmt.day) ?? Day.today
            editing = target
        } label: {
            Label(target.original ?? "날짜 설정", systemImage: "calendar")
        }
        .popover(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            VStack(alignment: .leading, spacing: 10) {
                Text(name).font(.headline)
                DatePicker(name, selection: $date, displayedComponents: .date)
                    .labelsHidden().datePickerStyle(.graphical)
                HStack {
                    Spacer()
                    Button("취소") { editing = nil }
                    Button("저장") {
                        guard let editing, editing == target else { return }
                        let day = Fmt.dayString(date)
                        self.editing = nil
                        Task { await store.changeField(editing, to: day) }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(editing != target || Fmt.dayString(date) == target.original)
                }
            }
            .padding(14)
        }
    }
}
