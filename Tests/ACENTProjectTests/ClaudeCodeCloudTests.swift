import XCTest
@testable import ACENTProjectCore

@MainActor
final class ClaudeCodeCloudTests: XCTestCase {
    private let issueURL = URL(string: "https://github.com/acent-labs/acent-project/issues/177")!
    private let requestID = "req-177"

    override func tearDown() {
        LanguageStore.shared.pin(.korean)
        super.tearDown()
    }

    func testWebAndMobileLinksPrefillPromptAndRepository() throws {
        LanguageStore.shared.pin(.korean)
        let web = try XCTUnwrap(ClaudeCodeCloud.sessionURL(
            repository: "acent-labs/acent-project",
            number: 177,
            title: "Claude로 구현",
            body: "본문",
            issueURL: issueURL,
            requestID: requestID,
            surface: .web
        ))
        XCTAssertEqual(web.scheme, "https")
        XCTAssertEqual(web.host, "claude.ai")
        XCTAssertEqual(web.path, "/code")
        let webItems = queryItems(web)
        XCTAssertEqual(webItems["repositories"], "acent-labs/acent-project")
        let webPrompt = try XCTUnwrap(webItems["prompt"])
        XCTAssertTrue(webPrompt.contains("acent-labs/acent-project#177"))
        XCTAssertTrue(webPrompt.contains("Closes acent-labs/acent-project#177"))
        XCTAssertTrue(webPrompt.contains("acent-claude-req-177"))
        XCTAssertTrue(webPrompt.contains("gh api repos/acent-labs/acent-project/pulls"))
        XCTAssertTrue(webPrompt.contains("ACENT-CLAUDE-REQUEST: req-177"))
        XCTAssertTrue(webPrompt.contains("병합하지 마세요"))
        XCTAssertTrue(webPrompt.contains("처음에는 PR을 열지 마세요"))
        XCTAssertFalse(webPrompt.contains("초안을 해제"))
        XCTAssertFalse(web.absoluteString.contains("+"))

        let mobile = try XCTUnwrap(ClaudeCodeCloud.sessionURL(
            repository: "acent-labs/acent-project",
            number: 177,
            title: "Claude로 구현",
            body: "본문",
            issueURL: issueURL,
            requestID: requestID,
            surface: .mobile
        ))
        XCTAssertEqual(mobile.path, "/code/new")
        let mobileItems = queryItems(mobile)
        XCTAssertEqual(mobileItems["repo"], "acent-labs/acent-project")
        XCTAssertEqual(mobileItems["q"], webPrompt)
    }

    func testKoreanSpecialCharactersAndSpacesArePercentEncoded() throws {
        LanguageStore.shared.pin(.korean)
        let url = try XCTUnwrap(ClaudeCodeCloud.sessionURL(
            repository: "acme/web app",
            number: 12,
            title: "로그인 버그 #12 & 재시도",
            body: "특수문자: 한글, emoji 🙂, 줄바꿈\n다음 줄 & <tag>",
            issueURL: URL(string: "https://github.com/acme/web-app/issues/12")!,
            requestID: requestID,
            surface: .web
        ))
        let raw = url.absoluteString
        XCTAssertTrue(raw.contains("%20"))
        XCTAssertFalse(raw.contains("+"))
        XCTAssertFalse(raw.contains(" "))
        XCTAssertTrue(raw.contains("%23") || queryItems(url)["prompt"]?.contains("#12") == true)
        let prompt = try XCTUnwrap(queryItems(url)["prompt"])
        XCTAssertTrue(prompt.contains("한글"))
        XCTAssertTrue(prompt.contains("🙂"))
        XCTAssertTrue(prompt.contains("로그인 버그 #12 & 재시도"))
        XCTAssertEqual(queryItems(url)["repositories"], "acme/web app")
    }

    func testLongIssueBodyKeepsURLWithinLimitAndTrackingInstructions() throws {
        LanguageStore.shared.pin(.korean)
        let body = String(repeating: "한글 본문과 special & chars #99\n", count: 800)
        let url = try XCTUnwrap(ClaudeCodeCloud.sessionURL(
            repository: "acent-labs/acent-project",
            number: 177,
            title: "아주 긴 이슈",
            body: body,
            issueURL: issueURL,
            requestID: requestID,
            surface: .mobile
        ))
        XCTAssertLessThanOrEqual(url.absoluteString.count, ClaudeCodeCloud.maxURLLength)
        let prompt = try XCTUnwrap(queryItems(url)["q"])
        XCTAssertTrue(prompt.contains("본문이 길어 일부만 넣었습니다"))
        XCTAssertTrue(prompt.contains(issueURL.absoluteString))
        XCTAssertTrue(prompt.contains("Closes acent-labs/acent-project#177"))
        XCTAssertTrue(prompt.contains("ACENT-CLAUDE-REQUEST: req-177"))
        XCTAssertTrue(prompt.contains("acent-claude-req-177"))
        XCTAssertTrue(prompt.contains("gh api repos/acent-labs/acent-project/pulls"))
        XCTAssertTrue(prompt.contains("일반 Pull Request"))
        XCTAssertTrue(prompt.contains("병합하지 마세요"))
        XCTAssertFalse(prompt.contains(body))
    }

    func testEnglishPromptAsksForABranchThenARegularPullRequestWithoutMerging() {
        LanguageStore.shared.pin(.english)
        let prompt = ClaudeCodeCloud.prompt(
            repository: "acent-labs/acent-project",
            number: 177,
            title: "Open Claude Code",
            body: "Details",
            issueURL: issueURL,
            requestID: requestID,
            truncated: false
        )
        XCTAssertTrue(prompt.contains("Implement GitHub issue acent-labs/acent-project#177."))
        XCTAssertTrue(prompt.contains("Closes acent-labs/acent-project#177"))
        XCTAssertTrue(prompt.contains("acent-claude-req-177"))
        XCTAssertTrue(prompt.contains("gh api repos/acent-labs/acent-project/pulls"))
        XCTAssertTrue(prompt.contains("regular pull request"))
        XCTAssertTrue(prompt.contains("ACENT-CLAUDE-REQUEST: req-177"))
        XCTAssertTrue(prompt.contains("Do not merge."))
        XCTAssertFalse(prompt.contains("병합"))
        XCTAssertFalse(prompt.contains("ready for review"))
    }

    func testCatalogHasClaudeImplementationStrings() {
        XCTAssertEqual(L10n.english["Claude로 구현"], "Implement with Claude")
        XCTAssertEqual(
            L10n.english["Claude Code 클라우드를 열고 구현 프롬프트를 채웁니다. 내용을 확인한 뒤 Claude에서 보내세요."],
            "Opens Claude Code cloud with an implementation prompt. Review it, then send in Claude."
        )
        XCTAssertEqual(
            L10n.english["설치된 Claude Code로 이 이슈의 클라우드 구현을 시작합니다."],
            "Starts cloud implementation of this issue with the installed Claude Code."
        )
        XCTAssertEqual(L10n.english["세션 열기"], "Open session")
    }

    private func queryItems(_ url: URL) -> [String: String] {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        var items: [String: String] = [:]
        for item in components?.queryItems ?? [] {
            items[item.name] = item.value
        }
        return items
    }
}
