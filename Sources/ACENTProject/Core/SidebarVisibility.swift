import Foundation

/// 사이드바 접기·펼치기 (#118). 화면에는 아이콘만 두고, 문구는 도움말과 접근성에만 쓴다.
enum SidebarVisibility: Equatable, Sendable {
    case expanded
    case collapsed

    var isExpanded: Bool { self == .expanded }

    var toggled: SidebarVisibility { isExpanded ? .collapsed : .expanded }

    /// 시스템 토글이 보여 주던 동작 이름. 한국어 macOS에서는 "사이드바 가리기"로 나타난다.
    var toggleTitle: String { isExpanded ? "사이드바 가리기" : "사이드바 펼치기" }

    var toggleHelp: String { toggleTitle }

    var toggleAccessibilityLabel: String { toggleTitle }

    var toggleSymbolName: String { "sidebar.left" }

    /// 접힌 뒤에도 창 위쪽에 펼치기 아이콘을 남겨 다시 열 수 있게 한다.
    var showsToggle: Bool { true }

    /// `NavigationSplitViewVisibility.detailOnly`이면 접힌 상태다. `.automatic`·`.all`은 펼친 상태로 본다.
    static func fromSplit(detailOnly: Bool) -> SidebarVisibility {
        detailOnly ? .collapsed : .expanded
    }
}
