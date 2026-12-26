import Foundation

/// 계정별 작업 공간 캐시. 토큰·자격 증명은 넣지 않는다.
package struct WorkspaceCache: Codable, Equatable {
    package var schemaVersion: Int
    package var login: String
    package var displayName: String?
    package var avatarURL: URL?
    package var authLabel: String
    package var scopes: [String]?
    package var orgs: [CachedOrg]
    package var projects: [CachedProjectSummary]
    package var repos: [CachedRepo]
    package var dashboard: CachedDashboard?
    package var boards: [CachedProject]
    package var boardOrder: [String]
    package var issues: CachedIssuePage?
    package var section: String?
    package var savedAt: Date

    package init(schemaVersion: Int = WorkspaceCacheStore.schemaVersion, login: String,
                 displayName: String? = nil, avatarURL: URL? = nil, authLabel: String = "",
                 scopes: [String]? = nil, orgs: [CachedOrg] = [], projects: [CachedProjectSummary] = [],
                 repos: [CachedRepo] = [], dashboard: CachedDashboard? = nil, boards: [CachedProject] = [],
                 boardOrder: [String] = [], issues: CachedIssuePage? = nil, section: String? = nil,
                 savedAt: Date = Date()) {
        self.schemaVersion = schemaVersion
        self.login = login
        self.displayName = displayName
        self.avatarURL = avatarURL
        self.authLabel = authLabel
        self.scopes = scopes
        self.orgs = orgs
        self.projects = projects
        self.repos = repos
        self.dashboard = dashboard
        self.boards = boards
        self.boardOrder = boardOrder
        self.issues = issues
        self.section = section
        self.savedAt = savedAt
    }
}

package struct CachedOrg: Codable, Equatable {
    package var id: String
    package var login: String
    package init(_ org: OrgNode) { id = org.id; login = org.login }
    package var node: OrgNode { OrgNode(id: id, login: login) }
}

package struct CachedProjectSummary: Codable, Equatable {
    package var id: String
    package var number: Int
    package var title: String
    package var desc: String
    package var url: URL?
    package var closed: Bool
    package var updated: Date?
    package var itemCount: Int
    package var repos: [String]
    package var owner: String

    package init(_ project: ProjectSummary) {
        id = project.id
        number = project.number
        title = project.title
        desc = project.desc
        url = project.url
        closed = project.closed
        updated = project.updated
        itemCount = project.itemCount
        repos = project.repos
        owner = project.owner
    }

    package var summary: ProjectSummary {
        ProjectSummary(id: id, number: number, title: title, desc: desc, url: url, closed: closed,
                       updated: updated, itemCount: itemCount, repos: repos, owner: owner)
    }
}

package struct CachedRepo: Codable, Equatable {
    package var canCreateIssue: Bool
    package var id: String
    package var name: String
    package var nwo: String
    package var owner: String
    package var desc: String
    package var url: URL?
    package var isPrivate: Bool
    package var isArchived: Bool
    package var isFork: Bool
    package var stars: Int
    package var pushed: Date?
    package var language: String?
    package var branch: String?
    package var ci: String?
    package var openIssues: Int
    package var openPRs: Int
    package var topics: [String]

    package init(_ repo: Repo) {
        canCreateIssue = repo.canCreateIssue
        id = repo.id
        name = repo.name
        nwo = repo.nwo
        owner = repo.owner
        desc = repo.desc
        url = repo.url
        isPrivate = repo.isPrivate
        isArchived = repo.isArchived
        isFork = repo.isFork
        stars = repo.stars
        pushed = repo.pushed
        language = repo.language
        branch = repo.branch
        ci = repo.ci
        openIssues = repo.openIssues
        openPRs = repo.openPRs
        topics = repo.topics
    }

    package var repo: Repo {
        Repo(canCreateIssue: canCreateIssue, id: id, name: name, nwo: nwo, owner: owner, desc: desc, url: url,
             isPrivate: isPrivate, isArchived: isArchived, isFork: isFork, stars: stars, pushed: pushed,
             language: language, branch: branch, ci: ci, openIssues: openIssues, openPRs: openPRs, topics: topics)
    }
}

package struct CachedLabel: Codable, Equatable {
    package var name: String
    package var color: String
    package init(_ label: LabelNode) { name = label.name; color = label.color }
    package var node: LabelNode { LabelNode(name: name, color: color) }
}

package struct CachedWork: Codable, Equatable {
    package var id: String
    package var kind: String
    package var title: String
    package var number: Int?
    package var url: URL?
    package var state: String?
    package var repo: String?
    package var updated: Date?
    package var author: String?
    package var blockedBy: Int
    package var isDraft: Bool
    package var review: String?
    package var ci: String?
    package var mergeable: String?
    package var head: String?
    package var base: String?
    package var additions: Int?
    package var deletions: Int?
    package var assignees: [String]
    package var labels: [CachedLabel]
    package var comments: Int?

    package init(_ work: Work) {
        id = work.id
        kind = work.kind.rawValue
        title = work.title
        number = work.number
        url = work.url
        state = work.state
        repo = work.repo
        updated = work.updated
        author = work.author
        blockedBy = work.blockedBy
        isDraft = work.isDraft
        review = work.review
        ci = work.ci
        mergeable = work.mergeable
        head = work.head
        base = work.base
        additions = work.additions
        deletions = work.deletions
        assignees = work.assignees
        labels = work.labels.map(CachedLabel.init)
        comments = work.comments
    }

    package var work: Work {
        var value = Work(placeholder: id, title: title, kind: WorkKind(rawValue: kind) ?? .hidden)
        value.number = number
        value.url = url
        value.state = state
        value.repo = repo
        value.updated = updated
        value.author = author
        value.blockedBy = blockedBy
        value.isDraft = isDraft
        value.review = review
        value.ci = ci
        value.mergeable = mergeable
        value.head = head
        value.base = base
        value.additions = additions
        value.deletions = deletions
        value.assignees = assignees
        value.labels = labels.map(\.node)
        value.comments = comments
        return value
    }
}

package struct CachedSearchResult: Codable, Equatable {
    package var count: Int
    package var items: [CachedWork]
    package init(_ result: SearchResult) {
        count = result.count
        items = result.items.map(CachedWork.init)
    }
    package var result: SearchResult { SearchResult(count: count, items: items.map(\.work)) }
}

package struct CachedDashboard: Codable, Equatable {
    package var review: CachedSearchResult
    package var mine: CachedSearchResult
    package var assigned: CachedSearchResult
    package init(_ dashboard: Dashboard) {
        review = CachedSearchResult(dashboard.review)
        mine = CachedSearchResult(dashboard.mine)
        assigned = CachedSearchResult(dashboard.assigned)
    }
    package var dashboard: Dashboard {
        Dashboard(review: review.result, mine: mine.result, assigned: assigned.result)
    }
}

package struct CachedOption: Codable, Equatable {
    package var id: String
    package var name: String
    package var color: String?
    package init(_ option: OptionNode) { id = option.id; name = option.name; color = option.color }
    package var node: OptionNode { OptionNode(id: id, name: name, color: color) }
}

package struct CachedField: Codable, Equatable {
    package var id: String
    package var name: String
    package var dataType: String
    package var options: [CachedOption]
    package var iterations: [CachedOption]
    package init(_ field: PField) {
        id = field.id
        name = field.name
        dataType = field.dataType
        options = field.options.map(CachedOption.init)
        iterations = field.iterations.map(CachedOption.init)
    }
    package var field: PField {
        PField(id: id, name: name, dataType: dataType, options: options.map(\.node), iterations: iterations.map(\.node))
    }
}

package struct CachedIter: Codable, Equatable {
    package var start: String
    package var duration: Int
    package init(_ value: IterValue) { start = value.start; duration = value.duration }
    package var value: IterValue { IterValue(start: start, duration: duration) }
}

package struct CachedItem: Codable, Equatable {
    package var id: String
    package var type: String
    package var work: CachedWork
    package var updated: Date?
    package var single: [String: String]
    package var dates: [String: String]
    package var iters: [String: CachedIter]
    package var texts: [String: String]
    package var numbers: [String: Double]
    package var iterationIDs: [String: String]

    package init(_ item: PItem) {
        id = item.id
        type = item.type
        work = CachedWork(item.work)
        updated = item.updated
        single = item.single
        dates = item.dates
        iters = item.iters.mapValues(CachedIter.init)
        texts = item.texts
        numbers = item.numbers
        iterationIDs = item.iterationIDs
    }

    package var item: PItem {
        PItem(id: id, type: type, work: work.work, updated: updated, single: single, dates: dates,
              iters: iters.mapValues(\.value), texts: texts, numbers: numbers, iterationIDs: iterationIDs)
    }
}

package struct CachedCardAccess: Codable, Equatable {
    package var restricted: [String]
    package var details: [String]
    package var unavailable: [String]
    package init(_ access: ProjectCardAccess) {
        restricted = Array(access.restricted).sorted()
        details = access.details.map(\.rawValue).sorted()
        unavailable = Array(access.unavailable).sorted()
    }
    package var access: ProjectCardAccess {
        ProjectCardAccess(restricted: Set(restricted),
                          details: Set(details.compactMap(ProjectCardAccess.Detail.init(rawValue:))),
                          unavailable: Set(unavailable))
    }
}

package struct CachedProject: Codable, Equatable {
    package var id: String
    package var number: Int
    package var title: String
    package var desc: String
    package var url: URL?
    package var closed: Bool
    package var owner: String
    package var repos: [String]
    package var fields: [CachedField]
    package var items: [CachedItem]
    package var viewerCanUpdate: Bool
    package var loadedAt: Date
    package var cardAccess: CachedCardAccess

    package init(_ project: Project) {
        id = project.id
        number = project.number
        title = project.title
        desc = project.desc
        url = project.url
        closed = project.closed
        owner = project.owner
        repos = project.repos
        fields = project.fields.map(CachedField.init)
        items = project.items.map(CachedItem.init)
        viewerCanUpdate = project.viewerCanUpdate
        loadedAt = project.loadedAt
        cardAccess = CachedCardAccess(project.cardAccess)
    }

    package var project: Project {
        Project(id: id, number: number, title: title, desc: desc, url: url, closed: closed, owner: owner,
                repos: repos, fields: fields.map(\.field), items: items.map(\.item),
                viewerCanUpdate: viewerCanUpdate, loadedAt: loadedAt, cardAccess: cardAccess.access)
    }
}

package struct CachedIssueOption: Codable, Equatable {
    package var id: String
    package var name: String
    package var color: String?
    package init(_ option: IssueOption) { id = option.id; name = option.name; color = option.color }
    package var option: IssueOption { IssueOption(id: id, name: name, color: color) }
}

package struct CachedIssue: Codable, Equatable {
    package var id: String
    package var parentID: String?
    package var repositoryID: String
    package var repo: String
    package var archived: Bool
    package var permission: String?
    package var number: Int
    package var title: String
    package var body: String?
    package var url: URL
    package var state: String
    package var updatedAt: String
    package var author: String?
    package var labels: [CachedIssueOption]
    package var assignees: [CachedIssueOption]
    package var milestone: CachedIssueOption?
    package var comments: Int
    package var locked: Bool
    package var viewerCanUpdate: Bool
    package var viewerCanAssign: Bool
    package var viewerCanLabel: Bool
    package var viewerCanSetMilestone: Bool
    package var viewerCanClose: Bool
    package var viewerCanReopen: Bool

    package init(_ issue: DeskIssue) {
        id = issue.id
        parentID = issue.createdParent?.id
        repositoryID = issue.repository.id
        repo = issue.repository.nameWithOwner
        archived = issue.repository.isArchived
        permission = issue.repository.viewerPermission
        number = issue.number
        title = issue.title
        body = issue.body
        url = issue.url
        state = issue.state
        updatedAt = issue.updatedAt
        author = issue.author?.login
        labels = issue.labels.list.map(CachedIssueOption.init)
        assignees = issue.assignees.list.map(CachedIssueOption.init)
        milestone = issue.milestone.map(CachedIssueOption.init)
        comments = issue.comments.totalCount
        locked = issue.locked
        viewerCanUpdate = issue.viewerCanUpdate
        viewerCanAssign = issue.viewerCanAssign
        viewerCanLabel = issue.viewerCanLabel
        viewerCanSetMilestone = issue.viewerCanSetMilestone
        viewerCanClose = issue.viewerCanClose
        viewerCanReopen = issue.viewerCanReopen
    }

    package var issue: DeskIssue {
        DeskIssue(
            id: id,
            createdParent: parentID.map(DeskIssue.ParentID.init),
            repository: DeskIssue.Repository(id: repositoryID, nameWithOwner: repo, isArchived: archived, viewerPermission: permission),
            number: number, title: title, body: body, url: url, state: state, updatedAt: updatedAt,
            author: author.map { OptLoginNode(login: $0) },
            labels: Conn(nodes: labels.map { Optional($0.option) }, pageInfo: nil, totalCount: labels.count),
            assignees: Conn(nodes: assignees.map { Optional($0.option) }, pageInfo: nil, totalCount: assignees.count),
            milestone: milestone?.option,
            comments: CountNode(totalCount: comments),
            locked: locked, viewerCanUpdate: viewerCanUpdate, viewerCanAssign: viewerCanAssign,
            viewerCanLabel: viewerCanLabel, viewerCanSetMilestone: viewerCanSetMilestone,
            viewerCanClose: viewerCanClose, viewerCanReopen: viewerCanReopen
        )
    }
}

package struct CachedIssuePage: Codable, Equatable {
    package var rows: [CachedIssue]
    package var more: Bool
    package var repo: String
    package var state: String
    package var search: String
    package var organization: String?

    package init(rows: [DeskIssue], more: Bool, filter: IssueFilter, organization: String?) {
        self.rows = rows.map(CachedIssue.init)
        self.more = more
        self.repo = filter.repo
        self.state = filter.state.rawValue
        self.search = filter.search
        self.organization = organization
    }

    package var filter: IssueFilter {
        IssueFilter(repo: repo, state: IssueStateFilter(rawValue: state) ?? .open, search: search)
    }
}

/// ~/Library/Application Support/GitDesk/cache/workspace-cache-<login>.json
package enum WorkspaceCacheStore {
    package static let schemaVersion = 1
    package static let maxBoards = 8
    package static let lastLoginKey = "lastWorkspaceLogin"

    package static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory() + "/Library/Application Support")
        return base.appendingPathComponent("GitDesk/cache", isDirectory: true)
    }

    package static func sanitizedLogin(_ login: String) -> String {
        let trimmed = login.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let mapped = String(trimmed.unicodeScalars.map { allowed.contains($0) ? Character($0) : "-" })
        return mapped.isEmpty ? "unknown" : mapped
    }

    package static func url(login: String, directory: URL) -> URL {
        directory.appendingPathComponent("workspace-cache-\(sanitizedLogin(login)).json")
    }

    package static func load(login: String, directory: URL) -> WorkspaceCache? {
        load(from: url(login: login, directory: directory))
    }

    package static func load(from url: URL) -> WorkspaceCache? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        guard let cache = try? JSONDecoder().decode(WorkspaceCache.self, from: data) else { return nil }
        guard cache.schemaVersion == schemaVersion, !cache.login.isEmpty else { return nil }
        return cache
    }

    package static func save(_ cache: WorkspaceCache, directory: URL) {
        var stored = cache
        stored.schemaVersion = schemaVersion
        stored.boards = cappedBoards(cache.boards, order: cache.boardOrder)
        stored.boardOrder = stored.boards.map(\.id)
        guard let data = try? JSONEncoder().encode(stored) else { return }
        write(data, to: url(login: stored.login, directory: directory))
    }

    package static func write(_ data: Data, to url: URL) {
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }

    package static func delete(login: String, directory: URL) {
        try? FileManager.default.removeItem(at: url(login: login, directory: directory))
    }

    package static func cappedBoards(_ boards: [CachedProject], order: [String]) -> [CachedProject] {
        let byID = Dictionary(uniqueKeysWithValues: boards.map { ($0.id, $0) })
        var seen = Set<String>()
        var ordered: [CachedProject] = []
        for id in order where seen.insert(id).inserted {
            if let board = byID[id] { ordered.append(board) }
        }
        for board in boards where seen.insert(board.id).inserted {
            ordered.append(board)
        }
        if ordered.count > maxBoards { ordered = Array(ordered.suffix(maxBoards)) }
        return ordered
    }

    package static func encodeSection(_ section: AppSection?) -> String? {
        switch section {
        case .home: return "home"
        case .dashboard: return "dashboard"
        case .issues: return "issues"
        case .repos: return "repos"
        case let .project(id): return "project:\(id)"
        case nil: return nil
        }
    }

    package static func decodeSection(_ raw: String?) -> AppSection? {
        guard let raw else { return nil }
        switch raw {
        case "home": return .home
        case "dashboard": return .dashboard
        case "issues": return .issues
        case "repos": return .repos
        default:
            if raw.hasPrefix("project:") {
                let id = String(raw.dropFirst("project:".count))
                return id.isEmpty ? nil : .project(id)
            }
            return nil
        }
    }
}
