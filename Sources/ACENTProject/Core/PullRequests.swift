import Foundation
import Observation

struct PullTarget: Identifiable, Equatable {
    let id: String
    let repo: String
    let number: Int

    var reference: String { "\(repo)#\(number)" }
}

enum MergeMethod: String, CaseIterable, Identifiable {
    case merge = "MERGE", squash = "SQUASH", rebase = "REBASE"
    var id: String { rawValue }
    var label: String {
        switch self {
        case .merge: return L10n.t("병합 커밋")
        case .squash: return L10n.t("스쿼시 병합")
        case .rebase: return L10n.t("리베이스 병합")
        }
    }
}

struct PullDetail: Decodable {
    struct CheckRestriction: OptionSet, Decodable {
        let rawValue: Int
        static let rollup = Self(rawValue: 1)
        static let reviewCommit = Self(rawValue: 2)
        static let unscoped = Self(rawValue: 4)

        var omitted: Self {
            contains(.unscoped) ? [.rollup, .reviewCommit] : self
        }

        var message: String {
            if contains(.unscoped) {
                return L10n.t("부분 조회 · 읽기 전용 · 오류 경로가 불분명해 최근 리뷰 커밋과 검사 결과를 제외했습니다.")
            }
            var missing: [String] = []
            if contains(.reviewCommit) { missing.append(L10n.t("내 최근 리뷰의 커밋 (node.viewerLatestReview.commit)")) }
            if contains(.rollup) { missing.append(L10n.t("검사 결과 (node.statusCheckRollup)")) }
            return L10n.partialMissing(missing.joined(separator: L10n.andJoin()))
        }
    }

    struct Repository: Decodable {
        let nameWithOwner: String
        let isArchived: Bool
        let viewerPermission: String?
        let mergeCommitAllowed: Bool
        let squashMergeAllowed: Bool
        let rebaseMergeAllowed: Bool

        var writable: Bool { !isArchived && ["ADMIN", "MAINTAIN", "WRITE"].contains(viewerPermission ?? "") }
    }
    struct Review: Decodable {
        struct Commit: Decodable { let oid: String }
        let id: String
        let state: String
        var commit: Commit?
    }

    let id: String
    let repository: Repository
    let number: Int
    let title: String
    let url: URL
    let author: OptLoginNode?
    let state: String
    let body: String
    let headRefName: String
    let headRefOid: String
    let baseRefName: String
    let baseRefOid: String
    let isDraft: Bool
    let locked: Bool
    let viewerDidAuthor: Bool
    private(set) var viewerLatestReview: Review?
    let reviewDecision: String?
    private(set) var statusCheckRollup: RollupNode?
    private(set) var checkRestriction: CheckRestriction?
    let mergeable: String
    let mergeStateStatus: String
    let isInMergeQueue: Bool
    let changedFiles: Int
    let additions: Int
    let deletions: Int
    let comments: CountNode

    var target: PullTarget { PullTarget(id: id, repo: repository.nameWithOwner, number: number) }
    var canComment: Bool { checkRestriction == nil && !repository.isArchived && (!locked || repository.writable) }

    mutating func restrictChecks(_ reason: CheckRestriction) {
        if reason.omitted.contains(.rollup) { statusCheckRollup = nil }
        if reason.omitted.contains(.reviewCommit) { viewerLatestReview?.commit = nil }
        checkRestriction = reason
    }

    var approved: Bool {
        viewerLatestReview?.state == "APPROVED" && viewerLatestReview?.commit?.oid == headRefOid
    }

    var methods: [MergeMethod] {
        MergeMethod.allCases.filter {
            switch $0 {
            case .merge: return repository.mergeCommitAllowed
            case .squash: return repository.squashMergeAllowed
            case .rebase: return repository.rebaseMergeAllowed
            }
        }
    }

    var approvalBlock: String? {
        if checkRestriction != nil { return L10n.t("부분 조회 중에는 승인할 수 없습니다.") }
        if repository.isArchived || state != "OPEN" { return L10n.t("열린 PR만 승인할 수 있습니다.") }
        if viewerDidAuthor { return L10n.t("본인이 작성한 PR입니다.") }
        if isDraft { return L10n.t("초안 상태입니다.") }
        if approved { return L10n.t("이 커밋을 이미 승인했습니다.") }
        if viewerLatestReview?.state == "PENDING" { return L10n.t("작성 중인 리뷰를 GitHub에서 먼저 확인하세요.") }
        return nil
    }

    var mergeBlock: String? {
        if checkRestriction != nil { return L10n.t("부분 조회 중에는 병합할 수 없습니다.") }
        if state != "OPEN" { return state == "MERGED" ? L10n.t("병합된 PR입니다.") : L10n.t("닫힌 PR입니다.") }
        if !repository.writable { return L10n.t("저장소에 쓰기 권한이 필요합니다.") }
        if isDraft { return L10n.t("초안 상태입니다.") }
        if isInMergeQueue { return L10n.t("병합 대기열에서 처리 중입니다.") }
        if mergeable == "CONFLICTING" || mergeStateStatus == "DIRTY" { return L10n.t("충돌을 먼저 해결하세요.") }
        if reviewDecision == "CHANGES_REQUESTED" { return L10n.t("변경 요청이 남아 있습니다.") }
        if reviewDecision == "REVIEW_REQUIRED" { return L10n.t("필수 승인을 기다리고 있습니다.") }
        if mergeStateStatus == "BEHIND" { return L10n.t("대상 브랜치와 동기화가 필요합니다.") }
        if mergeStateStatus == "BLOCKED" { return L10n.t("GitHub 병합 보호 조건을 확인하세요.") }
        if let ci = statusCheckRollup?.state, ci != "SUCCESS" { return L10n.t("CI가 통과해야 병합할 수 있습니다.") }
        if mergeable != "MERGEABLE" || mergeStateStatus != "CLEAN" {
            return L10n.t("병합 가능 여부를 확인할 수 없습니다. 새로고침해 주세요.")
        }
        if methods.isEmpty { return L10n.t("허용된 병합 방식이 없습니다.") }
        return nil
    }

    func sameRevision(as other: PullDetail) -> Bool {
        target == other.target && headRefOid == other.headRefOid && baseRefOid == other.baseRefOid &&
        headRefName == other.headRefName && baseRefName == other.baseRefName
    }
}

struct PullFile: Decodable, Identifiable {
    let filename: String
    let previous_filename: String?
    let status: String
    let additions: Int
    let deletions: Int
    let patch: String?
    var id: String { filename }
}

enum PullAPI {
    static let detail = """
    query PullDetail($id: ID!, $withChecks: Boolean!, $withReviewCommit: Boolean!) {
      node(id: $id) { ... on PullRequest {
        id number title url author { login } state body isDraft locked
        headRefName headRefOid baseRefName baseRefOid viewerDidAuthor
        viewerLatestReview { id state commit @include(if: $withReviewCommit) { oid } }
        reviewDecision statusCheckRollup @include(if: $withChecks) { state } mergeable mergeStateStatus isInMergeQueue
        changedFiles additions deletions comments { totalCount }
        repository { nameWithOwner viewerPermission isArchived mergeCommitAllowed squashMergeAllowed rebaseMergeAllowed }
      } }
    }
    """
    static let comments = """
    query PullComments($id: ID!, $cursor: String) {
      node(id: $id) { ... on PullRequest {
        comments(first: 100, after: $cursor) { pageInfo { hasNextPage endCursor } nodes { \(IssueAPI.commentFields) } }
      } }
    }
    """
    static let approve = """
    mutation ApprovePull($input: AddPullRequestReviewInput!) {
      addPullRequestReview(input: $input) { pullRequestReview { id state commit { oid } } }
    }
    """
    static let merge = """
    mutation MergePull($input: MergePullRequestInput!) {
      mergePullRequest(input: $input) { pullRequest { id merged } }
    }
    """
}

extension GitHubClient {
    func pull(_ target: PullTarget) async throws -> PullDetail {
        func fetch(omitting fields: PullDetail.CheckRestriction = []) async throws -> GQLEnvelope<NodeData<PullDetail>> {
            try Task.checkCancellation()
            let variables: [String: Any] = ["id": target.id, "withChecks": !fields.contains(.rollup),
                                            "withReviewCommit": !fields.contains(.reviewCommit)]
            let result = try await graphQLEnvelope(PullAPI.detail, variables, as: NodeData<PullDetail>.self)
            if let node = result.data?.node, node.target != target {
                throw GitHubError.graphQL(L10n.t("저장소와 PR 번호를 확인할 수 없습니다."))
            }
            return result
        }

        let result = try await fetch()
        var restrictions: PullDetail.CheckRestriction = []
        for error in result.errors ?? [] {
            guard let field = error.optionalPullField else { throw GitHubError.graphQL(error.pullDiagnostic) }
            restrictions.insert(field)
        }
        if restrictions.isEmpty {
            guard let node = result.data?.node else { throw GitHubError.graphQL(L10n.t("PR을 확인할 수 없습니다.")) }
            return node
        }
        if !restrictions.contains(.unscoped), var node = result.data?.node {
            node.restrictChecks(restrictions)
            return node
        }
        let omitted = restrictions.omitted
        let reduced = try await fetch(omitting: omitted)
        for error in reduced.errors ?? [] {
            guard let field = error.optionalPullField, field != .unscoped, !omitted.contains(field) else {
                throw GitHubError.graphQL(error.pullDiagnostic)
            }
            restrictions.insert(field)
        }
        guard var node = reduced.data?.node else { throw GitHubError.graphQL(L10n.t("PR 기본 정보를 확인할 수 없습니다.")) }
        node.restrictChecks(restrictions)
        return node
    }

    func pullComments(_ target: PullTarget) async throws -> [IssueComment] {
        struct Thread: Decodable { let comments: Conn<IssueComment> }
        return try await issuePages(PullAPI.comments, id: target.id, describeError: { $0.pullDiagnostic }) {
            (node: Thread) in node.comments
        }
    }

    func approve(_ pull: PullDetail) async throws -> String {
        struct Result: Decodable {
            struct Payload: Decodable { let pullRequestReview: PullDetail.Review? }
            let addPullRequestReview: Payload?
        }
        let input = ["pullRequestId": pull.id, "commitOID": pull.headRefOid, "event": "APPROVE"]
        let (result, errors): (Result, [String]) = try await graphQL(PullAPI.approve, ["input": input])
        guard errors.isEmpty, let review = result.addPullRequestReview?.pullRequestReview,
              review.state == "APPROVED", review.commit?.oid == pull.headRefOid else {
            throw GitHubError.graphQL(errors.first ?? L10n.t("승인한 커밋을 확인하지 못했습니다."))
        }
        return review.id
    }

    func merge(_ pull: PullDetail, method: MergeMethod) async throws {
        struct Result: Decodable {
            struct Payload: Decodable {
                struct Merged: Decodable { let id: String; let merged: Bool }
                let pullRequest: Merged?
            }
            let mergePullRequest: Payload?
        }
        let input = ["pullRequestId": pull.id, "expectedHeadOid": pull.headRefOid, "mergeMethod": method.rawValue]
        let (result, errors): (Result, [String]) = try await graphQL(PullAPI.merge, ["input": input])
        guard errors.isEmpty, let saved = result.mergePullRequest?.pullRequest, saved.id == pull.id, saved.merged else {
            throw GitHubError.graphQL(errors.first ?? L10n.t("GitHub에서 병합을 확인하지 못했습니다."))
        }
    }
}

private extension GQLErrorItem {
    var optionalPullField: PullDetail.CheckRestriction? {
        guard isAccessDenied else { return nil }
        guard let path, !path.isEmpty else { return .unscoped }
        let rollup: [PathPart] = [.field("node"), .field("statusCheckRollup")]
        let commit: [PathPart] = [.field("node"), .field("viewerLatestReview"), .field("commit")]
        if path == rollup || path == rollup + [.field("state")] { return .rollup }
        if path == commit || path == commit + [.field("oid")] { return .reviewCommit }
        return nil
    }

    var pullDiagnostic: String {
        let location = (path ?? []).map { part -> String in
            switch part {
            case .field(let name): return name
            case .index(let index): return String(index)
            case .unknown: return "?"
            }
        }.joined(separator: ".")
        let reason = isAccessDenied ? L10n.t("현재 연결로 이 정보를 읽을 수 없습니다.") : message
        return location.isEmpty ? reason : "\(reason) (\(location))"
    }
}
