import Foundation

/// 상단 헤더 왼쪽, 창 제목 옆 조직 전환기의 선택지와 표시 이름.
/// 기존과 같이 `모든 조직`, 로그인 계정, 각 조직을 이 순서로 둔다.
package enum OrganizationSwitcher {
    package static var allTitle: String { L10n.t("모든 조직") }
    package static var menuTitle: String { L10n.t("조직") }
    /// 사이드바를 접어도 헤더에서 조직을 고를 수 있게, 자리는 창 기준으로 둔다.
    package static let placement: OrganizationSwitcherPlacement = .headerLeading

    /// 로그인된 뒤에만 보여 준다. 확인 중·미로그인·연결 끊김에서는 숨긴다.
    /// 캐시로 작업 공간을 이미 보여 주는 동안에는 조직 전환도 함께 둔다.
    package static func isVisible(auth: AuthState, hydrated: Bool = false) -> Bool {
        if auth == .ready { return true }
        guard hydrated else { return false }
        switch auth {
        case .checking, .disconnected: return true
        case .ready, .missing: return false
        }
    }

    package struct Choice: Equatable, Hashable, Sendable {

        package init(filter: OrganizationFilter, title: String) {
            self.filter = filter

            self.title = title

        }

        package var filter: OrganizationFilter
        package var title: String
    }

    package static func choices(login: String, organizationLogins: [String]) -> [Choice] {
        [Choice(filter: .all, title: allTitle),
         Choice(filter: .organization(login), title: login)]
            + organizationLogins.map { Choice(filter: .organization($0), title: $0) }
    }

    package static func title(for filter: OrganizationFilter) -> String {
        switch filter {
        case .all: return allTitle
        case let .organization(name): return name
        }
    }

    /// 전환기 왼쪽 표시에 쓰는 한 글자. 빈 이름은 물음표로 둔다.
    package static func mark(for filter: OrganizationFilter) -> String {
        let title = title(for: filter).trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = title.first else { return "?" }
        return String(first).uppercased()
    }
}

/// 조직 전환기가 놓이는 자리. 사이드바가 아니라 상단 헤더 왼쪽이다.
package enum OrganizationSwitcherPlacement: Equatable, Sendable {
    case headerLeading
}

/// 툴바 높이에 맞춘 조직 전환기 크기. 사이드바용 넓은 줄이 아니라 짧은 pill이다.
package enum OrganizationSwitcherToolbarLayout: Equatable, Sendable {
    package static let markSize: CGFloat = 18
    package static let titleSize: CGFloat = 12
    package static let chevronSize: CGFloat = 9
    package static let maxWidth: CGFloat = 168
    package static let horizontalPadding: CGFloat = 6
    package static let verticalPadding: CGFloat = 3
    package static let height: CGFloat = 24
}
