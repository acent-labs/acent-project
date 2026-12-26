import Foundation

// MARK: - GraphQL 응답 원형 (wire types)

package struct GQLEnvelope<T: Decodable>: Decodable {

    package init(data: T?, errors: [GQLErrorItem]?) {
        self.data = data

        self.errors = errors

    }

    package let data: T?
    package let errors: [GQLErrorItem]?
}

package struct GQLErrorItem: Decodable {

    package init(message: String, type: String?, path: [PathPart]?) {
        self.message = message

        self.type = type

        self.path = path

    }

    package enum PathPart: Decodable, Equatable {
        case field(String)
        case index(Int)
        case unknown

        package init(from decoder: Decoder) throws {
            let value = try decoder.singleValueContainer()
            if let key = try? value.decode(String.self) { self = .field(key) }
            else if let index = try? value.decode(Int.self) { self = .index(index) }
            else { self = .unknown }
        }
    }

    package let message: String
    package let type: String?
    package let path: [PathPart]?

    package var isAccessDenied: Bool {
        type == "FORBIDDEN" || type == "INSUFFICIENT_SCOPES" ||
            message == "Resource not accessible by personal access token"
    }
}

package struct PageInfo: Decodable {

    package init(hasNextPage: Bool, endCursor: String?) {
        self.hasNextPage = hasNextPage

        self.endCursor = endCursor

    }

    package let hasNextPage: Bool
    package let endCursor: String?
}

/// GraphQL connection. nodes 안의 null 은 권한 없는 항목이라 걸러낸다.
package struct Conn<T: Decodable>: Decodable {
    package init(nodes: [T?]?, pageInfo: PageInfo?, totalCount: Int?) {
        self.nodes = nodes
        self.pageInfo = pageInfo
        self.totalCount = totalCount
    }

    package let nodes: [T?]?
    package let pageInfo: PageInfo?
    package let totalCount: Int?

    package var list: [T] { (nodes ?? []).compactMap { $0 } }
}

package struct LoginNode: Decodable {

    package init(login: String) {
        self.login = login

    }

    package let login: String
}
package struct OptLoginNode: Decodable {
    package init(login: String?) {
        self.login = login
    }

    package let login: String?
}
package struct CountNode: Decodable {
    package init(totalCount: Int) {
        self.totalCount = totalCount
    }

    package let totalCount: Int
}
package struct NWONode: Decodable {
    package init(nameWithOwner: String) {
        self.nameWithOwner = nameWithOwner
    }

    package let nameWithOwner: String
}
package struct RollupNode: Decodable, Equatable {
    package init(state: String?) {
        self.state = state
    }

    package let state: String?
}

package struct CommitWrap: Decodable {

    package init(commit: Inner) {
        self.commit = commit

    }

    package struct Inner: Decodable {
        package init(statusCheckRollup: RollupNode?) {
            self.statusCheckRollup = statusCheckRollup
        }

        package let statusCheckRollup: RollupNode?
    }
    package let commit: Inner
}

package struct LabelNode: Decodable, Hashable {

    package init(name: String, color: String) {
        self.name = name

        self.color = color

    }

    package let name: String
    package let color: String
}

package struct OrgNode: Decodable, Hashable, Identifiable {

    package init(id: String, login: String) {
        self.id = id

        self.login = login

    }

    package let id: String
    package let login: String
}

package struct ViewerData: Decodable {

    package init(viewer: Viewer) {
        self.viewer = viewer

    }

    package struct Viewer: Decodable {
        package init(id: String, login: String, organizations: Conn<OrgNode>?) {
            self.id = id
            self.login = login
            self.organizations = organizations
        }

        package let id: String
        package let login: String
        package let organizations: Conn<OrgNode>?
    }
    package let viewer: Viewer
}

package struct RepoNode: Decodable {

    package init(viewerCanCreateIssues: Bool?, hasIssuesEnabled: Bool?, id: String, name: String, nameWithOwner: String, owner: Owner, description: String?, url: String, homepageUrl: String?, isPrivate: Bool, isArchived: Bool, isFork: Bool, stargazerCount: Int, pushedAt: String?, primaryLanguage: Lang?, defaultBranchRef: BranchRef?, issues: CountNode, pullRequests: CountNode, repositoryTopics: Conn<TopicWrap>) {
        self.viewerCanCreateIssues = viewerCanCreateIssues

        self.hasIssuesEnabled = hasIssuesEnabled

        self.id = id

        self.name = name

        self.nameWithOwner = nameWithOwner

        self.owner = owner

        self.description = description

        self.url = url

        self.homepageUrl = homepageUrl

        self.isPrivate = isPrivate

        self.isArchived = isArchived

        self.isFork = isFork

        self.stargazerCount = stargazerCount

        self.pushedAt = pushedAt

        self.primaryLanguage = primaryLanguage

        self.defaultBranchRef = defaultBranchRef

        self.issues = issues

        self.pullRequests = pullRequests

        self.repositoryTopics = repositoryTopics

    }

    package struct Owner: Decodable {
        package init(login: String, __typename: String?) {
            self.login = login
            self.__typename = __typename
        }

        package let login: String
        package let __typename: String?
    }
    package let viewerCanCreateIssues: Bool?
    package let hasIssuesEnabled: Bool?
    package struct Lang: Decodable {
        package init(name: String, color: String?) {
            self.name = name
            self.color = color
        }

        package let name: String
        package let color: String?
    }
    package struct BranchRef: Decodable {
        package init(name: String, target: Target?) {
            self.name = name
            self.target = target
        }

        package struct Target: Decodable {
            package init(statusCheckRollup: RollupNode?) {
                self.statusCheckRollup = statusCheckRollup
            }

            package let statusCheckRollup: RollupNode?
        }
        package let name: String
        package let target: Target?
    }
    package struct TopicWrap: Decodable {
        package init(topic: Topic) {
            self.topic = topic
        }

        package struct Topic: Decodable {
            package init(name: String) {
                self.name = name
            }

            package let name: String
        }
        package let topic: Topic
    }

    package let id: String
    package let name: String
    package let nameWithOwner: String
    package let owner: Owner
    package let description: String?
    package let url: String
    package let homepageUrl: String?
    package let isPrivate: Bool
    package let isArchived: Bool
    package let isFork: Bool
    package let stargazerCount: Int
    package let pushedAt: String?
    package let primaryLanguage: Lang?
    package let defaultBranchRef: BranchRef?
    package let issues: CountNode
    package let pullRequests: CountNode
    package let repositoryTopics: Conn<TopicWrap>
}

package struct RepoSlot: Decodable {
    package let value: RepoNode?
    package let failure: String?

    package init(from decoder: Decoder) throws {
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

package struct ViewerReposData: Decodable {

    package init(viewer: Viewer) {
        self.viewer = viewer

    }

    package struct Viewer: Decodable {
        package init(repositories: Conn<RepoSlot>) {
            self.repositories = repositories
        }

        package let repositories: Conn<RepoSlot>
    }
    package let viewer: Viewer
}

package struct OrgReposData: Decodable {

    package init(organization: Org?) {
        self.organization = organization

    }

    package struct Org: Decodable {
        package init(repositories: Conn<RepoSlot>) {
            self.repositories = repositories
        }

        package let repositories: Conn<RepoSlot>
    }
    package let organization: Org?
}

/// Issue · PullRequest · DraftIssue 공통 노드. `kind` 는 __typename 별칭.
package struct WorkNode: Decodable {
    package init(issueDependenciesSummary: Dependencies?, kind: String?, id: String?, title: String?, number: Int?, url: String?, state: String?, updatedAt: String?, isDraft: Bool?, reviewDecision: String?, mergeable: String?, headRefName: String?, baseRefName: String?, additions: Int?, deletions: Int?, repository: NWONode?, author: OptLoginNode?, assignees: Conn<LoginNode>?, labels: Conn<LabelNode>?, comments: CountNode?, commits: Conn<CommitWrap>?) {
        self.issueDependenciesSummary = issueDependenciesSummary
        self.kind = kind
        self.id = id
        self.title = title
        self.number = number
        self.url = url
        self.state = state
        self.updatedAt = updatedAt
        self.isDraft = isDraft
        self.reviewDecision = reviewDecision
        self.mergeable = mergeable
        self.headRefName = headRefName
        self.baseRefName = baseRefName
        self.additions = additions
        self.deletions = deletions
        self.repository = repository
        self.author = author
        self.assignees = assignees
        self.labels = labels
        self.comments = comments
        self.commits = commits
    }

    package struct Dependencies: Decodable {
        package init(blockedBy: Int) {
            self.blockedBy = blockedBy
        }

        package let blockedBy: Int
    }
    package let issueDependenciesSummary: Dependencies?
    package let kind: String?
    package let id: String?
    package let title: String?
    package let number: Int?
    package let url: String?
    package let state: String?
    package let updatedAt: String?
    package let isDraft: Bool?
    package let reviewDecision: String?
    package let mergeable: String?
    package let headRefName: String?
    package let baseRefName: String?
    package let additions: Int?
    package let deletions: Int?
    package let repository: NWONode?
    package let author: OptLoginNode?
    package let assignees: Conn<LoginNode>?
    package let labels: Conn<LabelNode>?
    package let comments: CountNode?
    package let commits: Conn<CommitWrap>?
}

package struct SearchConn: Decodable {

    package init(pageInfo: PageInfo?, issueCount: Int, nodes: [WorkNode?]?) {
        self.pageInfo = pageInfo

        self.issueCount = issueCount

        self.nodes = nodes

    }

    package let pageInfo: PageInfo?
    package let issueCount: Int
    package let nodes: [WorkNode?]?
}

package struct DashData: Decodable {

    package init(review: SearchConn, mine: SearchConn, assigned: SearchConn) {
        self.review = review

        self.mine = mine

        self.assigned = assigned

    }

    package let review: SearchConn
    package let mine: SearchConn
    package let assigned: SearchConn
}

package struct RepoWorkData: Decodable {

    package init(repository: Repo?) {
        self.repository = repository

    }

    package struct Repo: Decodable {
        package init(issues: Conn<WorkNode>, pullRequests: Conn<WorkNode>) {
            self.issues = issues
            self.pullRequests = pullRequests
        }

        package let issues: Conn<WorkNode>
        package let pullRequests: Conn<WorkNode>
    }
    package let repository: Repo?
}

package struct ProjectSummaryNode: Decodable {

    package init(id: String, number: Int, title: String, shortDescription: String?, url: String, closed: Bool, updatedAt: String?, items: CountNode, repositories: Conn<NWONode>) {
        self.id = id

        self.number = number

        self.title = title

        self.shortDescription = shortDescription

        self.url = url

        self.closed = closed

        self.updatedAt = updatedAt

        self.items = items

        self.repositories = repositories

    }

    package let id: String
    package let number: Int
    package let title: String
    package let shortDescription: String?
    package let url: String
    package let closed: Bool
    package let updatedAt: String?
    package let items: CountNode
    package let repositories: Conn<NWONode>
}

package struct ProjectListData: Decodable {

    package init(viewer: Viewer) {
        self.viewer = viewer

    }

    package struct OrgProjects: Decodable {
        package init(id: String, login: String, projectsV2: Conn<ProjectSummaryNode>?) {
            self.id = id
            self.login = login
            self.projectsV2 = projectsV2
        }

        package let id: String
        package let login: String
        package let projectsV2: Conn<ProjectSummaryNode>?
    }
    package struct Viewer: Decodable {
        package init(projectsV2: Conn<ProjectSummaryNode>?, organizations: Conn<OrgProjects>?) {
            self.projectsV2 = projectsV2
            self.organizations = organizations
        }

        package let projectsV2: Conn<ProjectSummaryNode>?
        package let organizations: Conn<OrgProjects>?
    }
    package let viewer: Viewer
}

package struct OrganizationProjectsData: Decodable {

    package init(organization: ProjectListData.OrgProjects?) {
        self.organization = organization

    }

    package let organization: ProjectListData.OrgProjects?
}

package struct OptionNode: Decodable, Hashable, Identifiable {

    package init(id: String, name: String, color: String?) {
        self.id = id

        self.name = name

        self.color = color

    }

    package let id: String
    package let name: String
    package let color: String?
}

package struct FieldNode: Decodable {

    package init(id: String?, name: String?, dataType: String?, options: [OptionNode]?, configuration: IterationConfiguration? = nil) {
        self.id = id

        self.name = name

        self.dataType = dataType

        self.options = options

        self.configuration = configuration

    }

    package struct IterationConfiguration: Decodable {
        package init(iterations: [IterationNode]?, completedIterations: [IterationNode]?) {
            self.iterations = iterations
            self.completedIterations = completedIterations
        }

        package let iterations: [IterationNode]?
        package let completedIterations: [IterationNode]?
    }

    package struct IterationNode: Decodable {
        package init(id: String, title: String, startDate: String?, duration: Int?) {
            self.id = id
            self.title = title
            self.startDate = startDate
            self.duration = duration
        }

        package let id: String
        package let title: String
        package let startDate: String?
        package let duration: Int?
    }

    package let id: String?
    package let name: String?
    package let dataType: String?
    package let options: [OptionNode]?
    package let configuration: IterationConfiguration?

    package var iterationOptions: [OptionNode] {
        let current = configuration?.iterations ?? []
        let completed = configuration?.completedIterations ?? []
        return (current + completed).map { OptionNode(id: $0.id, name: $0.title, color: nil) }
    }
}

package struct FieldValueNode: Decodable {

    package init(optionId: String?, date: String?, startDate: String?, duration: Int?, field: FieldRef?,
                 text: String? = nil, number: Double? = nil, iterationId: String? = nil, title: String? = nil) {
        self.optionId = optionId

        self.date = date

        self.startDate = startDate

        self.duration = duration

        self.field = field

        self.text = text

        self.number = number

        self.iterationId = iterationId

        self.title = title

    }

    package struct FieldRef: Decodable {
        package init(id: String?) {
            self.id = id
        }

        package let id: String?
    }
    package let optionId: String?
    package let date: String?
    package let startDate: String?
    package let duration: Int?
    package let field: FieldRef?
    package let text: String?
    package let number: Double?
    package let iterationId: String?
    package let title: String?
}

package struct ItemNode: Decodable {

    package init(id: String, type: String, isArchived: Bool, updatedAt: String?, fieldValues: Conn<FieldValueNode>, content: WorkNode?, activity: Activity?) {
        self.id = id

        self.type = type

        self.isArchived = isArchived

        self.updatedAt = updatedAt

        self.fieldValues = fieldValues

        self.content = content

        self.activity = activity

    }

    package struct Activity: Decodable {
        package init(id: String, issueDependenciesSummary: WorkNode.Dependencies?, reviewDecision: String?, commits: Conn<CommitWrap>?) {
            self.id = id
            self.issueDependenciesSummary = issueDependenciesSummary
            self.reviewDecision = reviewDecision
            self.commits = commits
        }

        package let id: String
        package let issueDependenciesSummary: WorkNode.Dependencies?
        package let reviewDecision: String?
        package let commits: Conn<CommitWrap>?
    }

    package let id: String
    package let type: String
    package let isArchived: Bool
    package let updatedAt: String?
    package let fieldValues: Conn<FieldValueNode>
    package let content: WorkNode?
    package let activity: Activity?
}

package struct ProjectDetailNode: Decodable {

    package init(viewerCanUpdate: Bool?, id: String, number: Int, title: String, shortDescription: String?, url: String, closed: Bool, owner: OptLoginNode?, repositories: Conn<NWONode>, fields: Conn<FieldNode>, items: Conn<ItemNode>) {
        self.viewerCanUpdate = viewerCanUpdate

        self.id = id

        self.number = number

        self.title = title

        self.shortDescription = shortDescription

        self.url = url

        self.closed = closed

        self.owner = owner

        self.repositories = repositories

        self.fields = fields

        self.items = items

    }

    package let viewerCanUpdate: Bool?
    package let id: String
    package let number: Int
    package let title: String
    package let shortDescription: String?
    package let url: String
    package let closed: Bool
    package let owner: OptLoginNode?
    package let repositories: Conn<NWONode>
    package let fields: Conn<FieldNode>
    package let items: Conn<ItemNode>
}

package struct NodeData<T: Decodable>: Decodable {

    package init(node: T?) {
        self.node = node

    }

    package let node: T?
}

/// REST: GET /repos/{o}/{r}/actions/runs
package struct RunsResponse: Decodable {
    package init(workflow_runs: [RunNode]) {
        self.workflow_runs = workflow_runs
    }

    package let workflow_runs: [RunNode]
}

package struct RunNode: Decodable, Identifiable, Hashable {

    package init(id: Int, repository: Repository, workflow_id: Int, run_number: Int, run_attempt: Int, head_sha: String, name: String?, display_title: String?, status: String?, conclusion: String?, head_branch: String?, event: String?, html_url: String, updated_at: String?) {
        self.id = id

        self.repository = repository

        self.workflow_id = workflow_id

        self.run_number = run_number

        self.run_attempt = run_attempt

        self.head_sha = head_sha

        self.name = name

        self.display_title = display_title

        self.status = status

        self.conclusion = conclusion

        self.head_branch = head_branch

        self.event = event

        self.html_url = html_url

        self.updated_at = updated_at

    }

    package struct Repository: Decodable, Hashable {
        package init(full_name: String) {
            self.full_name = full_name
        }

        package let full_name: String
    }
    package let id: Int
    package let repository: Repository
    package let workflow_id: Int
    package let run_number: Int
    package let run_attempt: Int
    package let head_sha: String
    package let name: String?
    package let display_title: String?
    package let status: String?
    package let conclusion: String?
    package let head_branch: String?
    package let event: String?
    package let html_url: String
    package let updated_at: String?

    package var stateForDot: String { (conclusion ?? status ?? "").uppercased() }
    package var canRetry: Bool {
        status == "completed" && ["failure", "timed_out"].contains(conclusion ?? "")
    }
}

// MARK: - 앱 도메인 모델

package struct Repo: Identifiable, Hashable {
    package let canCreateIssue: Bool
    package let id: String
    package let name: String
    package let nwo: String
    package let owner: String
    package let desc: String
    package let url: URL?
    package let isPrivate: Bool
    package let isArchived: Bool
    package let isFork: Bool
    package let stars: Int
    package let pushed: Date?
    package let language: String?
    package let branch: String?
    package let ci: String?
    package var openIssues: Int
    package var openPRs: Int
    package let topics: [String]

    package init(canCreateIssue: Bool, id: String, name: String, nwo: String, owner: String, desc: String, url: URL?,
                 isPrivate: Bool, isArchived: Bool, isFork: Bool, stars: Int, pushed: Date?, language: String?,
                 branch: String?, ci: String?, openIssues: Int, openPRs: Int, topics: [String]) {
        self.canCreateIssue = canCreateIssue
        self.id = id
        self.name = name
        self.nwo = nwo
        self.owner = owner
        self.desc = desc
        self.url = url
        self.isPrivate = isPrivate
        self.isArchived = isArchived
        self.isFork = isFork
        self.stars = stars
        self.pushed = pushed
        self.language = language
        self.branch = branch
        self.ci = ci
        self.openIssues = openIssues
        self.openPRs = openPRs
        self.topics = topics
    }

    package init(_ n: RepoNode) {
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

    package var ciFailing: Bool { ci == "FAILURE" || ci == "ERROR" }
}

package enum WorkKind: String, Hashable {
    case issue, pr, draft, hidden

    package var label: String {
        switch self {
        case .issue: return L10n.t("이슈")
        case .pr: return "PR"
        case .draft: return L10n.t("메모")
        case .hidden: return L10n.t("항목")
        }
    }
}

package struct Work: Identifiable, Hashable {
    package var id: String
    package var kind: WorkKind
    package var title: String
    package var number: Int?
    package var url: URL?
    package var state: String?
    package var repo: String?
    package var updated: Date?
    package var author: String?
    package var blockedBy = 0
    package var isDraft = false
    package var review: String?
    package var ci: String?
    package var mergeable: String?
    package var head: String?
    package var base: String?
    package var additions: Int?
    package var deletions: Int?
    package var assignees: [String] = []
    package var labels: [LabelNode] = []
    package var comments: Int?

    package init?(_ n: WorkNode, fallbackId: String? = nil) {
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

    package init(placeholder id: String, title: String, kind: WorkKind) {
        self.id = id
        self.title = title
        self.kind = kind
    }

    package var ref: String {
        guard let repo else { return "" }
        return number.map { "\(repo)#\($0)" } ?? repo
    }

    package var shortRef: String {
        guard repo != nil else { return "" }
        return number.map { "\(repoShortName)#\($0)" } ?? repoShortName
    }

    /// 저장소의 짧은 이름. `acent-labs/acent-os` → `acent-os`.
    package var repoShortName: String {
        guard let repo, !repo.isEmpty else { return "" }
        return repo.split(separator: "/").last.map(String.init) ?? repo
    }

    /// 카드·목록에서 바로 읽는 번호. 번호가 없으면 빈 문자열.
    package var numberLabel: String {
        number.map { "#\($0)" } ?? ""
    }

    package var isClosed: Bool { state == "CLOSED" || state == "MERGED" }
    package var ciFailing: Bool { ci == "FAILURE" || ci == "ERROR" }
}

package struct SearchResult {

    package init(count: Int, items: [Work]) {
        self.count = count

        self.items = items

    }

    package var count: Int
    package var items: [Work]
}

package struct Dashboard {

    package init(review: SearchResult, mine: SearchResult, assigned: SearchResult) {
        self.review = review

        self.mine = mine

        self.assigned = assigned

    }

    package var review: SearchResult
    package var mine: SearchResult
    package var assigned: SearchResult

    /// 내가 연 PR 중 손봐야 할 것: CI 실패, 변경 요청, 충돌.
    package var mineNeedsAction: [Work] {
        mine.items.filter { $0.ciFailing || $0.review == "CHANGES_REQUESTED" || $0.mergeable == "CONFLICTING" }
    }
}

package struct RepoWork {

    package init(prs: [Work], issues: [Work], prTotal: Int, issueTotal: Int) {
        self.prs = prs

        self.issues = issues

        self.prTotal = prTotal

        self.issueTotal = issueTotal

    }

    package var prs: [Work]
    package var issues: [Work]
    package var prTotal: Int
    package var issueTotal: Int
}

package struct ProjectSummary: Identifiable, Hashable {
    package let id: String
    package let number: Int
    package let title: String
    package let desc: String
    package let url: URL?
    package let closed: Bool
    package let updated: Date?
    package let itemCount: Int
    package let repos: [String]
    package let owner: String

    package init(id: String, number: Int, title: String, desc: String, url: URL?, closed: Bool, updated: Date?,
                 itemCount: Int, repos: [String], owner: String) {
        self.id = id
        self.number = number
        self.title = title
        self.desc = desc
        self.url = url
        self.closed = closed
        self.updated = updated
        self.itemCount = itemCount
        self.repos = repos
        self.owner = owner
    }

    package init(_ n: ProjectSummaryNode, owner: String) {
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

package struct PField: Identifiable, Hashable {

    package init(id: String, name: String, dataType: String, options: [OptionNode], iterations: [OptionNode] = []) {
        self.id = id

        self.name = name

        self.dataType = dataType

        self.options = options

        self.iterations = iterations

    }

    package let id: String
    package let name: String
    package let dataType: String
    package let options: [OptionNode]
    package let iterations: [OptionNode]
}

package struct IterValue: Hashable {

    package init(start: String, duration: Int) {
        self.start = start

        self.duration = duration

    }

    package let start: String
    package let duration: Int
}

package struct PItem: Identifiable, Hashable {
    package let id: String
    package let type: String
    package let work: Work
    package let updated: Date?
    package var single: [String: String]
    package var dates: [String: String]
    package let iters: [String: IterValue]
    package var texts: [String: String]
    package var numbers: [String: Double]
    package var iterationIDs: [String: String]

    package init(id: String, type: String, work: Work, updated: Date?, single: [String: String], dates: [String: String],
                 iters: [String: IterValue], texts: [String: String] = [:], numbers: [String: Double] = [:],
                 iterationIDs: [String: String] = [:]) {
        self.id = id
        self.type = type
        self.work = work
        self.updated = updated
        self.single = single
        self.dates = dates
        self.iters = iters
        self.texts = texts
        self.numbers = numbers
        self.iterationIDs = iterationIDs
    }

    package init(_ n: ItemNode) {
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
        var tx: [String: String] = [:], nm: [String: Double] = [:], iid: [String: String] = [:]
        for v in n.fieldValues.list {
            guard let fid = v.field?.id else { continue }
            if let o = v.optionId { s[fid] = o }
            else if let date = v.date { d[fid] = date }
            else if let text = v.text { tx[fid] = text }
            else if let number = v.number { nm[fid] = number }
            if let iterationId = v.iterationId { iid[fid] = iterationId }
            if let st = v.startDate { it[fid] = IterValue(start: st, duration: v.duration ?? 14) }
        }
        single = s
        dates = d
        iters = it
        texts = tx
        numbers = nm
        iterationIDs = iid
    }

    package var lastChange: Date? { [work.updated, updated].compactMap { $0 }.max() }
}

package struct Project: Identifiable, Hashable {
    package let id: String
    package let number: Int
    package let title: String
    package let desc: String
    package let url: URL?
    package let closed: Bool
    package let owner: String
    package let repos: [String]
    package let fields: [PField]
    package var items: [PItem]
    package let viewerCanUpdate: Bool
    package let loadedAt: Date
    package var cardAccess = ProjectCardAccess()

    package init(id: String, number: Int, title: String, desc: String, url: URL?, closed: Bool, owner: String,
                 repos: [String], fields: [PField], items: [PItem], viewerCanUpdate: Bool, loadedAt: Date,
                 cardAccess: ProjectCardAccess = ProjectCardAccess()) {
        self.id = id
        self.number = number
        self.title = title
        self.desc = desc
        self.url = url
        self.closed = closed
        self.owner = owner
        self.repos = repos
        self.fields = fields
        self.items = items
        self.viewerCanUpdate = viewerCanUpdate
        self.loadedAt = loadedAt
        self.cardAccess = cardAccess
    }
}

/// 인사이트 추이용 일별 기록 (GitHub API 는 과거 추이를 주지 않는다).
package struct Snapshot: Codable, Hashable {
    package init(day: String, total: Int, done: Int, late: Int) {
        self.day = day
        self.total = total
        self.done = done
        self.late = late
    }

    package let day: String
    package let total: Int
    package let done: Int
    package let late: Int
}
