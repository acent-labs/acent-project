import Foundation

struct ChildProgress: Decodable, Equatable {
    let completed: Int
    let total: Int
    let percentCompleted: Int
}

struct DependencyCounts: Decodable {
    let blockedBy: Int
    let blocking: Int
    let totalBlockedBy: Int
    let totalBlocking: Int
}

struct RelationSummary: Decodable {
    struct Parent: Decodable {
        let number: Int
        let repository: NWONode
    }
    let id: String
    let parent: Parent?
    let subIssuesSummary: ChildProgress
    let issueDependenciesSummary: DependencyCounts

    var hasLinks: Bool {
        parent != nil || subIssuesSummary.total > 0 || issueDependenciesSummary.totalBlockedBy > 0 ||
            issueDependenciesSummary.totalBlocking > 0
    }
}

struct RelatedIssue: Decodable, Identifiable {
    let id: String
    let number: Int
    let title: String
    let state: String
    let repository: DeskIssue.Repository
    let viewerCanUpdateMetadata: Bool?
    let subIssuesSummary: ChildProgress?

    var reference: String { "\(repository.nameWithOwner)#\(number)" }
    var open: Bool { state == "OPEN" }
    var canManage: Bool {
        !repository.isArchived && (viewerCanUpdateMetadata ??
            ["ADMIN", "MAINTAIN", "WRITE", "TRIAGE"].contains(repository.viewerPermission ?? ""))
    }

    func sameIssue(as other: RelatedIssue) -> Bool {
        id == other.id && repository.id == other.repository.id && number == other.number &&
            repository.nameWithOwner.lowercased() == other.repository.nameWithOwner.lowercased()
    }
}

enum RelationKind: String, CaseIterable, Identifiable {
    case parent = "상위 이슈"
    case child = "하위 이슈"
    case blockedBy = "선행 이슈"
    case blocking = "이 이슈가 막는 작업"

    var id: Self { self }
    var section: Self { self == .parent ? .child : self }
    var hierarchy: Bool { section == .child }
    var reversed: Bool { self == .parent || self == .blocking }
    var empty: String {
        switch self {
        case .parent: return L10n.t("조회 가능한 상위 이슈가 없습니다.")
        case .child: return L10n.t("하위 이슈가 없습니다.")
        case .blockedBy: return L10n.t("등록된 선행 이슈가 없습니다.")
        case .blocking: return L10n.t("이 이슈를 기다리는 작업이 없습니다.")
        }
    }
}

struct RelationGroup {
    let issue: RelatedIssue
    let parent: RelatedIssue?
    let items: [RelatedIssue]
    let dependencies: DependencyCounts?
    let warning: String?

    func links(_ kind: RelationKind) -> [RelatedIssue] {
        kind == .parent ? parent.map { [$0] } ?? [] : items
    }
}

struct IssueAddress: Equatable {
    let owner: String
    let repo: String
    let number: Int

    init?(_ text: String, defaultRepo: String) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let path: [String]
        let digits: String
        if let url = URLComponents(string: value), url.scheme?.lowercased() == "https" {
            let parts = url.path.split(separator: "/").map(String.init)
            guard url.host?.lowercased() == "github.com", url.user == nil, url.password == nil,
                  url.port == nil, parts.count == 4, parts[2] == "issues" else { return nil }
            path = Array(parts.prefix(2))
            digits = parts[3]
        } else {
            let parts = value.split(separator: "#", omittingEmptySubsequences: false)
            guard parts.count <= 2, let last = parts.last else { return nil }
            let source = parts.count == 2 && !parts[0].isEmpty ? String(parts[0]) : defaultRepo
            path = source.components(separatedBy: "/")
            digits = String(last)
        }
        guard path.count == 2, path.allSatisfy({ part in
            !part.isEmpty && part != "." && part != ".." && part.allSatisfy {
                $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0))
            }
        }), digits.allSatisfy({ $0.isASCII && $0.isNumber }), let n = Int32(digits), n > 0 else { return nil }
        owner = path[0]
        repo = path[1]
        number = Int(n)
    }
}

enum RelationAction: Equatable {
    case add
    case remove
    case before(String)
    case after(String)
}

struct RelationChange: Identifiable {
    enum Operation: String {
        case addSubIssue, removeSubIssue, reprioritizeSubIssue
        case addBlockedBy, removeBlockedBy
    }

    let id = UUID()
    let source: RelatedIssue
    let target: RelatedIssue
    let kind: RelationKind
    let action: RelationAction

    var primary: RelatedIssue { kind.reversed ? target : source }
    var secondary: RelatedIssue { kind.reversed ? source : target }

    var description: String {
        if kind.hierarchy { return L10n.hierarchyLink(parent: primary.reference, child: secondary.reference) }
        return L10n.dependencyLink(blocker: secondary.reference, blocked: primary.reference)
    }

    var operation: Operation {
        switch action {
        case .add: return kind.hierarchy ? .addSubIssue : .addBlockedBy
        case .remove: return kind.hierarchy ? .removeSubIssue : .removeBlockedBy
        case .before, .after: return .reprioritizeSubIssue
        }
    }

    var input: [String: Any] {
        var values: [String: Any] = [
            "issueId": primary.id, kind.hierarchy ? "subIssueId" : "blockingIssueId": secondary.id
        ]
        switch action {
        case .add where kind.hierarchy: values["replaceParent"] = false
        case .before(let id): values["beforeId"] = id
        case .after(let id): values["afterId"] = id
        default: break
        }
        return values
    }

    func matches(_ group: RelationGroup) -> Bool {
        guard group.issue.id == source.id, group.warning == nil else { return false }
        let ids = group.links(kind).map(\.id)
        switch action {
        case .add: return ids.contains(target.id)
        case .remove: return !ids.contains(target.id)
        case .before(let id):
            guard let i = ids.firstIndex(of: target.id) else { return false }
            return i + 1 < ids.count && ids[i + 1] == id
        case .after(let id):
            guard let i = ids.firstIndex(of: target.id) else { return false }
            return i > 0 && ids[i - 1] == id
        }
    }
}

enum RelationError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self { case .message(let text): return text }
    }

    static func explain(_ error: Error) -> String {
        if let problem = error as? RelationError { return problem.localizedDescription }
        if let github = error as? GitHubError {
            switch github {
            case .http(401, _): return L10n.t("GitHub 인증을 확인하고 다시 연결하세요.")
            case .http(403, _): return L10n.t("GitHub가 요청을 거부했습니다. 저장소 권한과 토큰의 Issues 접근 권한을 확인하세요.")
            case .http(404, _): return L10n.t("대상을 찾을 수 없거나 접근 권한이 없습니다.")
            case .http(422, _): return L10n.t("허용되지 않는 관계입니다. 중복, 순환, 계층 제한을 확인하세요.")
            case .rateLimited: return github.localizedDescription
            case .decoding: return L10n.t("GitHub 관계 응답 형식을 읽을 수 없습니다. API 지원 여부를 확인하세요.")
            case .graphQL(let text):
                let lower = text.lowercased()
                if ["undefinedfield", "doesn't exist", "cannot query", "unknown type", "not defined", "not supported"].contains(where: lower.contains) {
                    return L10n.t("현재 GitHub API에서 이 관계 기능을 지원하지 않습니다.")
                }
                if ["permission", "forbidden", "scope", "accessible", "authorized"].contains(where: lower.contains) {
                    return L10n.t("GitHub에서 관계 접근을 허용하지 않았습니다. 저장소와 토큰의 Issues 권한을 확인하세요.")
                }
                return L10n.relationRequestFailed(text)
            default: break
            }
        }
        return error.localizedDescription
    }
}

enum RelationAPI {
    static let fields = """
    id title number state viewerCanUpdateMetadata
    repository { id nameWithOwner isArchived viewerPermission }
    """
    static let progress = "subIssuesSummary { completed total percentCompleted }"
    static let counts = "issueDependenciesSummary { blockedBy blocking totalBlockedBy totalBlocking }"
    static let summaries = """
    query RelationSummaries($ids: [ID!]!) {
      nodes(ids: $ids) { ... on Issue { id parent { number repository { nameWithOwner } } \(progress) \(counts) } }
    }
    """
    static let lookup = """
    query ResolveIssue($owner: String!, $repo: String!, $number: Int!) {
      repository(owner: $owner, name: $repo) {
        issue(number: $number) { \(fields) }
      }
    }
    """
    static let ancestor = """
    query CheckAncestor($id: ID!) {
      node(id: $id) { ... on Issue { id parent { id } } }
    }
    """

    static func page(_ kind: RelationKind) -> String {
        let connection = kind.hierarchy ? "subIssues" : kind == .blockedBy ? "blockedBy" : "blocking"
        let extra = kind.hierarchy ? "\(progress) parent { \(fields) }" : counts
        return """
        query IssueRelations($id: ID!, $cursor: String) {
          node(id: $id) { ... on Issue {
            \(fields) \(extra)
            links: \(connection)(first: 50, after: $cursor) {
              totalCount pageInfo { hasNextPage endCursor }
              nodes { \(fields) \(kind.hierarchy ? progress : "") }
            }
          } }
        }
        """
    }

    static func write(_ operation: RelationChange.Operation) -> String {
        let name = operation.rawValue
        let type = name.prefix(1).uppercased() + name.dropFirst() + "Input!"
        let other: String
        switch operation {
        case .reprioritizeSubIssue: other = ""
        case .addSubIssue, .removeSubIssue: other = "other: subIssue { id }"
        case .addBlockedBy, .removeBlockedBy: other = "other: blockingIssue { id }"
        }
        return """
        mutation EditIssueRelation($input: \(type)) {
          result: \(name)(input: $input) { issue { id } \(other) }
        }
        """
    }
}

extension GitHubClient {
    func checkAncestry(parent: RelationGroup, childID: String?) async throws {
        struct Ancestor: Decodable {
            let id: String
            let parent: DeskIssue.ParentID?
        }
        var seen: Set<String> = [parent.issue.id]
        var ancestorID = parent.parent?.id
        while let id = ancestorID {
            try Task.checkCancellation()
            guard id != childID, seen.insert(id).inserted else {
                throw RelationError.message(L10n.t("상위 이슈를 다시 하위에 연결하면 순환합니다."))
            }
            guard seen.count <= 8 else { throw RelationError.message(L10n.t("GitHub의 하위 이슈 계층은 최대 8단계입니다.")) }
            let (data, errors): (NodeData<Ancestor>, [String]) = try await graphQL(RelationAPI.ancestor, ["id":id])
            guard let node = data.node, node.id == id, errors.isEmpty else {
                throw GitHubError.graphQL(errors.first ?? L10n.t("상위 계층을 확인할 수 없습니다."))
            }
            ancestorID = node.parent?.id
        }
    }

    func relationSummaries(_ ids: [String]) async throws -> ([RelationSummary], [String]) {
        struct Data: Decodable { let nodes: [RelationSummary?] }
        let (result, warnings): (Data, [String]) = try await graphQL(RelationAPI.summaries, ["ids": ids])
        return (result.nodes.compactMap { $0 }, warnings)
    }

    func resolveIssue(_ address: IssueAddress) async throws -> RelatedIssue {
        struct Data: Decodable {
            struct Repo: Decodable { let issue: RelatedIssue? }
            let repository: Repo?
        }
        let variables: [String: Any] = ["owner": address.owner, "repo": address.repo, "number": address.number]
        let (data, errors): (Data, [String]) = try await graphQL(RelationAPI.lookup, variables)
        if let error = errors.first { throw GitHubError.graphQL(error) }
        guard let target = data.repository?.issue, target.number == address.number,
              target.repository.nameWithOwner.lowercased() == "\(address.owner)/\(address.repo)".lowercased() else {
            throw RelationError.message(L10n.t("대상 이슈가 없거나 접근할 수 없습니다. PR은 연결할 수 없습니다."))
        }
        return target
    }

    func relations(for id: String, kind: RelationKind) async throws -> RelationGroup {
        struct Node: Decodable {
            let issue: RelatedIssue
            let parent: RelatedIssue?
            let parentQueried: Bool
            let counts: DependencyCounts?
            let links: Conn<RelatedIssue>

            enum CodingKeys: String, CodingKey { case parent, issueDependenciesSummary, links }
            init(from decoder: Decoder) throws {
                issue = try RelatedIssue(from: decoder)
                let values = try decoder.container(keyedBy: CodingKeys.self)
                parentQueried = values.contains(.parent)
                parent = try values.decodeIfPresent(RelatedIssue.self, forKey: .parent)
                counts = try values.decodeIfPresent(DependencyCounts.self, forKey: .issueDependenciesSummary)
                links = try values.decode(Conn<RelatedIssue>.self, forKey: .links)
            }
        }
        var cursor: Any = NSNull()
        var cursors = Set<String>()
        var seen = Set<String>()
        var items: [RelatedIssue] = []
        var first: Node?
        var warning: String?
        while true {
            try Task.checkCancellation()
            let (response, errors): (NodeData<Node>, [String]) = try await graphQL(RelationAPI.page(kind), ["id": id, "cursor": cursor])
            guard let node = response.node, node.issue.id == id else {
                throw GitHubError.graphQL(errors.first ?? L10n.t("관계를 조회할 수 없습니다. 이슈 존재 여부와 접근 권한을 확인하세요."))
            }
            if first == nil { first = node }
            if kind.hierarchy && !node.parentQueried {
                warning = L10n.t("상위 이슈 정보가 응답에 없습니다.")
            }
            if let error = errors.first { warning = RelationError.explain(GitHubError.graphQL(error)) }
            guard let page = node.links.pageInfo, let rows = node.links.nodes else {
                throw RelationError.message(L10n.t("관계 목록을 끝까지 확인하지 못했습니다."))
            }
            for row in rows {
                guard let row, row.id != id, seen.insert(row.id).inserted else {
                    warning = L10n.t("표시할 수 없거나 중복된 관계가 있습니다.")
                    continue
                }
                items.append(row)
            }
            guard let next = try page.next(seen: &cursors) else { break }
            cursor = next
        }
        guard let result = first else { throw RelationError.message(L10n.t("관계 응답이 없습니다.")) }
        let total: Int?
        switch kind {
        case .child, .parent: total = result.issue.subIssuesSummary?.total
        case .blockedBy: total = result.counts?.totalBlockedBy
        case .blocking: total = result.counts?.totalBlocking
        }
        if total != items.count || result.links.totalCount != items.count {
            warning = warning ?? L10n.t("전체 관계를 확인할 수 없습니다. 접근 권한이나 변경된 항목을 확인하세요.")
        }
        return RelationGroup(issue: result.issue, parent: result.parent, items: items,
                             dependencies: result.counts, warning: warning)
    }

    func writeRelation(_ change: RelationChange) async throws {
        struct Response: Decodable {
            struct Receipt: Decodable { let issue: ID?; let other: ID? }
            struct ID: Decodable { let id: String }
            let result: Receipt?
        }
        let (data, errors): (Response, [String]) = try await graphQL(RelationAPI.write(change.operation), ["input":change.input])
        if let error = errors.first { throw GitHubError.graphQL(error) }
        guard data.result?.issue?.id == change.primary.id,
              change.operation == .reprioritizeSubIssue || data.result?.other?.id == change.secondary.id else {
            throw RelationError.message(L10n.t("GitHub에서 변경한 두 이슈를 확인하지 못했습니다."))
        }
    }
}
