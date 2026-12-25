import Foundation

/// 상단 헤더 왼쪽에서 고른 조직 범위. `.all`이면 개인 계정과 모든 조직을,
/// `.organization`이면 그 소유자(개인 계정 또는 조직)의 항목만 보여 준다.
/// 고정·저장한 보기는 계정 단위로 유지하며 조직별로 나누지 않는다.
package enum OrganizationFilter: Equatable, Sendable, Hashable {
    case all
    case organization(String)

    package var selectedOrganization: String? {
        if case let .organization(name) = self { return name }
        return nil
    }

    package static func owner(of nameWithOwner: String) -> String? {
        guard let slash = nameWithOwner.firstIndex(of: "/"), slash > nameWithOwner.startIndex else { return nil }
        return String(nameWithOwner[..<slash])
    }

    package static func matches(_ filter: OrganizationFilter, owner: String) -> Bool {
        switch filter {
        case .all: return true
        case let .organization(name): return name == owner
        }
    }
}