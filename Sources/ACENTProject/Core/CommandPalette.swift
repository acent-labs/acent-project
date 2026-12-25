import Foundation

/// 명령 팔레트에 올리는 이슈·PR·프로젝트 항목.
package struct CommandPaletteItem: Identifiable, Hashable {
    package init(id: String, kind: WorkKind, title: String, number: Int?, repo: String?, state: String?, updated: Date?, workID: String, followRef: FollowRef?) {
        self.id = id
        self.kind = kind
        self.title = title
        self.number = number
        self.repo = repo
        self.state = state
        self.updated = updated
        self.workID = workID
        self.followRef = followRef
    }

    package var id: String
    package var kind: WorkKind
    package var title: String
    package var number: Int?
    package var repo: String?
    package var state: String?
    package var updated: Date?
    package var workID: String
    package var followRef: FollowRef?

    package var numberLabel: String {
        if let number { return "#\(number)" }
        return kind.label
    }

    package var repoName: String {
        guard let repo else { return "" }
        return repo.split(separator: "/").last.map(String.init) ?? repo
    }

    package var isOpen: Bool {
        guard let state else { return kind == .draft }
        return state == "OPEN"
    }

    package var isClosed: Bool { state == "CLOSED" || state == "MERGED" }

    /// 같은 저장소의 같은 번호는 한 줄로 합친다. 번호가 없으면 항목 ID로 구분한다.
    package var dedupKey: String {
        if let repo, let number {
            return "\(repo.lowercased())#\(number)"
        }
        return workID
    }

    package var owner: String? {
        repo.flatMap(OrganizationFilter.owner(of:))
    }

    package static func == (lhs: CommandPaletteItem, rhs: CommandPaletteItem) -> Bool {
        lhs.id == rhs.id && lhs.dedupKey == rhs.dedupKey && lhs.title == rhs.title
            && lhs.followRef?.id == rhs.followRef?.id
    }

    package func hash(into hasher: inout Hasher) {
        hasher.combine(id)
        hasher.combine(dedupKey)
    }
}

package enum CommandPaletteQuery: Equatable {
    case empty
    /// `426`, `#426`, `acent-os#426`, `owner/repo#426`
    case number(repo: String?, digits: String)
    case text(String)
}

package enum CommandPaletteMatch: Int, Comparable {
    case exactNumber = 0
    case prefixNumber = 1
    case containsNumber = 2
    case text = 3

    package static func < (lhs: CommandPaletteMatch, rhs: CommandPaletteMatch) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

package enum CommandPalette {
    package static let recentLimit = 12

    package static func parse(_ raw: String) -> CommandPaletteQuery {
        let term = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return .empty }
        if let parsed = parseNumberQuery(term) { return parsed }
        return .text(term)
    }

    /// 불러온 이슈·PR·프로젝트 항목을 모으고 `repo#number` 중복을 합친다.
    package static func collect(
        issues: [DeskIssue] = [],
        works: [Work] = [],
        projectItems: [(project: Project, item: PItem)] = []
    ) -> [CommandPaletteItem] {
        var merged: [String: CommandPaletteItem] = [:]
        var order: [String] = []

        func absorb(_ item: CommandPaletteItem) {
            guard item.kind != .hidden else { return }
            let key = item.dedupKey
            if let existing = merged[key] {
                merged[key] = merge(existing, item)
            } else {
                merged[key] = item
                order.append(key)
            }
        }

        for issue in issues {
            absorb(item(from: issue))
        }
        for work in works {
            absorb(item(from: work))
        }
        for entry in projectItems {
            absorb(item(from: entry.item, project: entry.project))
        }
        return order.compactMap { merged[$0] }
    }

    package static func results(
        items: [CommandPaletteItem],
        query: String,
        organization: String? = nil
    ) -> [CommandPaletteItem] {
        switch parse(query) {
        case .empty:
            return recent(items, organization: organization)
        case let .number(repo, digits):
            return ranked(items, organization: organization) { item in
                matchNumber(item, repo: repo, digits: digits)
            }
        case let .text(term):
            return ranked(items, organization: organization) { item in
                matchText(item, term: term)
            }
        }
    }

    package static func recent(_ items: [CommandPaletteItem], organization: String? = nil) -> [CommandPaletteItem] {
        let sorted = items.sorted { lhs, rhs in
            let leftOrg = organizationMatch(lhs, organization)
            let rightOrg = organizationMatch(rhs, organization)
            if leftOrg != rightOrg { return leftOrg && !rightOrg }
            if lhs.isOpen != rhs.isOpen { return lhs.isOpen && !rhs.isOpen }
            let leftDate = lhs.updated ?? .distantPast
            let rightDate = rhs.updated ?? .distantPast
            if leftDate != rightDate { return leftDate > rightDate }
            return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
        }
        return Array(sorted.prefix(recentLimit))
    }

    package static func item(from issue: DeskIssue) -> CommandPaletteItem {
        CommandPaletteItem(
            id: issue.id,
            kind: .issue,
            title: issue.title,
            number: issue.number,
            repo: issue.repo,
            state: issue.state,
            updated: Fmt.date(issue.updatedAt),
            workID: issue.id,
            followRef: nil
        )
    }

    package static func item(from work: Work) -> CommandPaletteItem {
        CommandPaletteItem(
            id: work.id,
            kind: work.kind,
            title: work.title,
            number: work.number,
            repo: work.repo,
            state: work.state,
            updated: work.updated,
            workID: work.id,
            followRef: nil
        )
    }

    package static func item(from projectItem: PItem, project: Project) -> CommandPaletteItem {
        let work = projectItem.work
        return CommandPaletteItem(
            id: work.id,
            kind: work.kind,
            title: work.title,
            number: work.number,
            repo: work.repo,
            state: work.state,
            updated: work.updated ?? projectItem.updated,
            workID: work.id,
            followRef: FollowRef(project: project, item: projectItem, span: nil)
        )
    }

    // MARK: - 내부

    private static func parseNumberQuery(_ term: String) -> CommandPaletteQuery? {
        let pattern = #"^(?:([A-Za-z0-9_.-]+(?:/[A-Za-z0-9_.-]+)?)#)?#?(\d+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return nil }
        let range = NSRange(term.startIndex..<term.endIndex, in: term)
        guard let match = regex.firstMatch(in: term, range: range), match.numberOfRanges == 3 else { return nil }
        let repo: String?
        if match.range(at: 1).location != NSNotFound, let repoRange = Range(match.range(at: 1), in: term) {
            repo = String(term[repoRange])
        } else {
            repo = nil
        }
        guard let digitsRange = Range(match.range(at: 2), in: term) else { return nil }
        return .number(repo: repo, digits: String(term[digitsRange]))
    }

    private static func matchNumber(_ item: CommandPaletteItem, repo: String?, digits: String) -> CommandPaletteMatch? {
        if let repo, !repoMatches(item, repo) { return nil }
        if let number = item.number {
            let value = String(number)
            if value == digits { return .exactNumber }
            if value.hasPrefix(digits) { return .prefixNumber }
            if value.contains(digits) { return .containsNumber }
        }
        if textContains(item, digits) { return .text }
        return nil
    }

    private static func matchText(_ item: CommandPaletteItem, term: String) -> CommandPaletteMatch? {
        if let number = item.number {
            let value = String(number)
            if value == term || "#\(value)" == term { return .exactNumber }
        }
        return textContains(item, term) ? .text : nil
    }

    private static func textContains(_ item: CommandPaletteItem, _ term: String) -> Bool {
        var parts = [item.title, item.repo ?? "", item.repoName, item.numberLabel]
        if let number = item.number { parts.append(String(number)) }
        if let repo = item.repo, let number = item.number {
            parts.append("\(repo)#\(number)")
            parts.append("\(item.repoName)#\(number)")
        }
        return parts.joined(separator: " ").localizedCaseInsensitiveContains(term)
    }

    private static func repoMatches(_ item: CommandPaletteItem, _ queryRepo: String) -> Bool {
        guard let repo = item.repo else { return false }
        if repo.caseInsensitiveCompare(queryRepo) == .orderedSame { return true }
        return item.repoName.caseInsensitiveCompare(queryRepo) == .orderedSame
    }

    private static func ranked(
        _ items: [CommandPaletteItem],
        organization: String?,
        match: (CommandPaletteItem) -> CommandPaletteMatch?
    ) -> [CommandPaletteItem] {
        items.compactMap { item -> (CommandPaletteItem, CommandPaletteMatch)? in
            guard let rank = match(item) else { return nil }
            return (item, rank)
        }
        .sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 < rhs.1 }
            let leftOrg = organizationMatch(lhs.0, organization)
            let rightOrg = organizationMatch(rhs.0, organization)
            if leftOrg != rightOrg { return leftOrg && !rightOrg }
            if lhs.0.isOpen != rhs.0.isOpen { return lhs.0.isOpen && !rhs.0.isOpen }
            let leftNumber = lhs.0.number ?? Int.max
            let rightNumber = rhs.0.number ?? Int.max
            if leftNumber != rightNumber { return leftNumber < rightNumber }
            return lhs.0.title.localizedCaseInsensitiveCompare(rhs.0.title) == .orderedAscending
        }
        .map(\.0)
    }

    private static func organizationMatch(_ item: CommandPaletteItem, _ organization: String?) -> Bool {
        guard let organization else { return true }
        return item.owner == organization
    }

    private static func merge(_ current: CommandPaletteItem, _ incoming: CommandPaletteItem) -> CommandPaletteItem {
        var kept = current
        if kept.followRef == nil { kept.followRef = incoming.followRef }
        if kept.state == nil { kept.state = incoming.state }
        if kept.updated == nil || (incoming.updated ?? .distantPast) > (kept.updated ?? .distantPast) {
            kept.updated = incoming.updated ?? kept.updated
        }
        if kept.repo == nil { kept.repo = incoming.repo }
        if kept.number == nil { kept.number = incoming.number }
        if kept.title.isEmpty { kept.title = incoming.title }
        if kept.kind == .draft, incoming.kind == .issue || incoming.kind == .pr {
            kept.kind = incoming.kind
        }
        if kept.workID.isEmpty { kept.workID = incoming.workID }
        return kept
    }
}
