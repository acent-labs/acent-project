import Foundation

/// 이슈에 연결된 PR. 닫힘 연결(`closedByPullRequestsReferences`)과 타임라인 참조·연결을 합친다.
package struct LinkedPull: Identifiable, Equatable, Decodable {
    package init(id: String, number: Int, title: String, url: URL, state: String, isDraft: Bool, reviewDecision: String?, statusCheckRollup: RollupNode?, repository: Repository) {
        self.id = id
        self.number = number
        self.title = title
        self.url = url
        self.state = state
        self.isDraft = isDraft
        self.reviewDecision = reviewDecision
        self.statusCheckRollup = statusCheckRollup
        self.repository = repository
    }

    package struct Repository: Decodable, Equatable {
        package init(nameWithOwner: String) {
            self.nameWithOwner = nameWithOwner
        }

        package let nameWithOwner: String
    }

    package let id: String
    package let number: Int
    package let title: String
    package let url: URL
    package let state: String
    package let isDraft: Bool
    package let reviewDecision: String?
    package let statusCheckRollup: RollupNode?
    package let repository: Repository

    package var repo: String { repository.nameWithOwner }
    package var reference: String { "\(repo)#\(number)" }
    package var target: PullTarget { PullTarget(id: id, repo: repo, number: number) }
    package var ci: String? { statusCheckRollup?.state }

    package var stateLabel: String {
        if state == "MERGED" { return L10n.t("병합됨") }
        if state == "CLOSED" { return L10n.t("닫힘") }
        if isDraft { return L10n.t("초안") }
        return L10n.t("열림")
    }
}

package enum LinkedPullEvent: Equatable {
    case referenced(LinkedPull)
    case connected(LinkedPull)
    case disconnected(String)
}

package enum LinkedPulls {
    /// 닫힘 연결을 앞에 두고, 타임라인에서 참조·연결된 PR을 더한다. 연결 해제된 PR은 닫힘 연결이 아니면 뺀다.
    package static func merge(closing: [LinkedPull], events: [LinkedPullEvent]) -> [LinkedPull] {
        var disconnected = Set<String>()
        var extras: [LinkedPull] = []
        var extraIDs = Set<String>()
        for event in events {
            switch event {
            case .disconnected(let id):
                disconnected.insert(id)
            case .referenced(let pull), .connected(let pull):
                if extraIDs.insert(pull.id).inserted { extras.append(pull) }
            }
        }
        var seen = Set<String>()
        var result: [LinkedPull] = []
        for pull in closing where seen.insert(pull.id).inserted {
            result.append(pull)
        }
        for pull in extras where !disconnected.contains(pull.id) && seen.insert(pull.id).inserted {
            result.append(pull)
        }
        return result.sorted(by: order)
    }

    package static func order(_ lhs: LinkedPull, _ rhs: LinkedPull) -> Bool {
        let left = rank(lhs), right = rank(rhs)
        if left != right { return left < right }
        if lhs.number != rhs.number { return lhs.number > rhs.number }
        return lhs.id < rhs.id
    }

    private static func rank(_ pull: LinkedPull) -> Int {
        if pull.state == "OPEN" && !pull.isDraft { return 0 }
        if pull.state == "OPEN" { return 1 }
        if pull.state == "MERGED" { return 2 }
        return 3
    }
}

package enum LinkedPullAPI {
    package static let pullFields = """
    id number title url state isDraft reviewDecision
    repository { nameWithOwner }
    statusCheckRollup @include(if: $withChecks) { state }
    """

    package static let closing = """
    query LinkedClosingPulls($id: ID!, $cursor: String, $withChecks: Boolean!) {
      node(id: $id) { ... on Issue {
        closedByPullRequestsReferences(first: 50, after: $cursor, includeClosedPrs: true) {
          pageInfo { hasNextPage endCursor }
          nodes { \(pullFields) }
        }
      } }
    }
    """

    package static let timeline = """
    query LinkedTimelinePulls($id: ID!, $cursor: String, $withChecks: Boolean!) {
      node(id: $id) { ... on Issue {
        timelineItems(first: 100, after: $cursor, itemTypes: [CROSS_REFERENCED_EVENT, CONNECTED_EVENT, DISCONNECTED_EVENT]) {
          pageInfo { hasNextPage endCursor }
          nodes {
            __typename
            ... on CrossReferencedEvent {
              source { ... on PullRequest { \(pullFields) } }
            }
            ... on ConnectedEvent {
              subject { ... on PullRequest { \(pullFields) } }
            }
            ... on DisconnectedEvent {
              subject { ... on PullRequest { id } }
            }
          }
        }
      } }
    }
    """
}

/// 타임라인 항목. PR이 아닌 참조는 건너뛴다.
package struct LinkedPullTimelineNode: Decodable {
    package init(__typename: String?, source: Subject?, subject: Subject?) {
        self.__typename = __typename
        self.source = source
        self.subject = subject
    }

    package struct Subject: Decodable {
        package init(id: String?, number: Int?, title: String?, url: URL?, state: String?, isDraft: Bool?, reviewDecision: String?, statusCheckRollup: RollupNode?, repository: LinkedPull.Repository?) {
            self.id = id
            self.number = number
            self.title = title
            self.url = url
            self.state = state
            self.isDraft = isDraft
            self.reviewDecision = reviewDecision
            self.statusCheckRollup = statusCheckRollup
            self.repository = repository
        }

        package let id: String?
        package let number: Int?
        package let title: String?
        package let url: URL?
        package let state: String?
        package let isDraft: Bool?
        package let reviewDecision: String?
        package let statusCheckRollup: RollupNode?
        package let repository: LinkedPull.Repository?

        package var pull: LinkedPull? {
            guard let id, let number, let title, let url, let state, let isDraft, let repository else { return nil }
            return LinkedPull(id: id, number: number, title: title, url: url, state: state, isDraft: isDraft,
                              reviewDecision: reviewDecision, statusCheckRollup: statusCheckRollup, repository: repository)
        }
    }

    package let __typename: String?
    package let source: Subject?
    package let subject: Subject?

    package var event: LinkedPullEvent? {
        switch __typename {
        case "CrossReferencedEvent":
            return source?.pull.map(LinkedPullEvent.referenced)
        case "ConnectedEvent":
            return subject?.pull.map(LinkedPullEvent.connected)
        case "DisconnectedEvent":
            return subject?.id.map(LinkedPullEvent.disconnected)
        default:
            return nil
        }
    }
}

package extension GitHubClient {
    /// 이슈 본문 조회와 분리한다. 검사 권한이 없어도 PR 목록은 남긴다.
    package func linkedPulls(_ id: String) async throws -> [LinkedPull] {
        var closing: [LinkedPull] = []
        var events: [LinkedPullEvent] = []
        var closingError: Error?
        var timelineError: Error?
        do { closing = try await linkedClosingPulls(id) }
        catch { closingError = error }
        do { events = try await linkedTimelineEvents(id) }
        catch { timelineError = error }
        let merged = LinkedPulls.merge(closing: closing, events: events)
        if merged.isEmpty, let error = closingError ?? timelineError {
            throw error
        }
        return merged
    }

    private func linkedClosingPulls(_ id: String) async throws -> [LinkedPull] {
        struct Node: Decodable {
            let closedByPullRequestsReferences: Conn<LinkedPull>?
        }
        return try await linkedPullPages(LinkedPullAPI.closing, id: id) { (node: Node) in
            node.closedByPullRequestsReferences ?? Conn(nodes: [], pageInfo: nil, totalCount: 0)
        }
    }

    private func linkedTimelineEvents(_ id: String) async throws -> [LinkedPullEvent] {
        struct Node: Decodable {
            let timelineItems: Conn<LinkedPullTimelineNode>?
        }
        var events: [LinkedPullEvent] = []
        var cursor: Any = NSNull()
        var seen = Set<String>()
        var withChecks = true
        var retriedChecks = false
        while true {
            try Task.checkCancellation()
            let result = try await graphQLEnvelope(
                LinkedPullAPI.timeline, ["id": id, "cursor": cursor, "withChecks": withChecks],
                as: NodeData<Node>.self)
            if withChecks, result.errors?.contains(where: \.linkedPullChecksDenied) == true, !retriedChecks {
                retriedChecks = true
                withChecks = false
                cursor = NSNull()
                seen = []
                events = []
                continue
            }
            if let error = result.errors?.first, result.data?.node == nil {
                throw GitHubError.graphQL(error.message)
            }
            guard let node = result.data?.node else {
                throw GitHubError.graphQL(result.errors?.first?.message ?? L10n.t("연결된 PR을 불러오지 못했습니다."))
            }
            let page = node.timelineItems ?? Conn(nodes: [], pageInfo: nil, totalCount: 0)
            events += page.list.compactMap(\.event)
            guard let next = try page.pageInfo?.next(seen: &seen) else { return events }
            cursor = next
        }
    }

    private func linkedPullPages<Node: Decodable>(
        _ query: String, id: String, pick: (Node) -> Conn<LinkedPull>
    ) async throws -> [LinkedPull] {
        var items: [LinkedPull] = []
        var cursor: Any = NSNull()
        var seen = Set<String>()
        var withChecks = true
        var retriedChecks = false
        while true {
            try Task.checkCancellation()
            let result = try await graphQLEnvelope(
                query, ["id": id, "cursor": cursor, "withChecks": withChecks], as: NodeData<Node>.self)
            if withChecks, result.errors?.contains(where: \.linkedPullChecksDenied) == true, !retriedChecks {
                retriedChecks = true
                withChecks = false
                cursor = NSNull()
                seen = []
                items = []
                continue
            }
            if let error = result.errors?.first, result.data?.node == nil {
                throw GitHubError.graphQL(error.message)
            }
            guard let node = result.data?.node else {
                throw GitHubError.graphQL(result.errors?.first?.message ?? L10n.t("연결된 PR을 불러오지 못했습니다."))
            }
            let page = pick(node)
            items += page.list
            guard let next = try page.pageInfo?.next(seen: &seen) else { return items }
            cursor = next
        }
    }
}

private extension GQLErrorItem {
    package var linkedPullChecksDenied: Bool {
        guard isAccessDenied else { return false }
        let names = (path ?? []).compactMap { part -> String? in
            if case .field(let name) = part { return name }
            return nil
        }
        return names.contains("statusCheckRollup") || path == nil || path?.isEmpty == true
    }
}
