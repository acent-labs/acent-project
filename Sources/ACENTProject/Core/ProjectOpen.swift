import Foundation

/// 사이드바·홈에서 프로젝트를 열 때의 상태 전환 (#110).
/// 같은 보기·같은 화면이면 저장 값을 다시 쓰지 않아 불필요한 재렌더를 막는다.
enum ProjectOpen {
    struct Snapshot: Equatable {
        var section: AppSection?
        var modes: [String: ProjectMode]
    }

    struct Change: Equatable {
        var modeChanged: Bool
        var sectionChanged: Bool
        var snapshot: Snapshot

        var changed: Bool { modeChanged || sectionChanged }
    }

    /// 저장된 보기가 없으면 보드를 연다.
    static func resolvedMode(stored: ProjectMode?) -> ProjectMode {
        stored ?? .board
    }

    /// 보기를 먼저 맞춘 뒤 화면을 옮긴다. 프로젝트 뷰가 처음 그려질 때 보드가 잠깐 보이지 않게 한다.
    static func apply(id: String, mode: ProjectMode, to snapshot: Snapshot) -> Change {
        var next = snapshot
        let modeChanged = next.modes[id] != mode
        if modeChanged { next.modes[id] = mode }
        let destination = AppSection.project(id)
        let sectionChanged = next.section != destination
        if sectionChanged { next.section = destination }
        return Change(modeChanged: modeChanged, sectionChanged: sectionChanged, snapshot: next)
    }
}

/// 같은 입력으로 파생 값을 다시 계산하지 않는다 (#110).
struct MemoizedValue<Key: Equatable, Value> {
    private var key: Key?
    private var value: Value?

    mutating func value(for key: Key, compute: () -> Value) -> Value {
        if self.key == key, let value { return value }
        let computed = compute()
        self.key = key
        self.value = computed
        return computed
    }
}

/// 팔로업 집계 캐시 키. 항목을 다시 훑지 않고 입력만 비교한다.
struct FollowupsCacheKey: Equatable {
    var projects: [String]
    var loadedAt: [String: Date]
    var itemCounts: [String: Int]
    var errors: [String]
    var spanPrefs: [String: String]
    var day: Date
    /// 14일 정체 판정이 분에 한 번은 다시 계산되게 한다.
    var staleMinute: Int

    static func make(projects: [ProjectSummary]?, cache: [String: Project], errors: [String: String],
                     spanPrefs: [String: String], now: Date = Date()) -> FollowupsCacheKey {
        FollowupsCacheKey(
            projects: (projects ?? []).map { "\($0.id):\($0.closed ? 1 : 0)" },
            loadedAt: cache.mapValues(\.loadedAt),
            itemCounts: cache.mapValues(\.items.count),
            errors: errors.keys.sorted(),
            spanPrefs: spanPrefs,
            day: Day.today,
            staleMinute: Int(now.timeIntervalSince1970 / 60)
        )
    }
}

/// 사이드바 프로젝트 목록 캐시 키.
struct SidebarProjectsCacheKey: Equatable {
    var projects: [String]
    var filter: OrganizationFilter
    var order: [String]
    var hidden: [String]
    var showHidden: Bool

    static func make(projects: [ProjectSummary]?, filter: OrganizationFilter, order: [String],
                     hidden: [String] = [], showHidden: Bool = false) -> SidebarProjectsCacheKey {
        SidebarProjectsCacheKey(
            projects: (projects ?? []).map { "\($0.id):\($0.closed ? 1 : 0):\($0.owner):\($0.title)" },
            filter: filter,
            order: order,
            hidden: hidden,
            showHidden: showHidden
        )
    }
}

enum SidebarProjects {
    /// 조직 필터를 적용한 뒤 저장한 사이드바 순서로 열린 프로젝트를 정렬한다.
    /// 숨긴 프로젝트는 기본으로 빼고, [숨긴 프로젝트 보기]를 켜면 같은 순서에 다시 넣는다.
    static func orderedOpen(projects: [ProjectSummary], filter: OrganizationFilter, savedOrder: [String],
                            hiddenIDs: [String] = [], showHidden: Bool = false) -> [ProjectSummary] {
        let hidden = Set(hiddenIDs)
        let visible = projects.filter {
            OrganizationFilter.matches(filter, owner: $0.owner) && !$0.closed && (showHidden || !hidden.contains($0.id))
        }
        let allOpen = projects.filter { !$0.closed }.map(\.id)
        let order = SidebarOrder.restore(saved: savedOrder, current: allOpen)
        let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })
        return visible.sorted { (rank[$0.id] ?? .max) < (rank[$1.id] ?? .max) }
    }
}
