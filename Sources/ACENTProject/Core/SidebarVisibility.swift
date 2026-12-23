import Foundation

/// 사이드바 접기·펼치기 (#118, #121). 화면에는 아이콘만 두고, 문구는 도움말과 접근성에만 쓴다.
enum SidebarVisibility: Equatable, Sendable {
    case expanded
    case collapsed

    var isExpanded: Bool { self == .expanded }

    var toggled: SidebarVisibility { isExpanded ? .collapsed : .expanded }

    /// 시스템 토글이 보여 주던 동작 이름. 한국어 macOS에서는 "사이드바 가리기"로 나타난다.
    var toggleTitle: String { isExpanded ? L10n.t("사이드바 가리기") : L10n.t("사이드바 펼치기") }

    var toggleHelp: String { toggleTitle }

    var toggleAccessibilityLabel: String { toggleTitle }

    var toggleSymbolName: String { "sidebar.left" }

    /// 접힌 뒤에도 창 위쪽에 펼치기 아이콘을 남겨 다시 열 수 있게 한다.
    var showsToggle: Bool { true }

    /// 펼친 상태와 접은 상태 모두 창 왼쪽 위, 신호등 바로 옆에 둔다.
    var togglePlacement: SidebarTogglePlacement { .windowTopLeading }

    /// `NavigationSplitViewVisibility.detailOnly`이면 접힌 상태다. `.automatic`·`.all`은 펼친 상태로 본다.
    static func fromSplit(detailOnly: Bool) -> SidebarVisibility {
        detailOnly ? .collapsed : .expanded
    }
}

/// 사이드바 접기·펼치기 아이콘이 놓이는 자리. 창 기준 위치는 접힘 여부와 관계없이 같다.
enum SidebarTogglePlacement: Equatable, Sendable {
    case windowTopLeading
}

/// 창 왼쪽 위 토글의 자리. 신호등이 보이면 그 바로 오른쪽, 전체 화면처럼 숨으면 왼쪽 위 여백에 둔다.
enum SidebarToggleChromeLayout: Equatable, Sendable {
    static let buttonSize: CGFloat = 28
    static let gapAfterTrafficLights: CGFloat = 10
    static let fullscreenLeading: CGFloat = 12
    static let fullscreenTop: CGFloat = 8
    /// 신호등 프레임을 아직 모를 때 쓰는 값. 일반 창에서 신호등 오른쪽과 비슷하다.
    static let fallbackTrafficLightMaxX: CGFloat = 72

    static func leadingX(trafficLightMaxX: CGFloat?, trafficLightsVisible: Bool) -> CGFloat {
        guard trafficLightsVisible else { return fullscreenLeading }
        let maxX = trafficLightMaxX ?? fallbackTrafficLightMaxX
        return maxX + gapAfterTrafficLights
    }
}
