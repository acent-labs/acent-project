import Foundation

package struct IssueOption: Decodable, Identifiable, Hashable {

    package init(id: String, name: String, color: String?) {
        self.id = id

        self.name = name

        self.color = color

    }

    package let id: String
    package let name: String
    package let color: String?
}

package enum IssueField: String, CaseIterable, Identifiable {
    case assignees = "담당자", labels = "라벨", milestone = "마일스톤"
    package var id: Self { self }
    package var icon: String {
        switch self {
        case .assignees: return "person"
        case .labels: return "tag"
        case .milestone: return "flag"
        }
    }

    package var selection: String {
        switch self {
        case .assignees: return "assignableUsers(first:100, after:$cursor) { pageInfo { hasNextPage endCursor } nodes { id name:login } }"
        case .labels: return "labels(first:100, after:$cursor) { pageInfo { hasNextPage endCursor } nodes { id name color } }"
        case .milestone: return "milestones(first:100, after:$cursor, states:[OPEN]) { pageInfo { hasNextPage endCursor } nodes { id name:title } }"
        }
    }
}

package struct DeskIssue: Decodable, Identifiable {

    package init(id: String, createdParent: ParentID?, repository: Repository, number: Int, title: String, body: String?, url: URL, state: String, updatedAt: String, author: OptLoginNode?, labels: Conn<IssueOption>, assignees: Conn<IssueOption>, milestone: IssueOption?, comments: CountNode, locked: Bool, viewerCanUpdate: Bool, viewerCanAssign: Bool, viewerCanLabel: Bool, viewerCanSetMilestone: Bool, viewerCanClose: Bool, viewerCanReopen: Bool) {
        self.id = id

        self.createdParent = createdParent

        self.repository = repository

        self.number = number

        self.title = title

        self.body = body

        self.url = url

        self.state = state

        self.updatedAt = updatedAt

        self.author = author

        self.labels = labels

        self.assignees = assignees

        self.milestone = milestone

        self.comments = comments

        self.locked = locked

        self.viewerCanUpdate = viewerCanUpdate

        self.viewerCanAssign = viewerCanAssign

        self.viewerCanLabel = viewerCanLabel

        self.viewerCanSetMilestone = viewerCanSetMilestone

        self.viewerCanClose = viewerCanClose

        self.viewerCanReopen = viewerCanReopen

    }

    package struct ParentID: Decodable {
        package init(id: String) {
            self.id = id
        }

        package let id: String
    }
    package struct Repository: Decodable {
        package init(id: String, nameWithOwner: String, isArchived: Bool, viewerPermission: String?) {
            self.id = id
            self.nameWithOwner = nameWithOwner
            self.isArchived = isArchived
            self.viewerPermission = viewerPermission
        }

        package let id: String
        package let nameWithOwner: String
        package let isArchived: Bool
        package let viewerPermission: String?
    }
    package let id: String
    package let createdParent: ParentID?
    package let repository: Repository
    package let number: Int
    package let title: String
    package let body: String?
    package let url: URL
    package let state: String
    package let updatedAt: String
    package let author: OptLoginNode?
    package let labels: Conn<IssueOption>
    package let assignees: Conn<IssueOption>
    package let milestone: IssueOption?
    package let comments: CountNode
    package let locked: Bool
    package let viewerCanUpdate: Bool
    package let viewerCanAssign: Bool
    package let viewerCanLabel: Bool
    package let viewerCanSetMilestone: Bool
    package let viewerCanClose: Bool
    package let viewerCanReopen: Bool

    package var repo: String { repository.nameWithOwner }
    package var reference: String { "\(repo)#\(number)" }
    package var open: Bool { state == "OPEN" }
    package var editable: Bool { !repository.isArchived && viewerCanUpdate }
    package var canSetState: Bool { !repository.isArchived && (open ? viewerCanClose : viewerCanReopen) }
    package var canComment: Bool {
        !repository.isArchived && (!locked || ["ADMIN", "MAINTAIN", "WRITE"].contains(repository.viewerPermission ?? ""))
    }

    package func values(_ field: IssueField) -> [IssueOption] {
        switch field {
        case .assignees: return assignees.list
        case .labels: return labels.list
        case .milestone: return milestone.map { [$0] } ?? []
        }
    }

    package func canEdit(_ field: IssueField) -> Bool {
        guard !repository.isArchived else { return false }
        switch field {
        case .assignees: return viewerCanAssign
        case .labels: return viewerCanLabel
        case .milestone: return viewerCanSetMilestone
        }
    }
}

package struct IssueComment: Decodable, Identifiable {

    package init(id: String, author: OptLoginNode?, body: String, createdAt: String, updatedAt: String, viewerCanUpdate: Bool) {
        self.id = id

        self.author = author

        self.body = body

        self.createdAt = createdAt

        self.updatedAt = updatedAt

        self.viewerCanUpdate = viewerCanUpdate

    }

    package let id: String
    package let author: OptLoginNode?
    package let body: String
    package let createdAt: String
    package let updatedAt: String
    package let viewerCanUpdate: Bool
}

package enum IssueStateFilter: String, CaseIterable {
    case open = "열림", closed = "닫힘", all = "전체"

    package var parameter: String {
        switch self {
        case .open: return "open"
        case .closed: return "closed"
        case .all: return "all"
        }
    }
}

package enum IssueGrouping: String, CaseIterable {
    case none = "그룹 없음", repo = "저장소", assignee = "담당자"
}

package struct IssueFilter: Equatable {

    package init(repo: String = "", state: IssueStateFilter = .open, search: String = "", person: String = "", label: String = "", milestone: String = "", grouping: IssueGrouping = .none, newest: Bool = true, blockedOnly: Bool = false) {
        self.repo = repo

        self.state = state

        self.search = search

        self.person = person

        self.label = label

        self.milestone = milestone

        self.grouping = grouping

        self.newest = newest

        self.blockedOnly = blockedOnly

    }

    package var repo = ""
    package var state: IssueStateFilter = .open
    package var search = ""
    package var person = ""
    package var label = ""
    package var milestone = ""
    package var grouping: IssueGrouping = .none
    package var newest = true
    package var blockedOnly = false

    package func includes(_ issue: DeskIssue) -> Bool {
        (repo.isEmpty || repo == issue.repo) && (state == .all || issue.open == (state == .open))
    }

    package func matches(_ issue: DeskIssue) -> Bool {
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

    package func groups(_ issues: [DeskIssue]) -> [(name: String, rows: [DeskIssue])] {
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

package enum IssueAPI {
    package static let fields = """
    id title number state url updatedAt locked
    repository { id nameWithOwner isArchived viewerPermission }
    author { login }
    assignees(first: 30) { nodes { id name:login } }
    labels(first: 100) { nodes { id name color } }
    milestone { id name:title }
    comments { totalCount }
    viewerCanUpdate viewerCanAssign viewerCanLabel viewerCanSetMilestone viewerCanClose viewerCanReopen
    """
    package static let list = """
    query IssueRows($ids: [ID!]!) {
      nodes(ids: $ids) { ... on Issue { \(fields) } }
    }
    """
    package static let detail = """
    query IssueDetail($id: ID!) {
      node(id: $id) { ... on Issue { \(fields) body } }
    }
    """
    package static let projectItems = """
    query IssueProjectItems($id: ID!) {
      node(id: $id) {
        ... on Issue {
          projectItems(first: 20) { nodes { id project { id title } } }
        }
      }
    }
    """
    package static let commentFields = "id author { login } body createdAt updatedAt viewerCanUpdate"
    package static let comments = """
    query IssueComments($id: ID!, $cursor: String) {
      node(id: $id) { ... on Issue {
        comments(first: 100, after: $cursor) { pageInfo { hasNextPage endCursor } nodes { \(commentFields) } }
      } }
    }
    """
    package static let create = """
    mutation CreateDeskIssue($input: CreateIssueInput!) {
      result: createIssue(input: $input) { issue { \(fields) body } }
    }
    """
    package static let createChild = """
    mutation CreateChildIssue($input: CreateIssueInput!) {
      result: createIssue(input: $input) { issue { \(fields) body createdParent: parent { id } } }
    }
    """
    package static let update = """
    mutation UpdateDeskIssue($input: UpdateIssueInput!) {
      result: updateIssue(input: $input) { issue { \(fields) body } }
    }
    """
    package static let addComment = """
    mutation AddDeskComment($input: AddCommentInput!) {
      result: addComment(input: $input) { commentEdge { node { \(commentFields) } } }
    }
    """
    package static let editComment = """
    mutation UpdateDeskComment($input: UpdateIssueCommentInput!) {
      result: updateIssueComment(input: $input) { issueComment { \(commentFields) } }
    }
    """
}

package struct IssuePage {

    package init(rows: [DeskIssue], more: Bool, warnings: [String]) {
        self.rows = rows

        self.more = more

        self.warnings = warnings

    }

    package let rows: [DeskIssue]
    package let more: Bool
    package let warnings: [String]
}

package extension GitHubClient {
    package func issuePage(repo: String, state: IssueStateFilter, page: Int) async throws -> IssuePage {
        struct Index: Decodable {
            struct Pull: Decodable {}
            let node_id: String
            let pull_request: Pull?
        }
        struct Result: Decodable {
            let nodes: [DeskIssue?]
        }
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

    package func issue(_ id: String) async throws -> DeskIssue {
        let (result, errors): (NodeData<DeskIssue>, [String]) = try await graphQL(IssueAPI.detail, ["id": id])
        guard let row = result.node, row.id == id, errors.isEmpty else {
            throw GitHubError.graphQL(errors.first ?? L10n.t("이슈를 열 수 없습니다. 삭제 여부와 접근 권한을 확인해 주세요."))
        }
        return row
    }

    package func issueProjectItems(_ id: String) async throws -> [IssueProjectRef] {
        struct Node: Decodable {
            let projectItems: Conn<IssueProjectRef>?
        }
        let (result, errors): (NodeData<Node>, [String]) = try await graphQL(IssueAPI.projectItems, ["id": id])
        guard let node = result.node, errors.isEmpty else {
            throw GitHubError.graphQL(errors.first ?? L10n.t("연결된 프로젝트를 불러오지 못했습니다."))
        }
        return node.projectItems?.list ?? []
    }

    package func issueComments(_ id: String) async throws -> [IssueComment] {
        struct Thread: Decodable {
            let comments: Conn<IssueComment>
        }
        return try await issuePages(IssueAPI.comments, id: id) { (node: Thread) in node.comments }
    }

    package func options(_ field: IssueField, repositoryID: String) async throws -> [IssueOption] {
        struct Options: Decodable {
            let choices: Conn<IssueOption>
        }
        let query = """
        query IssueOptions($id: ID!, $cursor: String) {
          node(id: $id) { ... on Repository { choices: \(field.selection) } }
        }
        """
        return try await issuePages(query, id: repositoryID) { (node: Options) in node.choices }
    }

    package func issuePages<Node: Decodable & Sendable, Item: Decodable>(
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

package extension GitHubClient {
    package func writeIssue(_ query: String, _ input: [String: Any]) async throws -> DeskIssue {
        struct Result: Decodable {
            struct Payload: Decodable {
                let issue: DeskIssue?
            }
            let result: Payload?
        }
        let (response, errors): (Result, [String]) = try await graphQL(query, ["input": input])
        guard let issue = response.result?.issue, errors.isEmpty else {
            throw GitHubError.graphQL(errors.first ?? L10n.t("이슈 저장을 확인하지 못했습니다."))
        }
        return issue
    }

    package func changeMembership(_ id: String, field: IssueField, option: String, remove: Bool) async throws -> DeskIssue {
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

    package func writeComment(_ id: String, editing: String?, body: String) async throws -> IssueComment {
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
