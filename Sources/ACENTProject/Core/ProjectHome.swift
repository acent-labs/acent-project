import Foundation
import Observation

enum HomeMetric: String, CaseIterable, Codable, Identifiable {
    case open = "미완료"
    case active = "진행 중"
    case blocked = "막힘"
    case late = "기한 초과"
    case soon = "7일 내 마감"
    case review = "리뷰 대기"
    case high = "P0 · P1"
    case unassigned = "담당자 없음"
    case stale = "7일간 변경 없음"
    case changed = "확인 후 변경"
    case done = "완료"
    case all = "전체"

    var id: Self { self }
}

struct HomeCard: Identifiable {
    let ref: FollowRef
    let status: String
    let priority: String
    let metrics: Set<HomeMetric>
    let due: Date?

    var id: String { ref.id }
    var work: Work { ref.item.work }

    init(project: Project, item: PItem, config: SpanConfig?, checked: Date?, today: Date) {
        let span = project.dueSpan(item, config)
        ref = FollowRef(project: project, item: item, span: span)
        due = span?.end
        status = project.optionName(project.explicitStatus, item)
        priority = project.optionName(project.priorityField, item)
        let work = item.work
        let state = status.lowercased().trimmingCharacters(in: .whitespaces)
        var values: Set<HomeMetric> = [.all]
        if let checked, let updated = item.lastChange, updated > checked { values.insert(.changed) }
        if project.isDone(item) {
            values.insert(.done)
        } else {
            values.insert(.open)
            if ["in progress", "doing", "진행 중", "진행중", "작업 중"].contains(state) { values.insert(.active) }
            if work.blockedBy > 0 || ["blocked", "막힘", "차단됨"].contains(state) ||
                work.labels.contains(where: { $0.name.lowercased() == "blocked" }) {
                values.insert(.blocked)
            }
            if ["in review", "review", "리뷰 대기", "검토 중"].contains(state) ||
                (work.kind == .pr && !work.isDraft && work.review == "REVIEW_REQUIRED") {
                values.insert(.review)
            }
            if let due {
                if due < today { values.insert(.late) }
                else if due <= Day.add(today, 7) { values.insert(.soon) }
            }
            let rank = priority.uppercased().prefix { $0.isLetter || $0.isNumber }
            if rank == "P0" || rank == "P1" { values.insert(.high) }
            if (work.kind == .issue || work.kind == .pr) && work.assignees.isEmpty {
                values.insert(.unassigned)
            }
            if let updated = item.lastChange, Day.between(updated, today) >= 7 { values.insert(.stale) }
        }
        metrics = values
    }
}

struct HomeProject: Identifiable {
    let project: Project
    let cards: [HomeCard]
    let counts: [HomeMetric: Int]
    let hidden: Int
    var id: String { project.id }
    var canReview: Bool { hidden == 0 && !project.cardAccess.isPartial }

    init(_ project: Project, config: SpanConfig?, checked: Date?, today: Date = Day.today) {
        self.project = project
        cards = project.items.filter { $0.work.kind != .hidden }.map {
            HomeCard(project: project, item: $0, config: config, checked: checked, today: today)
        }
        hidden = project.items.count - cards.count
        counts = cards.reduce(into: [:]) { result, card in
            for metric in card.metrics { result[metric, default: 0] += 1 }
        }
    }

    func count(_ metric: HomeMetric) -> Int { counts[metric, default: 0] }
}

struct RepositoryRename: Equatable {
    static let nodeID = "R_kgDOWSmMLQ"
    let current: String

    init?(repositories: [Repo]) {
        let matches = repositories.filter { UpdatePolicy.repositories.contains($0.nwo.lowercased()) }
        guard matches.count == 1, let repo = matches.first, repo.id == Self.nodeID else { return nil }
        current = repo.nwo
    }

    func resolve(_ value: String) -> String {
        UpdatePolicy.repositories.contains(value.lowercased()) ? current : value
    }
}

struct HomeFilter: Codable, Equatable {
    var projectID = ""
    var metric: HomeMetric = .open
    var repo = ""
    var assignee = ""
    var priority = ""
    var search = ""
    var pinnedOnly = false

    func matches(_ card: HomeCard, pins: Set<String>) -> Bool {
        let project = card.ref.project
        guard card.metrics.contains(metric),
              !pinnedOnly || pins.contains(project.id),
              projectID.isEmpty || projectID == project.id,
              repo.isEmpty || repo == card.work.repo,
              assignee.isEmpty || card.work.assignees.contains(assignee),
              priority.isEmpty || priority == card.priority else { return false }
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || "\(project.title) \(card.work.ref) \(card.work.title)".localizedCaseInsensitiveContains(term)
    }
}

struct SavedHomeView: Identifiable, Codable {
    let id: UUID
    let name: String
    let filter: HomeFilter
}

@MainActor
@Observable
final class HomePreferences {
    private struct Settings: Codable {
        var pins = Set<String>()
        var views: [SavedHomeView] = []
        var checked: [String: Date] = [:]
    }

    private let defaults: UserDefaults
    private let key: String?
    private var settings: Settings {
        didSet {
            if let key, let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: key) }
        }
    }

    var filter = HomeFilter()
    var showWork = false

    init(account: String = "", defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let key = account.isEmpty ? nil : "projectHome.\(account.lowercased())"
        self.key = key
        settings = key.flatMap { defaults.data(forKey: $0) }
            .flatMap { try? JSONDecoder().decode(Settings.self, from: $0) } ?? Settings()
    }

    var pins: Set<String> { settings.pins }
    private(set) var repositoryRename: RepositoryRename?

    func reconcileRepositories(_ repositories: [Repo]) {
        repositoryRename = RepositoryRename(repositories: repositories)
        if let repositoryRename { filter.repo = repositoryRename.resolve(filter.repo) }
    }

    var views: [SavedHomeView] {
        guard let repositoryRename else { return settings.views }
        return settings.views.map { saved in
            var value = saved.filter
            value.repo = repositoryRename.resolve(value.repo)
            return SavedHomeView(id: saved.id, name: saved.name, filter: value)
        }
    }
    var checked: [String: Date] { settings.checked }

    func togglePin(_ id: String) {
        if !settings.pins.insert(id).inserted { settings.pins.remove(id) }
    }

    func review(_ rows: [HomeProject]) {
        var checked = settings.checked
        for row in rows where row.canReview { checked[row.id] = row.project.loadedAt }
        settings.checked = checked
    }

    func save(name: String) {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !views.contains(where: { $0.name == value }) else { return }
        settings.views.append(SavedHomeView(id: UUID(), name: value, filter: filter))
    }

    func remove(_ id: UUID) {
        settings.views.removeAll { $0.id == id }
    }

    /// 저장한 보기 이름을 바꾼다. 빈 이름과 다른 보기와 같은 이름은 받지 않는다.
    func rename(_ id: UUID, to name: String) {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty,
              !settings.views.contains(where: { $0.id != id && $0.name == value }),
              let index = settings.views.firstIndex(where: { $0.id == id }) else { return }
        let current = settings.views[index]
        settings.views[index] = SavedHomeView(id: current.id, name: value, filter: current.filter)
    }

    /// 저장한 보기를 한 칸 위(-1) 또는 아래(+1)로 옮긴다.
    func moveView(_ id: UUID, by offset: Int) {
        let ids = settings.views.map(\.id)
        guard let from = ids.firstIndex(of: id) else { return }
        let to = from + offset
        guard ids.indices.contains(to) else { return }
        reorderViews(SidebarOrder.move(ids.map(\.uuidString), from: from, to: to))
    }

    /// 저장한 보기 순서를 바꾸고 계정별 UserDefaults에 남긴다.
    func moveView(id: UUID, onto destinationID: UUID) {
        let ids = settings.views.map(\.id.uuidString)
        guard let from = ids.firstIndex(of: id.uuidString),
              let to = ids.firstIndex(of: destinationID.uuidString) else { return }
        reorderViews(SidebarOrder.move(ids, from: from, to: to))
    }

    func reorderViews(_ ids: [String]) {
        let restored = SidebarOrder.restore(saved: ids, current: settings.views.map(\.id.uuidString))
        let map = Dictionary(uniqueKeysWithValues: settings.views.map { ($0.id.uuidString, $0) })
        settings.views = restored.compactMap { map[$0] }
    }

    func open(_ value: HomeFilter) {
        filter = value
        if let repositoryRename { filter.repo = repositoryRename.resolve(value.repo) }
        showWork = true
    }
}

extension AppStore {
    var homeProjects: [HomeProject] {
        let checked = home.checked
        return (projects ?? []).compactMap { summary -> HomeProject? in
            guard OrganizationFilter.matches(organizationFilter, owner: summary.owner),
                  !summary.closed, projectErrors[summary.id] == nil,
                  let project = displayedProject(summary.id), !project.closed else { return nil }
            return HomeProject(project, config: spanConfig(project), checked: checked[project.id])
        }
    }

    var homeWarnings: [String] {
        var result: [String] = []
        var seen = Set<String>()
        for message in projectMessages where !LoadWarning.isAccessRestriction(message) && seen.insert(message).inserted {
            result.append(message)
        }
        for summary in projects ?? [] where !summary.closed {
            if let error = projectErrors[summary.id] {
                result.append(L10n.excludedFromTotals(title: summary.title, error: error))
            } else if let project = projectCache[summary.id],
                      let notice = project.cardAccess.notice(for: project.items) {
                result.append("\(summary.title) · \(notice)")
            }
        }
        return result
    }
}
