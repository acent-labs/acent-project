import XCTest
@testable import ACENTProjectCore

@MainActor
final class CrossPlatformCoreTests: XCTestCase {
    func testGitHubDeviceFlowAndIdentityStayAvailableWithoutMacOSUI() {
        XCTAssertEqual(GitHubDeviceFlow.verificationURL.absoluteString, "https://github.com/login/device")
        XCTAssertEqual(GitHubDeviceFlow.scopes, "repo read:org project")
        XCTAssertNotNil(GitHubDeviceFlow.configured("Iv1.abc123"))
        XCTAssertNil(GitHubDeviceFlow.configured("bad id"))
        XCTAssertEqual(AppIdentity.name, "ACENT Project")
        XCTAssertEqual(AppIdentity.executable, "ACENTProject")
        XCTAssertEqual(Auth.service, "app.git-desk.mac")
        XCTAssertEqual(Auth.account, "github-token")
    }

    func testAuthResolveKeepsGitHubSourceEmptyAndGhLookupSafe() {
        XCTAssertNil(Auth.resolve(.github))
        #if os(macOS)
        if Auth.ghExecutable() == nil {
            XCTAssertNil(Auth.ghToken())
            XCTAssertNil(Auth.resolve(.gh))
        }
        #else
        XCTAssertNil(Auth.ghExecutable())
        XCTAssertNil(Auth.ghToken())
        XCTAssertNil(Auth.resolve(.gh))
        #endif
    }

    func testLanguageAndProjectModeCorePaths() {
        XCTAssertEqual(AppLanguageResolver.resolve(preference: .system, preferredLanguages: ["ko-KR"]), .korean)
        XCTAssertEqual(AppLanguageResolver.resolve(preference: .system, preferredLanguages: ["en-US"]), .english)
        XCTAssertEqual(ProjectMode.board.rawValue, "보드")
        XCTAssertEqual(ProjectOpen.resolvedMode(stored: nil), .board)
        LanguageStore.shared.pin(.korean)
        XCTAssertEqual(L10n.pick("보드", "Board"), "보드")
        LanguageStore.shared.pin(.english)
        XCTAssertEqual(L10n.pick("보드", "Board"), "Board")
        LanguageStore.shared.pin(.korean)
    }

    func testUpdatePolicyAndIssueTextRemainPlatformIndependent() throws {
        let policy = try XCTUnwrap(UpdatePolicy(repository: "acent-labs/acent-project"))
        XCTAssertEqual(policy.feed, "https://github.com/acent-labs/acent-project/releases/latest/download/appcast.xml")
        XCTAssertEqual(UpdatePolicy.build("153"), 153)
        XCTAssertTrue(IssueText(title: "Core", body: "shared").valid)
        XCTAssertFalse(IssueText(title: "  ", body: "shared").valid)
    }
}
