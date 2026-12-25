import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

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

    func testToggleStaysAtWindowTopLeadingInBothStates() {
        XCTAssertEqual(SidebarVisibility.expanded.togglePlacement, .windowTopLeading)
        XCTAssertEqual(SidebarVisibility.collapsed.togglePlacement, .windowTopLeading)
        XCTAssertEqual(
            SidebarVisibility.expanded.togglePlacement,
            SidebarVisibility.collapsed.togglePlacement
        )
    }

    func testToggleLeadingInsetFollowsTrafficLightsOrFullscreenCorner() {
        XCTAssertEqual(
            SidebarToggleChromeLayout.leadingX(trafficLightMaxX: 72, trafficLightsVisible: true),
            82
        )
        XCTAssertEqual(
            SidebarToggleChromeLayout.leadingX(trafficLightMaxX: nil, trafficLightsVisible: true),
            SidebarToggleChromeLayout.fallbackTrafficLightMaxX + SidebarToggleChromeLayout.gapAfterTrafficLights
        )
        XCTAssertEqual(
            SidebarToggleChromeLayout.leadingX(trafficLightMaxX: 72, trafficLightsVisible: false),
            SidebarToggleChromeLayout.fullscreenLeading
        )
        XCTAssertLessThan(
            SidebarToggleChromeLayout.fullscreenLeading,
            SidebarToggleChromeLayout.fallbackTrafficLightMaxX
        )
    }

    func testSplitDetailOnlyMapsToCollapsed() {
        XCTAssertEqual(SidebarVisibility.fromSplit(detailOnly: true), .collapsed)
        XCTAssertEqual(SidebarVisibility.fromSplit(detailOnly: false), .expanded)
    }
}
