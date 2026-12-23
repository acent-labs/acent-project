import Foundation

struct IssueOption: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let color: String?
}

enum IssueField: String, CaseIterable, Identifiable {
    case assignees = "담당자", labels = "라벨", milestone = "마일스톤"
    var id: Self { self }
    var icon: String {
        switch self {
        case .assignees: return "person"
        case .labels: return "tag"
        case .milestone: return "flag"
        }
    }

    var selection: String {
        switch self {
        case .assignees: return "assignableUsers(first:100, after:$cursor) { pageInfo { hasNextPage endCursor } nodes { id name:login } }"
        case .labels: return "labels(first:100, after:$cursor) { pageInfo { hasNextPage endCursor } nodes { id name color } }"
        case .milestone: return "milestones(first:100, after:$cursor, states:[OPEN]) { pageInfo { hasNextPage endCursor } nodes { id name:title } }"
        }
    }
}

struct DeskIssue: Decodable, Identifiable {
    struct ParentID: Decodable { let id: String }
    struct Repository: Decodable {
        let id: String
        let nameWithOwner: String
        let isArchived: Bool
        let viewerPermission: String?
    }
    let id: String
    let createdParent: ParentID?
    let repository: Repository
    let number: Int
    let title: String
    let body: String?
    let url: URL
    let state: String
    let updatedAt: String
    let author: OptLoginNode?
    let labels: Conn<IssueOption>
    let assignees: Conn<IssueOption>
    let milestone: IssueOption?
    let comments: CountNode
    let locked: Bool
    let viewerCanUpdate: Bool
    let viewerCanAssign: Bool
    let viewerCanLabel: Bool
    let viewerCanSetMilestone: Bool
    let viewerCanClose: Bool
    let viewerCanReopen: Bool

    var repo: String { repository.nameWithOwner }
    var reference: String { "\(repo)#\(number)" }
    var open: Bool { state == "OPEN" }
    var editable: Bool { !repository.isArchived && viewerCanUpdate }
    var canSetState: Bool { !repository.isArchived && (open ? viewerCanClose : viewerCanReopen) }
    var canComment: Bool {
        !repository.isArchived && (!locked || ["ADMIN", "MAINTAIN", "WRITE"].contains(repository.viewerPermission ?? ""))
    }

    func values(_ field: IssueField) -> [IssueOption] {
        switch field {
        case .assignees: return assignees.list
        case .labels: return labels.list
        case .milestone: return milestone.map { [$0] } ?? []
        }
    }

    func canEdit(_ field: IssueField) -> Bool {
        guard !repository.isArchived else { return false }
        switch field {
        case .assignees: return viewerCanAssign
        case .labels: return viewerCanLabel
        case .milestone: return viewerCanSetMilestone
        }
    }
}

struct IssueComment: Decodable, Identifiable {
    let id: String
    let author: OptLoginNode?
    let body: String
    let createdAt: String
    let updatedAt: String
    let viewerCanUpdate: Bool
}

enum IssueStateFilter: String, CaseIterable {
    case open = "열림", closed = "닫힘", all = "전체"

    var parameter: String {
        switch self {
        case .open: return "open"
        case .closed: return "closed"
        case .all: return "all"
        }
    }
}

enum IssueGrouping: String, CaseIterable {
    case none = "그룹 없음", repo = "저장소", assignee = "담당자"
}

struct IssueFilter: Equatable {
    var repo = ""
    var state: IssueStateFilter = .open
    var search = ""
    var person = ""
    var label = ""
    var milestone = ""
    var grouping: IssueGrouping = .none
    var newest = true
    var blockedOnly = false

    func includes(_ issue: DeskIssue) -> Bool {
        (repo.isEmpty || repo == issue.repo) && (state == .all || issue.open == (state == .open))
    }

    func matches(_ issue: DeskIssue) -> Bool {
        guard includes(issue) else { return false }
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty && !"\(issue.reference) \(issue.title)".localizedCaseInsensitiveContains(text) { return false }
        if !person.isEmpty {
            let people = issue.assignees.list
            if person == "-" ? !people.isEmpty : !people.contains(where: { $0.name == person }) { return false }
        }
        if !label.isEmpty && !issue.labels.list.contains(where: { $0.name == label }) { return false }
        return milestone.isEmpty || issue.milestone?.name == milestone
    }

    func groups(_ issues: [DeskIssue]) -> [(name: String, rows: [DeskIssue])] {
        let rows = issues.filter(matches).sorted {
            if $0.updatedAt == $1.updatedAt { return $0.id < $1.id }
            return newest ? $0.updatedAt > $1.updatedAt : $0.updatedAt < $1.updatedAt
        }
        guard grouping != .none else { return [("", rows)] }
        var grouped = Dictionary(grouping: rows) { issue in
            if grouping == .repo { return issue.repo }
            return IssueAssigneeDrop.groupName(for: issue.assignees.list)
        }
        // 담당자를 비우려면 빈 "담당자 없음" 그룹에도 놓을 수 있어야 한다.
        if grouping == .assignee, grouped[IssueAssigneeDrop.unassignedGroup] == nil {
            grouped[IssueAssigneeDrop.unassignedGroup] = []
        }
        return grouped.keys.sorted().map { ($0, grouped[$0] ?? []) }
    }
}

enum IssueAPI {
    static let fields = """
    id title number state url updatedAt locked
    repository { id nameWithOwner isArchived viewerPermission }
    author { login }
    assignees(first: 30) { nodes { id name:login } }
    labels(first: 100) { nodes { id name color } }
    milestone { id name:title }
    comments { totalCount }
    viewerCanUpdate viewerCanAssign viewerCanLabel viewerCanSetMilestone viewerCanClose viewerCanReopen
    """
    static let list = """
    query IssueRows($ids: [ID!]!) {
      nodes(ids: $ids) { ... on Issue { \(fields) } }
    }
    """
    static let detail = """
    query IssueDetail($id: ID!) {
      node(id: $id) { ... on Issue { \(fields) body } }
    }
    """
    static let commentFields = "id author { login } body createdAt updatedAt viewerCanUpdate"
    static let comments = """
    query IssueComments($id: ID!, $cursor: String) {
      node(id: $id) { ... on Issue {
        comments(first: 100, after: $cursor) { pageInfo { hasNextPage endCursor } nodes { \(commentFields) } }
      } }
    }
    """
    static let create = """
    mutation CreateDeskIssue($input: CreateIssueInput!) {
      result: createIssue(input: $input) { issue { \(fields) body } }
    }
    """
    static let createChild = """
    mutation CreateChildIssue($input: CreateIssueInput!) {
      result: createIssue(input: $input) { issue { \(fields) body createdParent: parent { id } } }
    }
    """
    static let update = """
    mutation UpdateDeskIssue($input: UpdateIssueInput!) {
      result: updateIssue(input: $input) { issue { \(fields) body } }
    }
    """
    static let addComment = """
    mutation AddDeskComment($input: AddCommentInput!) {
      result: addComment(input: $input) { commentEdge { node { \(commentFields) } } }
    }
    """
    static let editComment = """
    mutation UpdateDeskComment($input: UpdateIssueCommentInput!) {
      result: updateIssueComment(input: $input) { issueComment { \(commentFields) } }
    }
    """
}

struct IssuePage {
    let rows: [DeskIssue]
    let more: Bool
    let warnings: [String]
}

extension GitHubClient {
    func issuePage(repo: String, state: IssueStateFilter, page: Int) async throws -> IssuePage {
        struct Index: Decodable {
            struct Pull: Decodable {}
            let node_id: String
            let pull_request: Pull?
        }
        struct Result: Decodable { let nodes: [DeskIssue?] }
        let base = repo.isEmpty ? "issues?filter=all&" : "repos/\(repo)/issues?"
        let path = base + "state=\(state.parameter)&sort=updated&direction=desc&per_page=100&page=\(page)"
        let (entries, more): ([Index], Bool) = try await getPage(path)
        let ids = entries.filter { $0.pull_request == nil }.map(\.node_id)
        if ids.isEmpty { return IssuePage(rows: [], more: more, warnings: []) }
        let (result, errors): (Result, [String]) = try await graphQL(IssueAPI.list, ["ids": ids])
        let rows = result.nodes.compactMap { $0 }
        var warnings = errors
        if rows.count != ids.count { warnings.append(L10n.t("일부 이슈를 확인할 수 없습니다.")) }
        return IssuePage(rows: rows, more: more, warnings: warnings)
    }

    func issue(_ id: String) async throws -> DeskIssue {
        let (result, errors): (NodeData<DeskIssue>, [String]) = try await graphQL(IssueAPI.detail, ["id": id])
        guard let row = result.node, row.id == id, errors.isEmpty else {
            throw GitHubError.graphQL(errors.first ?? L10n.t("이슈를 열 수 없습니다. 삭제 여부와 접근 권한을 확인해 주세요."))
        }
        return row
    }

    func issueComments(_ id: String) async throws -> [IssueComment] {
        struct Thread: Decodable { let comments: Conn<IssueComment> }
        return try await issuePages(IssueAPI.comments, id: id) { (node: Thread) in node.comments }
    }

    func options(_ field: IssueField, repositoryID: String) async throws -> [IssueOption] {
        struct Options: Decodable { let choices: Conn<IssueOption> }
        let query = """
        query IssueOptions($id: ID!, $cursor: String) {
          node(id: $id) { ... on Repository { choices: \(field.selection) } }
        }
        """
        return try await issuePages(query, id: repositoryID) { (node: Options) in node.choices }
    }

    func issuePages<Node: Decodable & Sendable, Item: Decodable>(
        _ query: String, id: String, describeError: (GQLErrorItem) -> String = { $0.message },
        pick: (Node) -> Conn<Item>
    ) async throws -> [Item] {
        var items: [Item] = []
        var cursor: Any = NSNull()
        var seen = Set<String>()
        while true {
            try Task.checkCancellation()
            let result = try await graphQLEnvelope(query, ["id": id, "cursor": cursor], as: NodeData<Node>.self)
            if let error = result.errors?.first { throw GitHubError.graphQL(describeError(error)) }
            guard let node = result.data?.node else { throw GitHubError.graphQL(L10n.t("항목을 불러올 수 없습니다.")) }
            let page = pick(node)
            items += page.list
            guard let next = try page.pageInfo?.next(seen: &seen) else { return items }
            cursor = next
        }
    }
}

extension GitHubClient {
    func writeIssue(_ query: String, _ input: [String: Any]) async throws -> DeskIssue {
        struct Result: Decodable {
            struct Payload: Decodable { let issue: DeskIssue? }
            let result: Payload?
        }
        let (response, errors): (Result, [String]) = try await graphQL(query, ["input": input])
        guard let issue = response.result?.issue, errors.isEmpty else {
            throw GitHubError.graphQL(errors.first ?? L10n.t("이슈 저장을 확인하지 못했습니다."))
        }
        return issue
    }

    func changeMembership(_ id: String, field: IssueField, option: String, remove: Bool) async throws -> DeskIssue {
        let labels = field == .labels
        let verb = remove ? "remove" : "add"
        let object = labels ? "labelable" : "assignable"
        let action = verb + (labels ? "Labels" : "Assignees") + (remove ? "From" : "To") +
            (labels ? "Labelable" : "Assignable")
        let type = action.prefix(1).uppercased() + action.dropFirst() + "Input!"
        let query = """
        mutation ChangeIssueField($input: \(type)) {
          result: \(action)(input: $input) { issue: \(object) { ... on Issue { \(IssueAPI.fields) body } } }
        }
        """
        return try await writeIssue(query, [object + "Id": id, labels ? "labelIds" : "assigneeIds": [option]])
    }

    func writeComment(_ id: String, editing: String?, body: String) async throws -> IssueComment {
        struct Result: Decodable {
            struct Payload: Decodable {
                let commentEdge: NodeData<IssueComment>?
                let issueComment: IssueComment?
            }
            let result: Payload?
        }
        let query = editing == nil ? IssueAPI.addComment : IssueAPI.editComment
        let input = [editing == nil ? "subjectId" : "id": editing ?? id, "body": body]
        let (response, errors): (Result, [String]) = try await graphQL(query, ["input": input])
        guard let saved = response.result?.issueComment ?? response.result?.commentEdge?.node,
              editing == nil || saved.id == editing, errors.isEmpty else {
            throw GitHubError.graphQL(errors.first ?? L10n.t("댓글 저장을 확인하지 못했습니다."))
        }
        return saved
    }
}
