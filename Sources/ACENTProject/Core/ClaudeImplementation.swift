import Foundation

/// Claude 구현 요청의 진행 상태. 브랜치와 PR 상태로 판별한다.
package enum ClaudeImplementationStatus: String, Codable, Equatable, Sendable {
    /// Claude로 구현을 누른 직후. 사용자가 Claude에서 보냈는지는 알 수 없다.
    case awaitingStart
    case started
    /// 이 요청의 브랜치가 푸시됐거나, 아직 초안인 PR이 있다.
    case inProgress
    /// 리뷰할 수 있는 일반 PR이 있다.
    case implemented
    /// 해당 PR이 병합됐다.
    case merged
    /// 해당 PR이 병합되지 않고 닫혔다.
    case closedUnmerged

    package var label: String {
        switch self {
        case .awaitingStart: return L10n.t("시작 확인 전")
        case .started: return L10n.t("세션 시작됨")
        case .inProgress: return L10n.t("진행 중")
        case .implemented: return L10n.t("구현 완료")
        case .merged: return L10n.t("머지 완료")
        case .closedUnmerged: return L10n.t("PR 닫힘")
        }
    }

    package var detail: String {
        switch self {
        case .awaitingStart:
            return L10n.t("Claude에서 보내기를 눌렀는지는 앱이 알 수 없습니다. 요청 브랜치가 보이면 진행 중으로 바뀝니다.")
        case .started:
            return L10n.t("Claude 클라우드 세션이 시작되었습니다. 요청 브랜치가 보이면 진행 중으로 바뀝니다.")
        case .inProgress:
            return L10n.t("요청 브랜치가 푸시되었습니다. 구현이 끝나면 일반 PR이 열립니다.")
        case .implemented:
            return L10n.t("일반 PR이 있습니다. 병합은 앱에서 요청하지 않습니다.")
        case .merged:
            return L10n.t("이 요청의 PR이 병합되었습니다.")
        case .closedUnmerged:
            return L10n.t("이 요청의 PR이 병합되지 않고 닫혔습니다. 다시 구현하려면 Claude로 구현을 누르세요.")
        }
    }

    /// 더 이상 GitHub를 자주 확인할 필요가 없는 상태.
    package var isSettled: Bool {
        switch self {
        case .merged, .closedUnmerged: return true
        case .awaitingStart, .started, .inProgress, .implemented: return false
        }
    }
}

/// 계정별로 저장하는 Claude 구현 요청.
package struct ClaudeImplementationRequest: Codable, Equatable, Identifiable, Sendable {
    package var id: String
    package var login: String
    package var issueID: String
    package var repository: String
    package var issueNumber: Int
    package var startedAt: Date
    package var branchName: String?
    package var branchURL: URL?
    package var pullNumber: Int?
    package var pullID: String?
    package var pullTitle: String?
    package var pullURL: URL?
    package var pullState: String?
    package var pullIsDraft: Bool?
    package var lastCheckedAt: Date?
    /// CLI가 돌려준 클라우드 세션. 없으면 이전 웹 요청이거나 아직 시작 전이다.
    package var sessionID: String?
    package var sessionURL: URL?
    /// 프로세스는 시작됐지만 세션 URL을 확인하지 못했다. 자동으로 다시 시작하지 않는다.
    package var launchUnconfirmed: Bool?

    package init(id: String = UUID().uuidString, login: String, issueID: String, repository: String,
                 issueNumber: Int, startedAt: Date = Date(), branchName: String? = nil, branchURL: URL? = nil,
                 pullNumber: Int? = nil, pullID: String? = nil, pullTitle: String? = nil, pullURL: URL? = nil,
                 pullState: String? = nil, pullIsDraft: Bool? = nil, lastCheckedAt: Date? = nil,
                 sessionID: String? = nil, sessionURL: URL? = nil, launchUnconfirmed: Bool? = nil) {
        self.id = id
        self.login = login
        self.issueID = issueID
        self.repository = repository
        self.issueNumber = issueNumber
        self.startedAt = startedAt
        self.branchName = branchName
        self.branchURL = branchURL
        self.pullNumber = pullNumber
        self.pullID = pullID
        self.pullTitle = pullTitle
        self.pullURL = pullURL
        self.pullState = pullState
        self.pullIsDraft = pullIsDraft
        self.lastCheckedAt = lastCheckedAt
        self.sessionID = sessionID
        self.sessionURL = sessionURL
        self.launchUnconfirmed = launchUnconfirmed
    }

    package var marker: String { ClaudeImplementation.marker(for: id) }
    package var expectedBranch: String { ClaudeImplementation.branchName(for: id) }

    package var status: ClaudeImplementationStatus {
        ClaudeImplementation.status(
            pullState: pullState, isDraft: pullIsDraft, hasPull: pullNumber != nil, hasBranch: branchName != nil,
            hasSession: sessionURL != nil)
    }

    package var pullReference: String? {
        guard let pullNumber else { return nil }
        return "\(repository)#\(pullNumber)"
    }
}

/// GitHub에서 읽은 PR 한 건. 상태 판별에만 쓴다.
package struct ClaudeImplementationPull: Equatable, Sendable {
    package var id: String
    package var number: Int
    package var title: String
    package var url: URL
    package var state: String
    package var isDraft: Bool
    package var createdAt: Date
    package var body: String
    package var repository: String
    package var headRefName: String

    package init(id: String, number: Int, title: String, url: URL, state: String, isDraft: Bool,
                 createdAt: Date, body: String, repository: String, headRefName: String = "") {
        self.id = id
        self.number = number
        self.title = title
        self.url = url
        self.state = state
        self.isDraft = isDraft
        self.createdAt = createdAt
        self.body = body
        self.repository = repository
        self.headRefName = headRefName
    }
}

/// 이슈를 볼 때 GitHub에서 읽은 브랜치와 PR.
package struct ClaudeImplementationSnapshot: Equatable, Sendable {
    package var branchExists: Bool
    package var branchName: String
    package var pulls: [ClaudeImplementationPull]

    package init(branchExists: Bool, branchName: String, pulls: [ClaudeImplementationPull]) {
        self.branchExists = branchExists
        self.branchName = branchName
        self.pulls = pulls
    }
}

package enum ClaudeImplementation {
    /// 요청 시각과 GitHub 생성 시각의 작은 차이만 허용한다.
    package static let clockSkew: TimeInterval = 120
    /// 이슈를 보는 동안의 최소 재조회 간격.
    package static let refreshInterval: TimeInterval = 20
    /// 진행 중일 때 화면을 보고 있으면 다시 확인하는 간격.
    package static let pollInterval: TimeInterval = 45

    package static func marker(for requestID: String) -> String {
        "ACENT-CLAUDE-REQUEST: \(requestID)"
    }

    package static func branchName(for requestID: String) -> String {
        "acent-claude-\(requestID)"
    }

    package static func branchURL(repository: String, branch: String) -> URL? {
        URL(string: "https://github.com/\(repository)/tree/\(branch)")
    }

    package static func status(pullState: String?, isDraft: Bool?, hasPull: Bool, hasBranch: Bool,
                               hasSession: Bool) -> ClaudeImplementationStatus {
        if hasPull {
            if pullState == "MERGED" { return .merged }
            if pullState == "CLOSED" { return .closedUnmerged }
            if isDraft == true { return .inProgress }
            return .implemented
        }
        if hasBranch { return .inProgress }
        return hasSession ? .started : .awaitingStart
    }

    /// 이미 묶인 PR, 요청 브랜치, 표식 순으로 고른다. 번호가 더 긴 이슈나 단순 언급은 버린다.
    package static func match(request: ClaudeImplementationRequest, pulls: [ClaudeImplementationPull]) -> ClaudeImplementationPull? {
        let sameRepo = pulls.filter { $0.repository.caseInsensitiveCompare(request.repository) == .orderedSame }
        if let number = request.pullNumber, let bound = sameRepo.first(where: { $0.number == number }) {
            return bound
        }
        if let headed = sameRepo.first(where: { $0.headRefName == request.expectedBranch }) {
            return headed
        }
        if let marked = sameRepo.first(where: { containsMarker($0, request: request) }) {
            return marked
        }
        let earliest = request.startedAt.addingTimeInterval(-clockSkew)
        let candidates = sameRepo.filter { pull in
            pull.createdAt >= earliest && closesIssue(pull, request: request)
        }
        return candidates.min { lhs, rhs in
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt < rhs.createdAt }
            return lhs.number < rhs.number
        }
    }

    package static func applying(_ snapshot: ClaudeImplementationSnapshot, to request: ClaudeImplementationRequest,
                                checkedAt: Date = Date()) -> ClaudeImplementationRequest {
        var next = request
        next.lastCheckedAt = checkedAt
        if snapshot.branchExists {
            next.branchName = snapshot.branchName
            next.branchURL = branchURL(repository: request.repository, branch: snapshot.branchName)
        }
        if let pull = match(request: next, pulls: snapshot.pulls) {
            next.pullNumber = pull.number
            next.pullID = pull.id
            next.pullTitle = pull.title
            next.pullURL = pull.url
            next.pullState = pull.state
            next.pullIsDraft = pull.isDraft
            if next.branchName == nil, !pull.headRefName.isEmpty {
                next.branchName = pull.headRefName
                next.branchURL = branchURL(repository: request.repository, branch: pull.headRefName)
            }
        }
        return next
    }

    package static func shouldRefresh(_ request: ClaudeImplementationRequest, now: Date = Date(), force: Bool) -> Bool {
        if force { return true }
        if request.status.isSettled { return false }
        guard let last = request.lastCheckedAt else { return true }
        return now.timeIntervalSince(last) >= refreshInterval
    }

    package static func containsMarker(_ pull: ClaudeImplementationPull, request: ClaudeImplementationRequest) -> Bool {
        pull.body.contains(request.marker) || pull.title.contains(request.marker)
    }

    /// `Closes #179`만 인정하고 `#1790`이나 단순 언급은 제외한다.
    package static func closesIssue(_ pull: ClaudeImplementationPull, request: ClaudeImplementationRequest) -> Bool {
        let haystack = pull.title + "\n" + pull.body
        let number = NSRegularExpression.escapedPattern(for: String(request.issueNumber))
        let repo = NSRegularExpression.escapedPattern(for: request.repository)
        let patterns = [
            #"\b(?:closes|fixes|resolves|close|fix|resolve)\s+(?:\#(repo))?#\#(number)(?![0-9])"#,
            #"\b(?:closes|fixes|resolves|close|fix|resolve)\s+https://github\.com/\#(repo)/issues/\#(number)(?![0-9])"#
        ]
        return patterns.contains { pattern in
            haystack.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    package static func parseGitHubDate(_ value: String) -> Date? {
        let withFraction = ISO8601DateFormatter()
        withFraction.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFraction.date(from: value) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: value)
    }
}

/// 계정별 Claude 구현 요청. 토큰은 넣지 않는다.
package enum ClaudeImplementationStore {
    package static func url(login: String, directory: URL) -> URL {
        directory.appendingPathComponent("claude-implementation-\(WorkspaceCacheStore.sanitizedLogin(login)).json")
    }

    package static func load(login: String, directory: URL) -> [String: ClaudeImplementationRequest] {
        let file = url(login: login, directory: directory)
        guard let data = try? Data(contentsOf: file) else { return [:] }
        guard let rows = try? JSONDecoder().decode([ClaudeImplementationRequest].self, from: data) else { return [:] }
        let account = login.trimmingCharacters(in: .whitespacesAndNewlines)
        var result: [String: ClaudeImplementationRequest] = [:]
        for row in rows where row.login.caseInsensitiveCompare(account) == .orderedSame {
            result[row.issueID] = row
        }
        return result
    }

    package static func save(_ requests: [String: ClaudeImplementationRequest], login: String, directory: URL) {
        let rows = requests.values.sorted { $0.startedAt > $1.startedAt }
        guard let data = try? JSONEncoder().encode(rows) else { return }
        WorkspaceCacheStore.write(data, to: url(login: login, directory: directory))
    }
}

package enum ClaudeImplementationAPI {
    package static let pullFields = """
    id number title url state isDraft createdAt body headRefName
    repository { nameWithOwner }
    """

    package static let branchAndHead = """
    query ClaudeBranchAndHead($owner: String!, $name: String!, $qualified: String!, $head: String!) {
      repository(owner: $owner, name: $name) {
        ref(qualifiedName: $qualified) { name }
        pullRequests(headRefName: $head, first: 10, states: [OPEN, CLOSED, MERGED]) {
          nodes { \(pullFields) }
        }
      }
    }
    """

    package static let recent = """
    query ClaudeRecentPulls($owner: String!, $name: String!) {
      repository(owner: $owner, name: $name) {
        pullRequests(first: 30, states: [OPEN, CLOSED, MERGED], orderBy: {field: CREATED_AT, direction: DESC}) {
          nodes { \(pullFields) }
        }
      }
    }
    """

    package static let one = """
    query ClaudePull($owner: String!, $name: String!, $number: Int!) {
      repository(owner: $owner, name: $name) {
        pullRequest(number: $number) { \(pullFields) }
      }
    }
    """

    package static let search = """
    query ClaudePullSearch($query: String!) {
      search(query: $query, type: ISSUE, first: 10) {
        nodes { ... on PullRequest { \(pullFields) } }
      }
    }
    """
}

private struct ClaudePullNode: Decodable {
    var id: String?
    var number: Int?
    var title: String?
    var url: URL?
    var state: String?
    var isDraft: Bool?
    var createdAt: String?
    var body: String?
    var headRefName: String?
    var repository: LinkedPull.Repository?

    var pull: ClaudeImplementationPull? {
        guard let id, let number, let title, let url, let state, let isDraft,
              let createdAt, let date = ClaudeImplementation.parseGitHubDate(createdAt),
              let repository else { return nil }
        return ClaudeImplementationPull(
            id: id, number: number, title: title, url: url, state: state, isDraft: isDraft,
            createdAt: date, body: body ?? "", repository: repository.nameWithOwner,
            headRefName: headRefName ?? "")
    }
}

package extension GitHubClient {
    /// 묶인 PR이 있으면 그 PR만 읽고, 없으면 요청 브랜치와 그 브랜치의 PR을 한 번에 확인한다.
    package func claudeImplementationSnapshot(for request: ClaudeImplementationRequest) async throws -> ClaudeImplementationSnapshot {
        let branch = request.expectedBranch
        if let number = request.pullNumber {
            let pull = try await claudePull(repository: request.repository, number: number)
            return ClaudeImplementationSnapshot(
                branchExists: request.branchName != nil, branchName: request.branchName ?? branch,
                pulls: pull.map { [$0] } ?? [])
        }
        var snapshot = try await claudeBranchAndHead(repository: request.repository, branch: branch)
        if ClaudeImplementation.match(request: request, pulls: snapshot.pulls) == nil {
            let found = try await claudeSearchPulls(marker: request.marker, repository: request.repository)
            for pull in found where !snapshot.pulls.contains(where: { $0.id == pull.id }) {
                snapshot.pulls.append(pull)
            }
        }
        if ClaudeImplementation.match(request: request, pulls: snapshot.pulls) == nil {
            let recent = try await claudeRecentPulls(repository: request.repository)
            for pull in recent where !snapshot.pulls.contains(where: { $0.id == pull.id }) {
                snapshot.pulls.append(pull)
            }
        }
        return snapshot
    }

    private func claudeBranchAndHead(repository: String, branch: String) async throws -> ClaudeImplementationSnapshot {
        struct DataNode: Decodable {
            struct Repo: Decodable {
                struct Ref: Decodable { let name: String? }
                struct Conn: Decodable { let nodes: [ClaudePullNode]? }
                let ref: Ref?
                let pullRequests: Conn?
            }
            let repository: Repo?
        }
        let parts = repository.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2 else {
            return ClaudeImplementationSnapshot(branchExists: false, branchName: branch, pulls: [])
        }
        let (data, _): (DataNode, [String]) = try await graphQL(
            ClaudeImplementationAPI.branchAndHead,
            ["owner": parts[0], "name": parts[1], "qualified": "refs/heads/\(branch)", "head": branch])
        return ClaudeImplementationSnapshot(
            branchExists: data.repository?.ref?.name != nil,
            branchName: branch,
            pulls: (data.repository?.pullRequests?.nodes ?? []).compactMap(\.pull))
    }

    private func claudeRecentPulls(repository: String) async throws -> [ClaudeImplementationPull] {
        struct DataNode: Decodable {
            struct Repo: Decodable {
                struct Conn: Decodable { let nodes: [ClaudePullNode]? }
                let pullRequests: Conn?
            }
            let repository: Repo?
        }
        let parts = repository.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return [] }
        let (data, _): (DataNode, [String]) = try await graphQL(
            ClaudeImplementationAPI.recent, ["owner": parts[0], "name": parts[1]])
        return (data.repository?.pullRequests?.nodes ?? []).compactMap(\.pull)
    }

    private func claudePull(repository: String, number: Int) async throws -> ClaudeImplementationPull? {
        struct DataNode: Decodable {
            struct Repo: Decodable { let pullRequest: ClaudePullNode? }
            let repository: Repo?
        }
        let parts = repository.split(separator: "/", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        let (data, _): (DataNode, [String]) = try await graphQL(
            ClaudeImplementationAPI.one, ["owner": parts[0], "name": parts[1], "number": number])
        return data.repository?.pullRequest?.pull
    }

    private func claudeSearchPulls(marker: String, repository: String) async throws -> [ClaudeImplementationPull] {
        struct DataNode: Decodable {
            struct Search: Decodable { let nodes: [ClaudePullNode]? }
            let search: Search?
        }
        let query = "repo:\(repository) is:pr \"\(marker)\""
        let (data, _): (DataNode, [String]) = try await graphQL(ClaudeImplementationAPI.search, ["query": query])
        return (data.search?.nodes ?? []).compactMap(\.pull)
    }
}
