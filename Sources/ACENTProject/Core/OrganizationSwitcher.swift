import Foundation

/// 사이드바 왼쪽 상단 조직 전환기의 선택지와 표시 이름.
/// 기존 하단 선택기와 같이 `모든 조직`, 로그인 계정, 각 조직을 이 순서로 둔다.
enum OrganizationSwitcher {
    static let allTitle = "모든 조직"
    static let menuTitle = "조직"

    struct Choice: Equatable, Hashable, Sendable {
        var filter: OrganizationFilter
        var title: String
    }

    static func choices(login: String, organizationLogins: [String]) -> [Choice] {
        [Choice(filter: .all, title: allTitle),
         Choice(filter: .organization(login), title: login)]
            + organizationLogins.map { Choice(filter: .organization($0), title: $0) }
    }

    static func title(for filter: OrganizationFilter) -> String {
        switch filter {
        case .all: return allTitle
        case let .organization(name): return name
        }
    }

    /// 전환기 왼쪽 표시에 쓰는 한 글자. 빈 이름은 물음표로 둔다.
    static func mark(for filter: OrganizationFilter) -> String {
        let title = title(for: filter).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = title.first else { return "?" }
        return String(first).uppercased()
    }
}
