import SwiftUI
import Charts

enum ProjectMode: String, CaseIterable, Identifiable {
    case board = "보드", table = "표", gantt = "간트", insight = "인사이트"
    var id: String { rawValue }
}

/// 3~5. 프로젝트 (보드 · 표 · 간트 · 인사이트)
struct ProjectView: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    let projectId: String
    @State private var repoFilter = ""
    @State private var whoFilter = ""
    @State private var search = ""
    @State private var creatingItem = false

    /// 보기 상태를 스토어에 두어 첫 프레임부터 요청한 보드·표·간트를 그린다.
    private var mode: Binding<ProjectMode> {
        Binding(
            get: { ProjectOpen.resolvedMode(stored: store.projectModes[projectId]) },
            set: { newValue in
                if store.projectModes[projectId] != newValue {
                    store.projectModes[projectId] = newValue
                }
            }
        )
    }

    var body: some View {
        Group {
            if let p = store.displayedProject(projectId) {
                content(p)
            } else if let err = store.projectErrors[projectId] {
                ContentUnavailableView(L10n.t("프로젝트를 불러오지 못했습니다"), systemImage: "exclamationmark.triangle", description: Text(err))
            } else {
                ProgressView(L10n.t("항목을 불러오는 중")).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: projectId) { await store.loadProject(projectId) }
        .onAppear { presentPendingNewItem() }
        .onChange(of: store.pendingNewProjectItem) { _, pending in
            if pending == projectId { presentPendingNewItem() }
        }
        .sheet(isPresented: $creatingItem, onDismiss: {
            Task { await store.refreshProject(projectId) }
        }) {
            if let issues = store.issues {
                IssueEditor(desk: issues, issue: nil)
            }
        }
    }

    private func presentPendingNewItem() {
        guard store.pendingNewProjectItem == projectId, store.issues != nil else { return }
        creatingItem = true
        store.pendingNewProjectItem = nil
    }

    private func filtered(_ p: Project) -> [PItem] {
        ProjectViewFilter.items(p.items, repo: repoFilter, assignee: whoFilter, search: search)
    }

    @ViewBuilder
    private func content(_ p: Project) -> some View {
        let items = filtered(p)
        let done = p.items.filter { p.isDone($0) }.count
        VStack(spacing: 0) {
            filterBar(p)
            if mode.wrappedValue == .board || p.cardAccess.isPartial || store.projectErrors[p.id] != nil ||
                store.statusErrors[p.id] != nil || store.isSavingStatus(p.id) {
                StatusNotice(project: p)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 5)
            }
            RuleLine()
            switch mode.wrappedValue {
            case .board: BoardView(project: p, items: items)
            case .table: ProjectTableView(project: p, items: items)
            case .gantt: GanttView(project: p, items: items, searching: ProjectViewFilter.isSearching(search))
            case .insight: InsightView(project: p, items: items)
            }
        }
        .navigationTitle(p.title)
        .navigationSubtitle(L10n.projectSubtitle(owner: p.owner, items: p.items.count, donePercent: p.items.isEmpty ? 0 : done * 100 / p.items.count))
    }

    private func filterBar(_ p: Project) -> some View {
        let repos = p.itemRepos, who = p.assignees
        return WrapLayout(spacing: 10) {
            DeskSegments(title: L10n.t("보기"), selection: mode, options: ProjectMode.allCases.map { ($0, L10n.t($0.rawValue)) })
            DeskMenu(title: L10n.t("저장소"), selection: $repoFilter,
                     options: [("", L10n.allRepos(repos.count))] + repos.map { ($0, $0) } + [(ProjectViewFilter.draftKey, L10n.t("메모(초안)만"))])
                .frame(maxWidth: 240)
            DeskMenu(title: L10n.t("담당자"), selection: $whoFilter,
                     options: [("", L10n.t("모든 담당자"))] + who.map { ($0, "@" + $0) } + [(ProjectViewFilter.noneKey, L10n.t("담당자 없음"))])
                .frame(maxWidth: 180)
            SearchField(L10n.t("제목, 저장소, #번호 검색"), text: $search)
                .frame(maxWidth: 240)
            if mode.wrappedValue == .board, p.singleFields.count > 1 {
                DeskMenu(title: L10n.t("그룹"), selection: Binding(
                    get: { store.groupField(p)?.id ?? "" },
                    set: { store.groupPrefs[p.id] = $0 }),
                    options: p.singleFields.map { ($0.id, L10n.groupedBy($0.name)) })
                    .frame(maxWidth: 180)
            }

            HStack(spacing: 10) {
                if !p.repos.isEmpty {
                    Text(L10n.t("연결 저장소: ") + p.repos.map { $0.split(separator: "/").last.map(String.init) ?? $0 }.joined(separator: ", "))
                        .font(fonts.caption)
                        .foregroundStyle(Theme.fgMuted)
                        .lineLimit(1)
                        .help(p.repos.joined(separator: ", "))
                }
                Button(L10n.t("GitHub에서 열기")) { store.open(p.url) }.buttonStyle(ACENTLinkButtonStyle()).fixedSize()
            }
        }
        .font(fonts.callout)
        .padding(.horizontal, 18)
        .padding(.vertical, 9)
        .background(Theme.bg)
    }
}

// MARK: - 보드

private struct StatusNotice: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    let project: Project

    var body: some View {
        Group {
            if let error = store.statusErrors[project.id] ?? store.projectErrors[project.id] {
                Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.danger)
            } else if store.isSavingStatus(project.id) {
                ProgressView().controlSize(.small)
            } else if let notice = project.cardAccess.notice(for: project.items) {
                Label(L10n.t("부분 조회 · 프로젝트 필드 읽기 전용 · ") + notice, systemImage: "lock")
                    .foregroundStyle(Theme.warning)
            } else if project.explicitStatus != nil || project.priorityField != nil || !project.dateFields.isEmpty {
                if store.canEditFields(project) {
                    Label(L10n.t("프로젝트 필드 변경은 GitHub에 바로 반영됩니다."), systemImage: "arrow.triangle.2.circlepath")
                } else {
                    Label(L10n.t("읽기 전용 · 필드를 변경하려면 프로젝트 쓰기 권한이 필요합니다."), systemImage: "lock")
                }
            }
        }
        .font(fonts.caption)
        .foregroundStyle(Theme.fgMuted)
    }
}

struct BoardView: View {
    @Environment(\.deskFonts) private var fonts
    @State private var columnWidthOverride: CGFloat = UserDefaults.standard.object(forKey: "boardColumnWidth") as? CGFloat ?? 0
    private var columnWidth: CGFloat { columnWidthOverride > 0 ? columnWidthOverride : max(250, fonts.points * 17) }
    @GestureState private var drag: (item: String, point: CGPoint)?
    @State private var bounds: [String: CGRect] = [:]
    @State private var viewport: CGSize = .zero
    @State private var dragCancelled = false
    @FocusState private var boardFocused: Bool
    @State private var autoScrollDirection = 0
    @State private var autoScrollTask: Task<Void, Never>?

    private struct ColumnFrames: PreferenceKey {
        static var defaultValue: [String: CGRect] { [:] }
        static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
            value.merge(nextValue()) { _, new in new }
        }
    }

    private func move(_ source: StatusCard) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .named("statusBoard"))
            .updating($drag) { value, state, _ in
                guard !dragCancelled else { return }
                state = (source.itemID, value.location)
            }
            .onChanged { value in
                guard !dragCancelled else { return }
                beginDragSession()
                updateAutoScroll(value.location)
            }
            .onEnded { value in
                let cancelled = dragCancelled
                endDragSession()
                dragCancelled = false
                guard !cancelled,
                      CGRect(origin: .zero, size: viewport).contains(value.location),
                      let field = store.groupField(project),
                      source.fieldID == field.id else { return }
                let column = hoveredColumn(at: value.location)
                let drop = BoardDrag.drop(columnID: column, original: source.original, groupField: field,
                                          project: project, canEdit: store.canEditFields(project))
                switch drop {
                case .none:
                    return
                case .move(let option):
                    Task { await store.changeField(source, to: option) }
                case .clear:
                    Task { await store.clearField(source) }
                }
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
            } + [Column(id: BoardDrag.unassignedID, name: L10n.t(BoardDrag.unassignedName), color: .clear,
                        items: items.filter { $0.single[gf.id] == nil })]
            let dragging = drag != nil && !dragCancelled
            let visible = cols.filter { column in
                !column.id.isEmpty || BoardDrag.showsUnassignedColumn(
                    itemCount: column.items.count, groupField: gf, project: project, dragging: dragging)
            }
            let cfg = store.spanConfig(project)
            let sourceItem = drag.flatMap { current in items.first { $0.id == current.item } }
            let original = sourceItem?.single[gf.id]
            let hover = drag.flatMap { hoveredColumn(at: $0.point) }
            let drop = BoardDrag.drop(columnID: hover, original: original, groupField: gf,
                                      project: project, canEdit: store.canEditFields(project) && !store.isSavingStatus(project.id))
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 12) {
                        ForEach(visible) { c in
                            columnView(c, field: gf, config: cfg, original: original, dragging: dragging)
                                .id(scrollID(c.id))
                        }
                    }
                    .padding(16)
                }
                .coordinateSpace(name: "statusBoard")
                .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
                .onPreferenceChange(ColumnFrames.self) { bounds = $0 }
                .overlay(alignment: .topLeading) {
                    if dragging, let drag, let item = items.first(where: { $0.id == drag.item }) {
                        dragPreview(item, drop: drop, field: gf)
                            .position(drag.point)
                            .allowsHitTesting(false)
                    }
                }
                .clipped()
                .focusable()
                .focused($boardFocused)
                .focusEffectDisabled()
                .onExitCommand { cancelDrag() }
                .onKeyPress(.escape) {
                    guard drag != nil else { return .ignored }
                    cancelDrag()
                    return .handled
                }
                .onChange(of: drag?.item) { _, item in
                    if item != nil { boardFocused = true }
                }
                .onChange(of: drag?.point) { _, point in
                    if let point, !dragCancelled { updateAutoScroll(point, columns: visible, proxy: proxy) }
                    else { stopAutoScroll() }
                }
                .onDisappear { endDragSession() }
            }
        } else {
            ContentUnavailableView(L10n.t("보드를 그릴 수 없습니다"), systemImage: "rectangle.split.3x1",
                                   description: Text(L10n.t("이 프로젝트에는 단일 선택 필드(예: Status)가 없습니다. 표나 간트 보기를 쓰세요.")))
        }
    }

    @ViewBuilder
    private func columnView(_ c: Column, field: PField, config: SpanConfig?, original: String?, dragging: Bool) -> some View {
        let highlight = BoardDrag.highlight(columnID: c.id, original: original, groupField: field,
                                            project: project, canEdit: store.canEditFields(project), dragging: dragging)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Dot(color: c.color, size: 9)
                Text(c.name).font(fonts.headline)
                Spacer()
                Text("\(c.items.count)").font(fonts.caption).foregroundStyle(Theme.fgMuted)
            }
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(c.items) { x in
                        let card = BoardCard(project: project, item: x, span: project.span(x, config), late: project.isLate(x, config))
                        if BoardDrag.isWritableGroup(field, project: project),
                           let source = store.fieldTarget(project, x, field) {
                            card.highPriorityGesture(move(source))
                                .opacity(drag?.item == x.id && !dragCancelled ? 0.45 : 1)
                        } else {
                            card
                        }
                    }
                }
            }
        }
        .padding(10)
        .frame(width: columnWidth)
        .overlay(alignment: .trailing) {
            ResizeHandle(value: Binding(
                get: { columnWidth },
                set: { columnWidthOverride = $0 }), range: 220...420, key: "boardColumnWidth")
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Theme.fgMuted.opacity(0.08), in: RoundedRectangle(cornerRadius: Radius.md))
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: ColumnFrames.self,
                    value: [c.id: proxy.frame(in: .named("statusBoard"))])
            }
        }
        .overlay {
            columnStroke(highlight, hovered: drag.map { bounds[c.id]?.contains($0.point) == true } ?? false)
        }
    }

    @ViewBuilder
    private func columnStroke(_ highlight: BoardColumnHighlight, hovered: Bool) -> some View {
        let color: Color? = {
            switch highlight {
            case .idle: return nil
            case .allowed: return hovered ? Theme.interactive : Theme.interactive.opacity(0.35)
            case .current: return hovered ? Theme.fgMuted : nil
            case .blocked: return hovered ? Theme.warning : nil
            }
        }()
        if let color {
            RoundedRectangle(cornerRadius: Radius.md)
                .strokeBorder(color, lineWidth: hovered ? 2 : 1)
                .allowsHitTesting(false)
        }
    }

    private func dragPreview(_ item: PItem, drop: BoardColumnDrop, field: PField) -> some View {
        HStack(spacing: 8) {
            if !item.work.numberLabel.isEmpty {
                WorkNumberBadge(text: item.work.numberLabel)
            }
            Text(item.work.title).lineLimit(1)
            if let name = BoardDrag.targetName(drop, field: field) {
                Text("→ \(name)")
                    .foregroundStyle(Theme.interactive)
                    .lineLimit(1)
            }
        }
        .padding(10)
        .frame(width: columnWidth - 30, alignment: .leading)
        .background(Theme.bgElevated, in: RoundedRectangle(cornerRadius: Radius.lg))
        .acentShadow(.md)
    }

    private func hoveredColumn(at point: CGPoint) -> String? {
        bounds.first(where: { $0.value.contains(point) })?.key
    }

    private func scrollID(_ columnID: String) -> String {
        columnID.isEmpty ? "_unassigned" : columnID
    }

    private func beginDragSession() {
        guard !dragCancelled else { return }
        boardFocused = true
    }

    private func cancelDrag() {
        guard drag != nil else { return }
        dragCancelled = true
        stopAutoScroll()
    }

    private func endDragSession() {
        stopAutoScroll()
        boardFocused = false
    }

    private func updateAutoScroll(_ point: CGPoint) {
        let edge: CGFloat = 44
        if point.x <= edge { autoScrollDirection = -1 }
        else if point.x >= viewport.width - edge { autoScrollDirection = 1 }
        else { autoScrollDirection = 0; stopAutoScroll() }
    }

    private func updateAutoScroll(_ point: CGPoint, columns: [Column], proxy: ScrollViewProxy) {
        updateAutoScroll(point)
        guard autoScrollDirection != 0, autoScrollTask == nil, !dragCancelled else { return }
        autoScrollTask = Task { @MainActor in
            while !Task.isCancelled, autoScrollDirection != 0, !dragCancelled {
                scrollBoard(columns: columns, proxy: proxy)
                try? await Task.sleep(for: .milliseconds(180))
            }
        }
    }

    private func scrollBoard(columns: [Column], proxy: ScrollViewProxy) {
        guard autoScrollDirection != 0, !columns.isEmpty else { return }
        let visibleIDs = columns.compactMap { column -> (String, CGRect)? in
            guard let frame = bounds[column.id] else { return nil }
            return (column.id, frame)
        }
        if autoScrollDirection < 0 {
            if let target = visibleIDs.first(where: { $0.1.minX < 8 }) ?? visibleIDs.first {
                let index = columns.firstIndex(where: { $0.id == target.0 }) ?? 0
                let previous = columns[max(index - 1, 0)]
                withAnimation(.easeInOut(duration: 0.15)) { proxy.scrollTo(scrollID(previous.id), anchor: .leading) }
            }
        } else if let target = visibleIDs.last(where: { $0.1.maxX > viewport.width - 8 }) ?? visibleIDs.last {
            let index = columns.firstIndex(where: { $0.id == target.0 }) ?? (columns.count - 1)
            let next = columns[min(index + 1, columns.count - 1)]
            withAnimation(.easeInOut(duration: 0.15)) { proxy.scrollTo(scrollID(next.id), anchor: .trailing) }
        }
    }

    private func stopAutoScroll() {
        autoScrollDirection = 0
        autoScrollTask?.cancel()
        autoScrollTask = nil
    }
}

struct BoardCard: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    let project: Project
    let item: PItem
    let span: Span?
    let late: Bool

    var body: some View {
        let w = item.work
        Button { store.openProjectItem(FollowRef(project: project, item: item, span: span)) } label: {
            VStack(alignment: .leading, spacing: 6) {
                if w.kind == .hidden {
                    Label(w.title, systemImage: "lock").font(fonts.callout).foregroundStyle(Theme.fgMuted)
                    if let updated = item.updated {
                        Text(Fmt.rel(updated) + L10n.t(" 변경")).font(fonts.caption).foregroundStyle(Theme.fgMuted)
                    }
                } else {
                    BoardCardIdentityRow(work: w)
                    Text(w.title).font(fonts.body).multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if FlowChips.isVisible(work: w, span: span) {
                        FlowChips(work: w, span: span, late: late)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Radius.md))
            .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(late ? Theme.followUp : Theme.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(item.work.ref.isEmpty ? item.work.title : item.work.ref)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(boardCardAccessibilityLabel)
        .contextMenu {
            ProjectItemContextMenu(project: project, item: item, span: span, surface: .boardCard)
        }
    }

    private var boardCardAccessibilityLabel: String {
        let identity = BoardCardIdentity(item.work)
        if item.work.kind == .hidden { return item.work.title }
        return [identity.accessibilityLabel, item.work.title].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// 카드 상단: 상태 아이콘, 번호 배지, 저장소 짧은 이름.
struct BoardCardIdentityRow: View {
    @Environment(\.deskFonts) private var fonts
    let work: Work

    var body: some View {
        let identity = BoardCardIdentity(work)
        HStack(spacing: 6) {
            KindIcon(kind: work.kind).font(fonts.caption)
            if identity.showsNumber {
                WorkNumberBadge(text: identity.numberLabel)
            } else if let draft = identity.draftLabel {
                Text(draft).font(fonts.label).foregroundStyle(Theme.fgMuted)
            }
            if !identity.repoName.isEmpty {
                Text(identity.repoName)
                    .font(fonts.caption)
                    .foregroundStyle(Theme.fgMuted)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(identity.accessibilityLabel)
    }
}

/// 카드 아래 메타 정보 (여러 줄로 감긴다)
struct FlowChips: View {
    @Environment(\.deskFonts) private var fonts
    let work: Work
    let span: Span?
    let late: Bool

    static func isVisible(work: Work, span: Span?) -> Bool {
        if !ciLabel(work.ci).isEmpty { return true }
        if ["APPROVED", "CHANGES_REQUESTED", "REVIEW_REQUIRED"].contains(work.review ?? "") { return true }
        if work.state == "MERGED" || work.state == "CLOSED" { return true }
        if span != nil { return true }
        if work.kind == .issue || work.kind == .pr { return true }
        return !work.assignees.isEmpty
    }

    var body: some View {
        WrapLayout(spacing: 6) {
            CIChip(state: work.ci)
            ReviewChip(decision: work.review)
            if work.state == "MERGED" { Chip(text: L10n.t("병합됨"), tone: .ok) }
            else if work.state == "CLOSED" { Chip(text: L10n.t("닫힘")) }
            if let span {
                Text("~" + Fmt.md(span.end)).foregroundStyle(late ? Theme.followUpText : Theme.fgMuted).fontWeight(late ? .semibold : .regular)
            }
            if work.assignees.isEmpty {
                if work.kind == .issue || work.kind == .pr { Chip(text: L10n.t("담당자 없음"), tone: .warn) }
            } else {
                Text(work.assignees.map { "@" + $0 }.joined(separator: " "))
            }
        }
        .font(fonts.caption)
        .foregroundStyle(Theme.fgMuted)
    }
}

/// 간단한 줄바꿈 레이아웃
struct WrapLayout: Layout {
    var spacing: CGFloat = 6

    private func arrange(_ subviews: Subviews, width: CGFloat?, origin: CGPoint? = nil) -> CGSize {
        let limit = width ?? .infinity
        var row: [(LayoutSubview, CGSize)] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowH: CGFloat = 0, widest: CGFloat = 0
        func placeRow() {
            guard let origin else { return }
            var left = origin.x
            for (view, size) in row {
                view.place(at: CGPoint(x: left, y: origin.y + y + rowH / 2), anchor: .leading, proposal: ProposedViewSize(size))
                left += size.width + spacing
            }
        }
        for view in subviews {
            var size = view.sizeThatFits(.unspecified)
            if size.width > limit { size = view.sizeThatFits(ProposedViewSize(width: width, height: nil)) }
            if !row.isEmpty, x + size.width > limit {
                placeRow()
                row.removeAll(keepingCapacity: true)
                y += rowH + spacing
                x = 0
                rowH = 0
            }
            row.append((view, size))
            x += size.width + spacing
            rowH = max(rowH, size.height)
            widest = max(widest, x - spacing)
        }
        placeRow()
        return CGSize(width: limit.isFinite ? limit : widest, height: y + rowH)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(subviews, width: proposal.width)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        _ = arrange(subviews, width: bounds.width, origin: bounds.origin)
    }
}

// MARK: - 표

struct ProjectTableView: View {
    @Environment(\.deskFonts) private var fonts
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
            TableColumn(L10n.t("제목"), value: \.title) { r in
                HStack(spacing: 6) {
                    Text(r.title).font(fonts.body).lineLimit(1).help(r.title)
                    Chip(text: r.kind).fixedSize()
                }
                .frame(minHeight: fonts.points + 16)
            }
            .width(min: fonts.points * 14, ideal: fonts.points * 17)
            TableColumn(L10n.t("저장소"), value: \.repo) { r in
                Text(r.repo).font(fonts.callout).lineLimit(1).truncationMode(.middle).help(r.repo)
            }
            .width(min: fonts.points * 7, ideal: fonts.points * 9)
            TableColumn(L10n.t("상태"), value: \.status) { r in
                Text(r.status).font(fonts.callout).lineLimit(1).help(r.status)
            }
            .width(min: fonts.points * 5, ideal: fonts.points * 6)
            TableColumn(L10n.t("담당"), value: \.who) { r in
                Text(r.who).font(fonts.callout).lineLimit(1).help(r.who)
            }
            .width(min: fonts.points * 4, ideal: fonts.points * 4.5)
            TableColumn(L10n.t("기간"), value: \.periodSort) { r in
                Text(r.period).font(fonts.callout).foregroundStyle(r.late ? Theme.followUpText : Theme.fg)
            }
            .width(min: fonts.points * 7, ideal: fonts.points * 7.5)
            TableColumn(L10n.t("변경"), value: \.changedSort) { r in Text(r.changed).font(fonts.callout) }
            .width(min: fonts.points * 5)
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if let id = ids.first, let x = project.items.first(where: { $0.id == id }) {
                ProjectItemContextMenu(project: project, item: x,
                                       span: project.span(x, store.spanConfig(project)), surface: .tableRow)
            }
        } primaryAction: { ids in
            guard let id = ids.first, let x = project.items.first(where: { $0.id == id }) else { return }
            store.openProjectItem(FollowRef(project: project, item: x, span: project.span(x, store.spanConfig(project))))
        }
    }
}

// MARK: - 항목 상세 시트

struct ItemDetailSheet: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let ref: FollowRef

    var body: some View {
        let p = store.displayedProject(ref.project.id) ?? ref.project
        let current = p.items.first { $0.id == ref.item.id }
        let x = current ?? ref.item, w = x.work
        let cfg = store.spanConfig(p)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.sm) {
                KindIcon(kind: w.kind).font(.system(size: fonts.px(13)))
                Text(w.ref.isEmpty ? w.kind.label : w.ref)
                    .font(fonts.label).tracking(fonts.captionTracking).foregroundStyle(Theme.fgMuted)
                    .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                Spacer(minLength: Space.sm)
                Button { store.open(w.url ?? p.url) } label: { Label(L10n.t("GitHub에서 열기"), systemImage: "arrow.up.right.square") }
                    .buttonStyle(ACENTIconButtonStyle()).help(L10n.t("GitHub에서 열기"))
                Button { dismiss() } label: { Label(L10n.t("닫기"), systemImage: "xmark") }
                    .buttonStyle(ACENTIconButtonStyle()).help(L10n.t("닫기"))
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.leading, Space.xxl).padding(.trailing, Space.lg).padding(.vertical, Space.md)
            BorderLine()
            VStack(alignment: .leading, spacing: Space.xl) {
                VStack(alignment: .leading, spacing: Space.md) {
                    Text(w.title).font(fonts.title).foregroundStyle(Theme.fg)
                        .lineSpacing(BrandFont.lineSpacing(size: fonts.px(20), lineHeight: 1.3))
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                    WrapLayout {
                        if let s = w.state { Tag(text: ["OPEN": L10n.t("열림"), "CLOSED": L10n.t("닫힘"), "MERGED": L10n.t("병합됨")][s] ?? s, tone: s == "MERGED" ? .accent : (s == "OPEN" ? .outline : .muted), dot: true) }
                        CIChip(state: w.ci)
                        ReviewChip(decision: w.review)
                        if p.isLate(x, cfg), let sp = p.dueSpan(x, cfg) { Chip(text: L10n.daysOverdue(Day.between(sp.end, Day.today)), tone: .bad) }
                    }
                }
                VStack(alignment: .leading, spacing: Space.xs) {
                    Eyebrow(L10n.t("속성")).padding(.bottom, Space.xs)
                    ProjectItemProperties(project: p, item: x, current: current, dismissBeforeNavigate: true)
                }
                StatusNotice(project: p)
            }
            .padding(.horizontal, Space.xxl).padding(.vertical, Space.xl)
            BorderLine()
            HStack(spacing: Space.sm) {
                Text(L10n.projectChanged(title: p.title, relative: Fmt.rel(x.lastChange)))
                    .font(fonts.caption).foregroundStyle(Theme.fgMuted).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: Space.md)
                if w.kind == .pr {
                    Button(L10n.t("PR 상세 열기")) { store.openPull(w) }.buttonStyle(ACENTButtonStyle(.accent, size: .md))
                } else if w.kind == .issue, let repo = w.repo {
                    Button(L10n.t("이슈 상세 열기")) {
                        dismiss()
                        store.openIssues(repo: repo, issueID: w.id)
                    }
                    .buttonStyle(ACENTButtonStyle(.accent, size: .md))
                } else {
                    Button(L10n.t("GitHub에서 열기")) { store.open(w.url ?? p.url) }.buttonStyle(ACENTButtonStyle(.ghost, size: .md))
                }
            }
            .padding(.horizontal, Space.xxl).padding(.vertical, Space.lg)
            .background(Theme.bgGrayTint)
        }
        .background(Theme.bgElevated)
        .frame(width: max(480, fonts.points * 32))
        .dismissSheetOnOutsideClick(enabled: !store.isSavingStatus(ref.project.id))
    }
}

/// 프로젝트에서 연 이슈 상세. 본문·댓글과 프로젝트 필드를 한 창에서 다룬다.
struct ProjectIssueSheet: View {
    @Environment(AppStore.self) private var store
    let session: ProjectIssueSession

    var body: some View {
        HStack(spacing: 0) {
            IssueDetail(desk: session.desk, id: session.issueID, closesSheet: true)
            BorderLineVertical()
            ProjectFieldsInspector(ref: session.project)
        }
        .background(Theme.bgElevated)
        .frame(width: 1080, height: 680)
        .interactiveDismissDisabled(session.desk.saving || session.desk.relations.saving || session.desk.hasUnsavedDrafts)
        .dismissSheetOnOutsideClick(enabled: ModalOutsideClick.allowsDismiss(
            unsavedInput: session.desk.hasUnsavedDrafts,
            busy: session.desk.saving || session.desk.relations.saving
                || store.isSavingStatus(session.project.project.id)))
        .task { await session.desk.show(session.issueID) }
    }
}

/// 이슈·PR 상세 오른쪽의 프로젝트 필드 패널.
struct ProjectFieldsInspector: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    let ref: FollowRef

    var body: some View {
        let p = store.displayedProject(ref.project.id) ?? ref.project
        let current = p.items.first { $0.id == ref.item.id }
        let x = current ?? ref.item
        let state = store.inspectorState(for: ref)
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Eyebrow(L10n.t("프로젝트"))
                Text(p.title).font(fonts.headline).foregroundStyle(Theme.fg).lineLimit(2)
                Text(state.saving ? L10n.t("저장하는 중") : L10n.t("필드 변경은 GitHub에 바로 반영됩니다."))
                    .font(fonts.caption).foregroundStyle(Theme.fgMuted)
            }
            .padding(.horizontal, Space.lg).padding(.vertical, Space.md)
            BorderLine()
            ScrollView {
                VStack(alignment: .leading, spacing: Space.xs) {
                    ProjectItemProperties(project: p, item: x, current: current, dismissBeforeNavigate: false)
                    StatusNotice(project: p)
                }
                .padding(Space.lg)
            }
        }
        .frame(width: 300)
        .background(Theme.bgGrayTint)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.t("프로젝트 속성"))
    }
}

/// 상태·우선순위·날짜 등 프로젝트 필드. 기존 속성 시트와 상세 옆 패널이 같이 쓴다.
struct ProjectItemProperties: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let project: Project
    let item: PItem
    let current: PItem?
    var dismissBeforeNavigate = false

    var body: some View {
        let p = project, x = item, w = x.work
        ForEach(p.singleFields) { f in
            let isStatus = f.id == p.explicitStatus?.id
            if isStatus || f.id == p.priorityField?.id {
                let card = current.flatMap { store.fieldTarget(p, $0, f) }
                let selected = p.option(f, x)
                PropertyRow(label: isStatus ? L10n.t("상태") : L10n.t("우선순위"), icon: isStatus ? "circle.dashed" : "chart.bar") {
                    InlineMenu(text: selected?.name ?? L10n.t("미지정"), placeholder: selected == nil,
                               color: selected.map { optionColor($0.color) },
                               editable: store.canEditFields(p) && w.kind != .hidden && card != nil) {
                        ForEach(f.options) { option in
                            Button(option.name) {
                                if let card { Task { await store.changeField(card, to: option.id) } }
                            }
                            .disabled(option.id == selected?.id)
                        }
                    }
                }
            } else if let option = p.option(f, x) {
                PropertyRow(label: f.name, icon: "list.bullet") {
                    PropertyValueLabel(text: option.name, color: optionColor(option.color), editable: false)
                }
            }
        }
        ForEach(p.dateFields) { f in
            PropertyRow(label: f.name, icon: "calendar") {
                if let target = current.flatMap({ store.fieldTarget(p, $0, f) }) {
                    ProjectDateButton(target: target, name: f.name)
                } else {
                    PropertyValueLabel(text: x.dates[f.id] ?? L10n.t("미지정"), placeholder: x.dates[f.id] == nil, editable: false)
                }
            }
        }
        ForEach(p.iterationFields) { f in
            if let v = x.iters[f.id], let s = Fmt.day(v.start) {
                PropertyRow(label: f.name, icon: "arrow.triangle.2.circlepath") {
                    PropertyValueLabel(text: "\(Fmt.md(s)) – \(Fmt.md(Day.add(s, v.duration - 1)))", editable: false)
                }
            }
        }
        if w.kind != .hidden {
            PropertyRow(label: L10n.t("담당"), icon: "person") {
                PropertyValueLabel(text: w.assignees.isEmpty ? L10n.t("담당자 없음") : w.assignees.map { "@" + $0 }.joined(separator: ", "),
                                   placeholder: w.assignees.isEmpty, editable: false)
            }
        }
        if !w.labels.isEmpty {
            PropertyRow(label: L10n.t("라벨"), icon: "tag") {
                WrapLayout {
                    ForEach(w.labels, id: \.name) { Tag(text: $0.name, tone: .muted) }
                }
            }
        }
        if w.blockedBy > 0, w.kind == .issue, let repo = w.repo {
            PropertyRow(label: L10n.t("선행 이슈"), icon: "exclamationmark.octagon") {
                Button(L10n.blockedByOpen(w.blockedBy)) {
                    if dismissBeforeNavigate { dismiss() }
                    store.openIssues(repo: repo, issueID: w.id, showRelations: true)
                }
                .buttonStyle(ACENTLinkButtonStyle())
                .padding(.horizontal, Space.sm)
            }
        }
    }
}


private struct ProjectDateButton: View {
    @Environment(\.deskFonts) private var fonts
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
            PropertyValueLabel(text: target.original ?? L10n.t("날짜 설정"), placeholder: target.original == nil)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .popover(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            VStack(alignment: .leading, spacing: Space.md) {
                Text(name).font(fonts.headline).foregroundStyle(Theme.fg)
                DatePicker(name, selection: $date, displayedComponents: .date)
                    .labelsHidden().datePickerStyle(.graphical)
                HStack(spacing: Space.sm) {
                    Spacer()
                    Button(L10n.t("취소")) { editing = nil }.buttonStyle(ACENTButtonStyle(.ghost, size: .sm))
                    Button(L10n.t("저장")) {
                        guard let editing, editing == target else { return }
                        let day = Fmt.dayString(date)
                        self.editing = nil
                        Task { await store.changeField(editing, to: day) }
                    }
                    .buttonStyle(ACENTButtonStyle(.accent, size: .sm))
                    .disabled(editing != target || Fmt.dayString(date) == target.original)
                }
            }
            .padding(Space.lg)
            .modifier(DeskTypography())
        }
    }
}
