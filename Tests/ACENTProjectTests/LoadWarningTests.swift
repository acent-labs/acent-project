import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class LoadWarningTests: XCTestCase {
    private let restriction = "Although you appear to have the correct authorization credentials, the `Autoever-Cloud` organization has enabled OAuth App access restrictions, meaning that data access to third-parties is limited. For more information on these restrictions, including how to enable this app, visit https://docs.github.com/articles/restricting-access-to-your-organization-s-data/"

    func testAccessRestrictionBecomesOneReferenceWarningPerOrganization() {
        let messages = [
            "Autoever-Cloud · \(restriction)",
            "\(restriction)",
            "Autoever-Cloud 조직 저장소: \(restriction)",
            "JustTook · \(restriction.replacingOccurrences(of: "Autoever-Cloud", with: "JustTook"))",
            "일부 프로젝트를 확인할 수 없습니다.",
        ]
        let warnings = LoadWarning.make(from: messages, ignoredOrganizations: [])
        XCTAssertEqual(warnings.map(\.organization), ["Autoever-Cloud", "JustTook"])
        XCTAssertEqual(warnings[0].title, "Autoever-Cloud 조직이 ACENT Project 앱 접근을 막아 두었습니다")
        XCTAssertTrue(warnings[0].copyText.contains("OAuth App access restrictions"))
        XCTAssertEqual(warnings[0].approvalURL(clientID: "Ov23lixJjJrgBHQMHaCn")?.absoluteString,
                       "https://github.com/settings/connections/applications/Ov23lixJjJrgBHQMHaCn")
        XCTAssertNil(warnings[0].approvalURL(clientID: nil))
    }

    func testIgnoredOrganizationsAreHiddenButOtherWarningsRemain() {
        let warnings = LoadWarning.make(
            from: ["Autoever-Cloud · \(restriction)", "JustTook · \(restriction.replacingOccurrences(of: "Autoever-Cloud", with: "JustTook"))"],
            ignoredOrganizations: ["autoever-cloud"])
        XCTAssertEqual(warnings.map(\.organization), ["JustTook"])
    }

    func testNonRestrictionMessagesAreNotReferenceWarnings() {
        XCTAssertEqual(LoadWarning.make(from: ["일부 프로젝트를 확인할 수 없습니다.", "조직 프로젝트 조회 실패 · 그래프 오류"], ignoredOrganizations: []), [])
        XCTAssertFalse(LoadWarning.isAccessRestriction("OAuth 앱 접근을 막았습니다."))
    }
}