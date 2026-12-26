import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class OrganizationSwitcherTests: XCTestCase {
    func testChoicesKeepAllAccountAndEachOrganization() {
        let choices = OrganizationSwitcher.choices(
            login: "starlessrider",
            organizationLogins: ["acent-labs", "Autoever-Cloud"]
        )
        XCTAssertEqual(choices.map(\.title), ["모든 조직", "starlessrider", "acent-labs", "Autoever-Cloud"])
        XCTAssertEqual(choices.map(\.filter), [
            .all,
            .organization("starlessrider"),
            .organization("acent-labs"),
            .organization("Autoever-Cloud"),
        ])
    }

    func testChoicesKeepAccountWhenThereAreNoOrganizations() {
        let choices = OrganizationSwitcher.choices(login: "starlessrider", organizationLogins: [])
        XCTAssertEqual(choices.map(\.title), ["모든 조직", "starlessrider"])
        XCTAssertEqual(choices.map(\.filter), [.all, .organization("starlessrider")])
    }

    func testChoicesKeepExistingOrderEvenIfAnOrganizationRepeatsTheLogin() {
        let choices = OrganizationSwitcher.choices(
            login: "starlessrider",
            organizationLogins: ["starlessrider", "acent-labs"]
        )
        XCTAssertEqual(choices.map(\.title), ["모든 조직", "starlessrider", "starlessrider", "acent-labs"])
    }

    func testTitleShowsAllOrganizationsOrTheSelectedName() {
        XCTAssertEqual(OrganizationSwitcher.title(for: .all), "모든 조직")
        XCTAssertEqual(OrganizationSwitcher.title(for: .organization("acent-labs")), "acent-labs")
        XCTAssertEqual(OrganizationSwitcher.title(for: .organization("starlessrider")), "starlessrider")
        XCTAssertEqual(OrganizationSwitcher.menuTitle, "조직")
    }

    func testMarkUsesTheFirstLetterOfTheVisibleTitle() {
        XCTAssertEqual(OrganizationSwitcher.mark(for: .all), "모")
        XCTAssertEqual(OrganizationSwitcher.mark(for: .organization("acent-labs")), "A")
        XCTAssertEqual(OrganizationSwitcher.mark(for: .organization(" starlessrider")), "S")
        XCTAssertEqual(OrganizationSwitcher.mark(for: .organization("")), "?")
        XCTAssertEqual(OrganizationSwitcher.mark(for: .organization("   ")), "?")
    }

    func testSwitcherAppearsOnlyAfterLogin() {
        XCTAssertTrue(OrganizationSwitcher.isVisible(auth: .ready))
        XCTAssertFalse(OrganizationSwitcher.isVisible(auth: .checking))
        XCTAssertFalse(OrganizationSwitcher.isVisible(auth: .missing("로그인이 필요합니다")))
        XCTAssertFalse(OrganizationSwitcher.isVisible(auth: .disconnected("시간 초과")))
        XCTAssertTrue(OrganizationSwitcher.isVisible(auth: .checking, hydrated: true))
        XCTAssertTrue(OrganizationSwitcher.isVisible(auth: .disconnected("시간 초과"), hydrated: true))
        XCTAssertFalse(OrganizationSwitcher.isVisible(auth: .missing(""), hydrated: true))
    }

    func testSwitcherStaysOnTheHeaderLeadingSide() {
        XCTAssertEqual(OrganizationSwitcher.placement, .headerLeading)
    }

    func testToolbarPillFitsTheHeaderWithoutGrowingWide() {
        XCTAssertLessThanOrEqual(OrganizationSwitcherToolbarLayout.height, 24)
        XCTAssertLessThanOrEqual(OrganizationSwitcherToolbarLayout.markSize, OrganizationSwitcherToolbarLayout.height)
        XCTAssertLessThanOrEqual(OrganizationSwitcherToolbarLayout.maxWidth, 180)
        XCTAssertGreaterThan(OrganizationSwitcherToolbarLayout.maxWidth, OrganizationSwitcherToolbarLayout.markSize)
        XCTAssertLessThan(OrganizationSwitcherToolbarLayout.titleSize, 14)
    }
}
