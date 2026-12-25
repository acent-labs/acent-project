import Foundation
import Observation

package struct PullTarget: Identifiable, Equatable {

    package init(id: String, repo: String, number: Int) {
        self.id = id

        self.repo = repo

        self.number = number

    }

    package let id: String
    package let repo: String
    package let number: Int

    package var reference: String { "\(repo)#\(number)" }
}

package enum MergeMethod: String, CaseIterable, Identifiable {
    case merge = "MERGE", squash = "SQUASH", rebase = "REBASE"
    package var id: String { rawValue }
    package var label: String {
        switch self {
        case .merge: return L10n.t("병합 커밋")
        case .squash: return L10n.t("스쿼시 병합")
        case .rebase: return L10n.t("리베이스 병합")
        }
    }
}

package struct PullDetail: Decodable {

    package init(id: String, repository: Repository, number: Int, title: String, url: URL, author: OptLoginNode?, state: String, body: String, headRefName: String, headRefOid: String, baseRefName: String, baseRefOid: String, isDraft: Bool, locked: Bool, viewerDidAuthor: Bool, viewerLatestReview: Review?, reviewDecision: String?, statusCheckRollup: RollupNode?, checkRestriction: CheckRestriction?, mergeable: String, mergeStateStatus: String, isInMergeQueue: Bool, changedFiles: Int, additions: Int, deletions: Int, comments: CountNode) {
        self.id = id

        self.repository = repository

        self.number = number

        self.title = title

        self.url = url

        self.author = author

        self.state = state

        self.body = body

        self.headRefName = headRefName

        self.headRefOid = headRefOid

        self.baseRefName = baseRefName

        self.baseRefOid = baseRefOid

        self.isDraft = isDraft

        self.locked = locked

        self.viewerDidAuthor = viewerDidAuthor

        self.viewerLatestReview = viewerLatestReview

        self.reviewDecision = reviewDecision

        self.statusCheckRollup = statusCheckRollup

        self.checkRestriction = checkRestriction

        self.mergeable = mergeable

        self.mergeStateStatus = mergeStateStatus

        self.isInMergeQueue = isInMergeQueue

        self.changedFiles = changedFiles

        self.additions = additions

        self.deletions = deletions

        self.comments = comments

    }

    package struct CheckRestriction: OptionSet, Decodable {
        package let rawValue: Int
        package init(rawValue: Int) { self.rawValue = rawValue }
        package static let rollup = Self(rawValue: 1)
        package static let reviewCommit = Self(rawValue: 2)
        package static let unscoped = Self(rawValue: 4)

        package var omitted: Self {
            contains(.unscoped) ? [.rollup, .reviewCommit] : self
        }

        package var message: String {
            if contains(.unscoped) {
                return L10n.t("부분 조회 · 읽기 전용 · 오류 경로가 불분명해 최근 리뷰 커밋과 검사 결과를 제외했습니다.")
            }
            var missing: [String] = []
            if contains(.reviewCommit) { missing.append(L10n.t("내 최근 리뷰의 커밋 (node.viewerLatestReview.commit)")) }
            if contains(.rollup) { missing.append(L10n.t("검사 결과 (node.statusCheckRollup)")) }
            return L10n.partialMissing(missing.joined(separator: L10n.andJoin()))
        }
    }

    package struct Repository: Decodable {

        package init(nameWithOwner: String, isArchived: Bool, viewerPermission: String?, mergeCommitAllowed: Bool, squashMergeAllowed: Bool, rebaseMergeAllowed: Bool) {
            self.nameWithOwner = nameWithOwner

            self.isArchived = isArchived

            self.viewerPermission = viewerPermission

            self.mergeCommitAllowed = mergeCommitAllowed

            self.squashMergeAllowed = squashMergeAllowed

            self.rebaseMergeAllowed = rebaseMergeAllowed

        }

        package let nameWithOwner: String
        package let isArchived: Bool
        package let viewerPermission: String?
        package let mergeCommitAllowed: Bool
        package let squashMergeAllowed: Bool
        package let rebaseMergeAllowed: Bool

        package var writable: Bool { !isArchived && ["ADMIN", "MAINTAIN", "WRITE"].contains(viewerPermission ?? "") }
    }
    package struct Review: Decodable {
        package init(id: String, state: String, commit: Commit?) {
            self.id = id
            self.state = state
            self.commit = commit
        }

        package struct Commit: Decodable {
            package init(oid: String) {
                self.oid = oid
            }

            package let oid: String
        }
        package let id: String
        package let state: String
        package var commit: Commit?
    }

    package let id: String
    package let repository: Repository
    package let number: Int
    package let title: String
    package let url: URL
    package let author: OptLoginNode?
    package let state: String
    package let body: String
    package let headRefName: String
    package let headRefOid: String
    package let baseRefName: String
    package let baseRefOid: String
    package let isDraft: Bool
    package let locked: Bool
    package let viewerDidAuthor: Bool
    package private(set) var viewerLatestReview: Review?
    package let reviewDecision: String?
    package private(set) var statusCheckRollup: RollupNode?
    package private(set) var checkRestriction: CheckRestriction?
    package let mergeable: String
    package let mergeStateStatus: String
    package let isInMergeQueue: Bool
    package let changedFiles: Int
    package let additions: Int
    package let deletions: Int
    package let comments: CountNode

    package var target: PullTarget { PullTarget(id: id, repo: repository.nameWithOwner, number: number) }
    package var canComment: Bool { checkRestriction == nil && !repository.isArchived && (!locked || repository.writable) }

    package mutating func restrictChecks(_ reason: CheckRestriction) {
        if reason.omitted.contains(.rollup) { statusCheckRollup = nil }
        if reason.omitted.contains(.reviewCommit) { viewerLatestReview?.commit = nil }
        checkRestriction = reason
    }

    package var approved: Bool {
        viewerLatestReview?.state == "APPROVED" && viewerLatestReview?.commit?.oid == headRefOid
    }

    package var methods: [MergeMethod] {
        MergeMethod.allCases.filter {
            switch $0 {
            case .merge: return repository.mergeCommitAllowed
            case .squash: return repository.squashMergeAllowed
            case .rebase: return repository.rebaseMergeAllowed
            }
        }
    }

    package var approvalBlock: String? {
        if checkRestriction != nil { return L10n.t("부분 조회 중에는 승인할 수 없습니다.") }
        if repository.isArchived || state != "OPEN" { return L10n.t("열린 PR만 승인할 수 있습니다.") }
        if viewerDidAuthor { return L10n.t("본인이 작성한 PR입니다.") }
        if isDraft { return L10n.t("초안 상태입니다.") }
        if approved { return L10n.t("이 커밋을 이미 승인했습니다.") }
        if viewerLatestReview?.state == "PENDING" { return L10n.t("작성 중인 리뷰를 GitHub에서 먼저 확인하세요.") }
        return nil
    }

    package var mergeBlock: String? {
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

    package func sameRevision(as other: PullDetail) -> Bool {
        target == other.target && headRefOid == other.headRefOid && baseRefOid == other.baseRefOid &&
        headRefName == other.headRefName && baseRefName == other.baseRefName
    }
}

package struct PullFile: Decodable, Identifiable {

    package init(filename: String, previous_filename: String?, status: String, additions: Int, deletions: Int, patch: String?) {
        self.filename = filename

        self.previous_filename = previous_filename

        self.status = status

        self.additions = additions

        self.deletions = deletions

        self.patch = patch

    }

    package let filename: String
    package let previous_filename: String?
    package let status: String
    package let additions: Int
    package let deletions: Int
    package let patch: String?
    package var id: String { filename }
}

package enum PullAPI {
    package static let detail = """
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
    package static let comments = """
    query PullComments($id: ID!, $cursor: String) {
      node(id: $id) { ... on PullRequest {
        comments(first: 100, after: $cursor) { pageInfo { hasNextPage endCursor } nodes { \(IssueAPI.commentFields) } }
      } }
    }
    """
    package static let approve = """
    mutation ApprovePull($input: AddPullRequestReviewInput!) {
      addPullRequestReview(input: $input) { pullRequestReview { id state commit { oid } } }
    }
    """
    package static let merge = """
    mutation MergePull($input: MergePullRequestInput!) {
      mergePullRequest(input: $input) { pullRequest { id merged } }
    }
    """
}

package extension GitHubClient {
    package func pull(_ target: PullTarget) async throws -> PullDetail {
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

    package func pullComments(_ target: PullTarget) async throws -> [IssueComment] {
        struct Thread: Decodable {
            let comments: Conn<IssueComment>
        }
        return try await issuePages(PullAPI.comments, id: target.id, describeError: { $0.pullDiagnostic }) {
            (node: Thread) in node.comments
        }
    }

    package func approve(_ pull: PullDetail) async throws -> String {
        struct Result: Decodable {
            struct Payload: Decodable {
                let pullRequestReview: PullDetail.Review?
            }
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

    package func merge(_ pull: PullDetail, method: MergeMethod) async throws {
        struct Result: Decodable {
            struct Payload: Decodable {
                struct Merged: Decodable {
                    let id: String
                    let merged: Bool
                }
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
    package var optionalPullField: PullDetail.CheckRestriction? {
        guard isAccessDenied else { return nil }
        guard let path, !path.isEmpty else { return .unscoped }
        let rollup: [PathPart] = [.field("node"), .field("statusCheckRollup")]
        let commit: [PathPart] = [.field("node"), .field("viewerLatestReview"), .field("commit")]
        if path == rollup || path == rollup + [.field("state")] { return .rollup }
        if path == commit || path == commit + [.field("oid")] { return .reviewCommit }
        return nil
    }

    package var pullDiagnostic: String {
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
