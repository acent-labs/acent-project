import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class OrganizationFilterTests: XCTestCase {
    func testAllMatchesEveryOwner() {
        XCTAssertTrue(OrganizationFilter.matches(.all, owner: "acent-labs"))
        XCTAssertTrue(OrganizationFilter.matches(.all, owner: "starlessrider"))
    }

    func testOrganizationMatchesOnlyThatOwner() {
        XCTAssertTrue(OrganizationFilter.matches(.organization("acent-labs"), owner: "acent-labs"))
        XCTAssertFalse(OrganizationFilter.matches(.organization("acent-labs"), owner: "Autoever-Cloud"))
        XCTAssertFalse(OrganizationFilter.matches(.organization("acent-labs"), owner: "starlessrider"))
    }

    func testOwnerExtraction() {
        XCTAssertEqual(OrganizationFilter.owner(of: "acent-labs/acent-project"), "acent-labs")
        XCTAssertNil(OrganizationFilter.owner(of: "no-slash"))
        XCTAssertNil(OrganizationFilter.owner(of: "/repo"))
    }

    func testSelectedOrganization() {
        XCTAssertNil(OrganizationFilter.all.selectedOrganization)
        XCTAssertEqual(OrganizationFilter.organization("acent-labs").selectedOrganization, "acent-labs")
    }
}