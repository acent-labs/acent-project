import Foundation

// MARK: - GraphQL 응답 원형 (wire types)

struct GQLEnvelope<T: Decodable>: Decodable {
    let data: T?
    let errors: [GQLErrorItem]?
}

struct GQLErrorItem: Decodable {
    enum PathPart: Decodable, Equatable {
        case field(String)
        case index(Int)
        case unknown

        init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let key = try? value.decode(String.self) { self = .field(key) }
            else if let index = try? value.decode(Int.self) { self = .index(index) }
            else { self = .unknown }
        }
    }

    let message: String
    let type: String?
    let path: [PathPart]?

    var isAccessDenied: Bool {
        type == "FORBIDDEN" || type == "INSUFFICIENT_SCOPES" ||
            message == "Resource not accessible by personal access token"
    }
}

struct PageInfo: Decodable {
    let hasNextPage: Bool
    let endCursor: String?
}

/// GraphQL connection. nodes 안의 null 은 권한 없는 항목이라 걸러낸다.
struct Conn<T: Decodable>: Decodable {
    let nodes: [T?]?
    let pageInfo: PageInfo?
    let totalCount: Int?

    var list: [T] { (nodes ?? []).compactMap { $0 } }
}

struct LoginNode: Decodable { let login: String }
struct OptLoginNode: Decodable { let login: String? }
struct CountNode: Decodable { let totalCount: Int }
struct NWONode: Decodable { let nameWithOwner: String }
struct RollupNode: Decodable, Equatable { let state: String? }

struct CommitWrap: Decodable {
    struct Inner: Decodable { let statusCheckRollup: RollupNode? }
    let commit: Inner
}

struct LabelNode: Decodable, Hashable {
    let name: String
    let color: String
}

struct OrgNode: Decodable, Hashable, Identifiable {
    let id: String
    let login: String
}

struct ViewerData: Decodable {
    struct Viewer: Decodable {
        let id: String
        let login: String
        let organizations: Conn<OrgNode>?
    }
    let viewer: Viewer
}

struct RepoNode: Decodable {
    struct Owner: Decodable {
        let login: String
        let __typename: String?
    }
    let viewerCanCreateIssues: Bool?
    let hasIssuesEnabled: Bool?
    struct Lang: Decodable { let name: String; let color: String? }
    struct BranchRef: Decodable {
        struct Target: Decodable { let statusCheckRollup: RollupNode? }
        let name: String
        let target: Target?
    }
    struct TopicWrap: Decodable {
        struct Topic: Decodable { let name: String }
        let topic: Topic
    }

    let id: String
    let name: String
    let nameWithOwner: String
    let owner: Owner
    let description: String?
    let url: String
    let homepageUrl: String?
    let isPrivate: Bool
    let isArchived: Bool
    let isFork: Bool
    let stargazerCount: Int
    let pushedAt: String?
    let primaryLanguage: Lang?
    let defaultBranchRef: BranchRef?
    let issues: CountNode
    let pullRequests: CountNode
    let repositoryTopics: Conn<TopicWrap>
}

struct RepoSlot: Decodable {
    let value: RepoNode?
    let failure: String?

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            value = nil
            failure = nil
            return
        }
        do {
            value = try container.decode(RepoNode.self)
            failure = nil
        } catch {
            value = nil
            let name = (try? container.decode(NWONode.self))?.nameWithOwner ?? L10n.t("이름 모를 저장소")
            failure = "\(name) · \(Self.describe(error, below: decoder.codingPath.count))"
        }
    }

    private static func describe(_ error: Error, below depth: Int) -> String {
        func path(_ keys: [CodingKey]) -> String {
            let parts = keys.dropFirst(depth).map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }
            return parts.isEmpty ? L10n.t("응답") : parts.joined(separator: ".")
        }
        switch error as? DecodingError {
        case let .keyNotFound(key, context)?: return L10n.missingKey(path(context.codingPath + [key]))
        case let .valueNotFound(_, context)?: return L10n.missingValue(path(context.codingPath))
        case let .typeMismatch(_, context)?: return L10n.typeMismatch(path(context.codingPath))
        case let .dataCorrupted(context)?: return L10n.unreadable(path(context.codingPath))
        default: return error.localizedDescription
        }
    }
}

struct ViewerReposData: Decodable {
    struct Viewer: Decodable { let repositories: Conn<RepoSlot> }
    let viewer: Viewer
}

struct OrgReposData: Decodable {
    struct Org: Decodable { let repositories: Conn<RepoSlot> }
    let organization: Org?
}

/// Issue · PullRequest · DraftIssue 공통 노드. `kind` 는 __typename 별칭.
struct WorkNode: Decodable {
    struct Dependencies: Decodable { let blockedBy: Int }
    let issueDependenciesSummary: Dependencies?
    let kind: String?
    let id: String?
    let title: String?
    let number: Int?
    let url: String?
    let state: String?
    let updatedAt: String?
    let isDraft: Bool?
    let reviewDecision: String?
    let mergeable: String?
    let headRefName: String?
    let baseRefName: String?
    let additions: Int?
    let deletions: Int?
    let repository: NWONode?
    let author: OptLoginNode?
    let assignees: Conn<LoginNode>?
    let labels: Conn<LabelNode>?
    let comments: CountNode?
    let commits: Conn<CommitWrap>?
}

struct SearchConn: Decodable {
    let pageInfo: PageInfo?
    let issueCount: Int
    let nodes: [WorkNode?]?
}

struct DashData: Decodable {
    let review: SearchConn
    let mine: SearchConn
    let assigned: SearchConn
}

struct RepoWorkData: Decodable {
    struct Repo: Decodable {
        let issues: Conn<WorkNode>
        let pullRequests: Conn<WorkNode>
    }
    let repository: Repo?
}

struct ProjectSummaryNode: Decodable {
    let id: String
    let number: Int
    let title: String
    let shortDescription: String?
    let url: String
    let closed: Bool
    let updatedAt: String?
    let items: CountNode
    let repositories: Conn<NWONode>
}

struct ProjectListData: Decodable {
    struct OrgProjects: Decodable {
        let id: String
        let login: String
        let projectsV2: Conn<ProjectSummaryNode>?
    }
    struct Viewer: Decodable {
        let projectsV2: Conn<ProjectSummaryNode>?
        let organizations: Conn<OrgProjects>?
    }
    let viewer: Viewer
}

struct OrganizationProjectsData: Decodable {
    let organization: ProjectListData.OrgProjects?
}

struct OptionNode: Decodable, Hashable, Identifiable {
    let id: String
    let name: String
    let color: String?
}

struct FieldNode: Decodable {
    let id: String?
    let name: String?
    let dataType: String?
    let options: [OptionNode]?
}

struct FieldValueNode: Decodable {
    struct FieldRef: Decodable { let id: String? }
    let optionId: String?
    let date: String?
    let startDate: String?
    let duration: Int?
    let field: FieldRef?
}

struct ItemNode: Decodable {
    struct Activity: Decodable {
        let id: String
        let issueDependenciesSummary: WorkNode.Dependencies?
        let reviewDecision: String?
        let commits: Conn<CommitWrap>?
    }

    let id: String
    let type: String
    let isArchived: Bool
    let updatedAt: String?
    let fieldValues: Conn<FieldValueNode>
    let content: WorkNode?
    let activity: Activity?
}

struct ProjectDetailNode: Decodable {
    let viewerCanUpdate: Bool?
    let id: String
    let number: Int
    let title: String
    let shortDescription: String?
    let url: String
    let closed: Bool
    let owner: OptLoginNode?
    let repositories: Conn<NWONode>
    let fields: Conn<FieldNode>
    let items: Conn<ItemNode>
}

struct NodeData<T: Decodable>: Decodable {
    let node: T?
}

/// REST: GET /repos/{o}/{r}/actions/runs
struct RunsResponse: Decodable {
    let workflow_runs: [RunNode]
}

struct RunNode: Decodable, Identifiable, Hashable {
    struct Repository: Decodable, Hashable { let full_name: String }
    let id: Int
    let repository: Repository
    let workflow_id: Int
    let run_number: Int
    let run_attempt: Int
    let head_sha: String
    let name: String?
    let display_title: String?
    let status: String?
    let conclusion: String?
    let head_branch: String?
    let event: String?
    let html_url: String
    let updated_at: String?

    var stateForDot: String { (conclusion ?? status ?? "").uppercased() }
    var canRetry: Bool {
        status == "completed" && ["failure", "timed_out"].contains(conclusion ?? "")
    }
}

// MARK: - 앱 도메인 모델

struct Repo: Identifiable, Hashable {
    let canCreateIssue: Bool
    let id: String
    let name: String
    let nwo: String
    let owner: String
    let desc: String
    let url: URL?
    let isPrivate: Bool
    let isArchived: Bool
    let isFork: Bool
    let stars: Int
    let pushed: Date?
    let language: String?
    let branch: String?
    let ci: String?
    var openIssues: Int
    var openPRs: Int
    let topics: [String]

    init(_ n: RepoNode) {
        canCreateIssue = n.hasIssuesEnabled == true && n.viewerCanCreateIssues == true
        id = n.id
        name = n.name
        nwo = n.nameWithOwner
        owner = n.owner.login
        desc = n.description ?? ""
        url = URL(string: n.url)
        isPrivate = n.isPrivate
        isArchived = n.isArchived
        isFork = n.isFork
        stars = n.stargazerCount
        pushed = Fmt.date(n.pushedAt)
        language = n.primaryLanguage?.name
        branch = n.defaultBranchRef?.name
        ci = n.defaultBranchRef?.target?.statusCheckRollup?.state
        openIssues = n.issues.totalCount
        openPRs = n.pullRequests.totalCount
        topics = n.repositoryTopics.list.map { $0.topic.name }
    }

    var ciFailing: Bool { ci == "FAILURE" || ci == "ERROR" }
}

enum WorkKind: String, Hashable {
    case issue, pr, draft, hidden

    var label: String {
        switch self {
        case .issue: return L10n.t("이슈")
        case .pr: return "PR"
        case .draft: return L10n.t("메모")
        case .hidden: return L10n.t("항목")
        }
    }
}

struct Work: Identifiable, Hashable {
    var id: String
    var kind: WorkKind
    var title: String
    var number: Int?
    var url: URL?
    var state: String?
    var repo: String?
    var updated: Date?
    var author: String?
    var blockedBy = 0
    var isDraft = false
    var review: String?
    var ci: String?
    var mergeable: String?
    var head: String?
    var base: String?
    var additions: Int?
    var deletions: Int?
    var assignees: [String] = []
    var labels: [LabelNode] = []
    var comments: Int?

    init?(_ n: WorkNode, fallbackId: String? = nil) {
        guard let title = n.title else { return nil }
        self.title = title
        switch n.kind {
        case "PullRequest": kind = .pr
        case "Issue": kind = .issue
        default: kind = .draft
        }
        id = n.id ?? fallbackId ?? UUID().uuidString
        number = n.number
        url = n.url.flatMap(URL.init(string:))
        state = n.state
        repo = n.repository?.nameWithOwner
        updated = Fmt.date(n.updatedAt)
        author = n.author?.login
        blockedBy = n.issueDependenciesSummary?.blockedBy ?? 0
        isDraft = n.isDraft ?? false
        review = n.reviewDecision
        ci = n.commits?.list.first?.commit.statusCheckRollup?.state
        mergeable = n.mergeable
        head = n.headRefName
        base = n.baseRefName
        additions = n.additions
        deletions = n.deletions
        assignees = n.assignees?.list.map(\.login) ?? []
        labels = n.labels?.list ?? []
        comments = n.comments?.totalCount
    }

    init(placeholder id: String, title: String, kind: WorkKind) {
        self.id = id
        self.title = title
        self.kind = kind
    }

    var ref: String {
        guard let repo else { return "" }
        return number.map { "\(repo)#\($0)" } ?? repo
    }

    var shortRef: String {
        guard repo != nil else { return "" }
        return number.map { "\(repoShortName)#\($0)" } ?? repoShortName
    }

    /// 저장소의 짧은 이름. `acent-labs/acent-os` → `acent-os`.
    var repoShortName: String {
        guard let repo, !repo.isEmpty else { return "" }
        return repo.split(separator: "/").last.map(String.init) ?? repo
    }

    /// 카드·목록에서 바로 읽는 번호. 번호가 없으면 빈 문자열.
    var numberLabel: String {
        number.map { "#\($0)" } ?? ""
    }

    var isClosed: Bool { state == "CLOSED" || state == "MERGED" }
    var ciFailing: Bool { ci == "FAILURE" || ci == "ERROR" }
}

struct SearchResult {
    var count: Int
    var items: [Work]
}

struct Dashboard {
    var review: SearchResult
    var mine: SearchResult
    var assigned: SearchResult

    /// 내가 연 PR 중 손봐야 할 것: CI 실패, 변경 요청, 충돌.
    var mineNeedsAction: [Work] {
        mine.items.filter { $0.ciFailing || $0.review == "CHANGES_REQUESTED" || $0.mergeable == "CONFLICTING" }
    }
}

struct RepoWork {
    var prs: [Work]
    var issues: [Work]
    var prTotal: Int
    var issueTotal: Int
}

struct ProjectSummary: Identifiable, Hashable {
    let id: String
    let number: Int
    let title: String
    let desc: String
    let url: URL?
    let closed: Bool
    let updated: Date?
    let itemCount: Int
    let repos: [String]
    let owner: String

    init(_ n: ProjectSummaryNode, owner: String) {
        id = n.id
        number = n.number
        title = n.title
        desc = n.shortDescription ?? ""
        url = URL(string: n.url)
        closed = n.closed
        updated = Fmt.date(n.updatedAt)
        itemCount = n.items.totalCount
        repos = n.repositories.list.map(\.nameWithOwner)
        self.owner = owner
    }
}

struct PField: Identifiable, Hashable {
    let id: String
    let name: String
    let dataType: String
    let options: [OptionNode]
}

struct IterValue: Hashable {
    let start: String
    let duration: Int
}

struct PItem: Identifiable, Hashable {
    let id: String
    let type: String
    let work: Work
    let updated: Date?
    var single: [String: String]
    var dates: [String: String]
    let iters: [String: IterValue]

    init(_ n: ItemNode) {
        id = n.id
        type = n.type
        updated = Fmt.date(n.updatedAt)
        if n.type != "REDACTED", var w = n.content.flatMap({ Work($0, fallbackId: n.id) }) {
            if n.type == "DRAFT_ISSUE" { w.kind = .draft }
            if let activity = n.activity, activity.id == w.id {
                w.blockedBy = activity.issueDependenciesSummary?.blockedBy ?? w.blockedBy
                w.review = activity.reviewDecision ?? w.review
                w.ci = activity.commits?.list.first?.commit.statusCheckRollup?.state ?? w.ci
            }
            work = w
        } else {
            let title: String
            switch n.type {
            case "REDACTED": title = L10n.t("접근이 제한된 카드")
            case "PULL_REQUEST": title = L10n.t("PR 내용을 확인할 수 없습니다")
            case "ISSUE": title = L10n.t("이슈 내용을 확인할 수 없습니다")
            case "DRAFT_ISSUE": title = L10n.t("초안 내용을 확인할 수 없습니다")
            default: title = L10n.t("카드 내용을 확인할 수 없습니다")
            }
            work = Work(placeholder: n.id, title: title, kind: .hidden)
        }
        var s: [String: String] = [:], d: [String: String] = [:], it: [String: IterValue] = [:]
        for v in n.fieldValues.list {
            guard let fid = v.field?.id else { continue }
            if let o = v.optionId { s[fid] = o }
            else if let date = v.date { d[fid] = date }
            else if let st = v.startDate { it[fid] = IterValue(start: st, duration: v.duration ?? 14) }
        }
        single = s
        dates = d
        iters = it
    }

    var lastChange: Date? { [work.updated, updated].compactMap { $0 }.max() }
}

struct Project: Identifiable, Hashable {
    let id: String
    let number: Int
    let title: String
    let desc: String
    let url: URL?
    let closed: Bool
    let owner: String
    let repos: [String]
    let fields: [PField]
    var items: [PItem]
    let viewerCanUpdate: Bool
    let loadedAt: Date
    var cardAccess = ProjectCardAccess()
}

/// 인사이트 추이용 일별 기록 (GitHub API 는 과거 추이를 주지 않는다).
struct Snapshot: Codable, Hashable {
    let day: String
    let total: Int
    let done: Int
    let late: Int
}
