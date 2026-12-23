import Foundation

/// 간트·기한 계산에 쓰는 기간 기준.
enum SpanConfig: Hashable {
    case dates(start: PField?, end: PField?)
    case iteration(PField)

    /// UserDefaults 저장용 문자열 ("d:<시작>|<종료>" 또는 "it:<필드>")
    var key: String {
        switch self {
        case let .dates(a, b): return "d:\(a?.id ?? "")|\(b?.id ?? "")"
        case let .iteration(f): return "it:\(f.id)"
        }
    }
}

struct Span: Hashable {
    let start: Date
    let end: Date
}

private let doneWords = ["done", "완료", "closed", "shipped", "종료", "released", "merged"]

extension Project {
    var singleFields: [PField] { fields.filter { $0.dataType == "SINGLE_SELECT" } }
    var dateFields: [PField] { fields.filter { $0.dataType == "DATE" } }
    var iterationFields: [PField] { fields.filter { $0.dataType == "ITERATION" } }

    var explicitStatus: PField? {
        let matches = singleFields.filter { $0.name.lowercased() == "status" || $0.name == "상태" }
        return matches.count == 1 ? matches.first : nil
    }

    var statusField: PField? {
        explicitStatus ?? singleFields.first { $0.name.contains("상태") } ?? singleFields.first
    }

    var priorityField: PField? {
        let matches = singleFields.filter { ["priority", "우선순위", "우선 순위"].contains($0.name.lowercased()) }
        return matches.count == 1 ? matches.first : nil
    }

    func dueSpan(_ item: PItem, _ config: SpanConfig?) -> Span? {
        if case let .dates(_, end) = config {
            guard let end, let due = item.dates[end.id].flatMap(Fmt.day) else { return nil }
            let name = end.name.lowercased()
            if name.contains("시작") || name.contains("start") { return nil }
            return Span(start: span(item, config)?.start ?? due, end: due)
        }
        return span(item, config)
    }

    func field(_ id: String?) -> PField? {
        guard let id else { return nil }
        return fields.first { $0.id == id }
    }

    /// 사용자가 고른 기준이 있으면 그것, 없으면 이름으로 추정 (Start/Target date 등).
    func spanConfig(_ pref: String?) -> SpanConfig? {
        let ds = dateFields, its = iterationFields
        if let pref {
            if pref.hasPrefix("it:"), let f = its.first(where: { "it:" + $0.id == pref }) { return .iteration(f) }
            if pref.hasPrefix("d:") {
                let parts = pref.dropFirst(2).split(separator: "|", omittingEmptySubsequences: false).map(String.init)
                let a = ds.first { $0.id == parts.first }
                let b = ds.first { $0.id == (parts.count > 1 ? parts[1] : "") }
                if a != nil || b != nil { return .dates(start: a, end: b) }
            }
        }
        let st = ds.first { let n = $0.name.lowercased(); return n.contains("start") || n.contains("시작") }
        let en = ds.first { f in
            let n = f.name.lowercased()
            return ["target", "end", "due", "마감", "종료", "목표"].contains { n.contains($0) }
        }
        if let en { return .dates(start: st ?? en, end: en) }
        if let it = its.first { return .iteration(it) }
        if let st { return .dates(start: st, end: st) }
        if let first = ds.first { return .dates(start: first, end: ds.count > 1 ? ds[1] : first) }
        return nil
    }

    func span(_ x: PItem, _ cfg: SpanConfig?) -> Span? {
        guard let cfg else { return nil }
        switch cfg {
        case let .iteration(f):
            guard let v = x.iters[f.id], let s = Fmt.day(v.start) else { return nil }
            return Span(start: s, end: Day.add(s, max(v.duration - 1, 0)))
        case let .dates(a, b):
            let av = a.flatMap { x.dates[$0.id] }, bv = b.flatMap { x.dates[$0.id] }
            guard let s = Fmt.day(av ?? bv), let e = Fmt.day(bv ?? av) else { return nil }
            return e < s ? Span(start: e, end: s) : Span(start: s, end: e)
        }
    }

    func option(_ f: PField?, _ x: PItem) -> OptionNode? {
        guard let f, let oid = x.single[f.id] else { return nil }
        return f.options.first { $0.id == oid }
    }

    func optionName(_ f: PField?, _ x: PItem) -> String { option(f, x)?.name ?? "" }

    func isDone(_ x: PItem) -> Bool {
        if x.work.isClosed { return true }
        guard let name = option(explicitStatus, x)?.name.lowercased() else { return false }
        return doneWords.contains(name) || ["complete", "completed", "작업 완료"].contains(name)
    }

    func isLate(_ x: PItem, _ cfg: SpanConfig?) -> Bool {
        guard !isDone(x), let sp = dueSpan(x, cfg) else { return false }
        return sp.end < Day.today
    }

    var assignees: [String] { Array(Set(items.flatMap(\.work.assignees))).sorted() }
    var itemRepos: [String] { Array(Set(items.compactMap(\.work.repo))).sorted() }
}

/// 프로젝트 화면(보드·표·간트·인사이트)이 함께 쓰는 저장소·담당자·검색 조건.
enum ProjectViewFilter {
    static let draftKey = "_draft"
    static let noneKey = "_none"

    static func isSearching(_ search: String) -> Bool {
        !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func items(_ items: [PItem], repo: String, assignee: String, search: String) -> [PItem] {
        items.filter { matches($0, repo: repo, assignee: assignee, search: search) }
    }

    static func matches(_ item: PItem, repo: String, assignee: String, search: String) -> Bool {
        let repoOK = repo.isEmpty || item.work.repo == repo || (repo == draftKey && item.work.kind == .draft)
        let whoOK = assignee.isEmpty || (assignee == noneKey
            ? item.work.kind != .hidden && item.work.assignees.isEmpty
            : item.work.assignees.contains(assignee))
        return repoOK && whoOK && matchesSearch(item, search)
    }

    /// 제목, `#번호`, 저장소 이름(전체·짧은 이름)으로 찾는다.
    static func matchesSearch(_ item: PItem, _ search: String) -> Bool {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return true }
        let work = item.work
        var parts = [work.title, work.repo ?? "", work.ref, work.shortRef]
        if let repo = work.repo, let name = repo.split(separator: "/").last {
            parts.append(String(name))
        }
        if let number = work.number {
            parts.append("#\(number)")
            parts.append("\(number)")
        }
        return parts.joined(separator: " ").localizedCaseInsensitiveContains(term)
    }
}

/// 간트에서 날짜 없는 항목을 보여 주는 규칙. 검색 중에는 자르지 않는다.
enum GanttUndatedDisplay {
    static let previewLimit = 30

    static func split(_ items: [PItem], project: Project, config: SpanConfig) -> (dated: [PItem], undated: [PItem]) {
        var dated: [PItem] = []
        var undated: [PItem] = []
        for item in items {
            if project.span(item, config) != nil { dated.append(item) }
            else { undated.append(item) }
        }
        return (dated, undated)
    }

    static func visible(_ undated: [PItem], searching: Bool, expanded: Bool) -> [PItem] {
        if searching || expanded || undated.count <= previewLimit { return undated }
        return Array(undated.prefix(previewLimit))
    }

    static func remaining(_ undated: [PItem], searching: Bool, expanded: Bool) -> Int {
        undated.count - visible(undated, searching: searching, expanded: expanded).count
    }

    static func headerCount(bars: Int, undated: Int) -> String {
        L10n.barsAndUndated(bars: bars, undated: undated)
    }
}

struct FollowRef: Identifiable, Hashable {
    let project: Project
    let item: PItem
    let span: Span?
    var id: String { project.id + "/" + item.id }

    static func == (a: FollowRef, b: FollowRef) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct Followups {
    var late: [FollowRef] = []
    var soon: [FollowRef] = []
    var noOwner: [FollowRef] = []
    var stale: [FollowRef] = []
}
