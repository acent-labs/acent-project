import XCTest
@testable import ACENTProject

final class SidebarVisibilityTests: XCTestCase {
    func testToggleSwitchesExpandedAndCollapsed() {
        XCTAssertEqual(SidebarVisibility.expanded.toggled, .collapsed)
        XCTAssertEqual(SidebarVisibility.collapsed.toggled, .expanded)
        XCTAssertEqual(SidebarVisibility.expanded.toggled.toggled, .expanded)
    }

    func testTitlesStayAvailableForHelpAndAccessibility() {
        XCTAssertEqual(SidebarVisibility.expanded.toggleTitle, "사이드바 가리기")
        XCTAssertEqual(SidebarVisibility.collapsed.toggleTitle, "사이드바 펼치기")
        XCTAssertEqual(SidebarVisibility.expanded.toggleHelp, SidebarVisibility.expanded.toggleAccessibilityLabel)
        XCTAssertEqual(SidebarVisibility.collapsed.toggleHelp, SidebarVisibility.collapsed.toggleAccessibilityLabel)
        XCTAssertEqual(SidebarVisibility.expanded.toggleSymbolName, "sidebar.left")
        XCTAssertEqual(SidebarVisibility.collapsed.toggleSymbolName, "sidebar.left")
    }

    func testToggleRemainsVisibleWhenCollapsed() {
        XCTAssertTrue(SidebarVisibility.expanded.showsToggle)
        XCTAssertTrue(SidebarVisibility.collapsed.showsToggle)
        XCTAssertTrue(SidebarVisibility.expanded.isExpanded)
        XCTAssertFalse(SidebarVisibility.collapsed.isExpanded)
    }

    func testToggleMovesFromSidebarHeaderToWindowCornerWhenCollapsed() {
        XCTAssertEqual(SidebarVisibility.expanded.togglePlacement, .sidebarHeader)
        XCTAssertEqual(SidebarVisibility.collapsed.togglePlacement, .windowTopLeading)
        XCTAssertNotEqual(
            SidebarVisibility.expanded.togglePlacement,
            SidebarVisibility.collapsed.togglePlacement
        )
    }

    func testSplitDetailOnlyMapsToCollapsed() {
        XCTAssertEqual(SidebarVisibility.fromSplit(detailOnly: true), .collapsed)
        XCTAssertEqual(SidebarVisibility.fromSplit(detailOnly: false), .expanded)
    }
}
