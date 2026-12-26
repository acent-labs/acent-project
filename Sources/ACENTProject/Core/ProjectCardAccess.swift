import Foundation

package struct ProjectCardAccess: Hashable {
    package init() {}

    package init(restricted: Set<String>, details: Set<Detail>, unavailable: Set<String>) {
        self.restricted = restricted
        self.details = details
        self.unavailable = unavailable
    }

    package enum Detail: String, CaseIterable {
        case checks = "PR 검사 결과"
        case review = "PR 리뷰"
        case dependencies = "이슈 의존성"
        case other = "카드 세부 정보"
    }

    package private(set) var restricted = Set<String>()
    package private(set) var details = Set<Detail>()
    package private(set) var unavailable = Set<String>()

    package mutating func inspect(_ page: Conn<ItemNode>, errors: [GQLErrorItem]) -> String? {
        let nodes = page.nodes ?? []
        var failure: String?
        for error in errors {
            guard error.isAccessDenied else {
                failure = failure ?? error.message
                continue
            }
            guard let path = error.path, path.count >= 5,
                  path.prefix(3).elementsEqual([.field("node"), .field("items"), .field("nodes")]),
                  case let .index(index) = path[3], nodes.indices.contains(index), let item = nodes[index],
                  path[4] == .field("content") || path[4] == .field("activity") else {
                failure = failure ?? L10n.t("저장한 토큰으로 일부 프로젝트 정보를 읽을 수 없습니다. 조직과 저장소의 접근 범위를 확인해 주세요.")
                continue
            }
            guard !item.isArchived else { continue }
            restricted.insert(item.id)
            guard item.type != "REDACTED", item.content?.title != nil else { continue }
            switch path.dropFirst(5).first {
            case .field("commits"): details.insert(.checks)
            case .field("reviewDecision"): details.insert(.review)
            case .field("issueDependenciesSummary"): details.insert(.dependencies)
            default: details.insert(.other)
            }
        }
        for item in page.list where !item.isArchived && (item.type == "REDACTED" || item.content?.title == nil) {
            unavailable.insert(item.id)
        }
        return failure
    }

    package var isPartial: Bool { !restricted.isEmpty || !unavailable.isEmpty }

    package func notice(for items: [PItem]) -> String? {
        guard isPartial else { return nil }
        var messages: [String] = []
        let hidden = items.filter { unavailable.contains($0.id) }
        if !hidden.isEmpty {
            messages.append(L10n.hiddenCards(hidden.count))
        }
        let fields = Detail.allCases.filter { details.contains($0) }.map { L10n.t($0.rawValue) }
        if !fields.isEmpty { messages.append(L10n.partialFields(fields.joined(separator: "·"))) }
        var permissions: [String] = []
        if hidden.contains(where: { $0.type == "PULL_REQUEST" }) || details.contains(.review) { permissions.append("Pull requests") }
        if hidden.contains(where: { $0.type == "ISSUE" }) || details.contains(.dependencies) { permissions.append("Issues") }
        if !permissions.isEmpty {
            messages.append(L10n.tokenPermissions(permissions.joined(separator: "·")))
        } else if details.contains(.checks) {
            messages.append(L10n.t("저장소의 검사 및 커밋 상태 읽기 권한을 확인해 주세요."))
        } else {
            messages.append(L10n.t("저장소 접근 범위와 카드 원본의 공개 상태를 확인해 주세요."))
        }
        return messages.joined(separator: " ")
    }
}
