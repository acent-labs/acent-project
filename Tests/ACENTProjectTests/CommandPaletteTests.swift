import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class CommandPaletteTests: XCTestCase {
    func testParseRecognizesNumberHashAndRepoForms() {
        XCTAssertEqual(CommandPalette.parse(""), .empty)
        XCTAssertEqual(CommandPalette.parse("   "), .empty)
        XCTAssertEqual(CommandPalette.parse("426"), .number(repo: nil, digits: "426"))
        XCTAssertEqual(CommandPalette.parse("#426"), .number(repo: nil, digits: "426"))
        XCTAssertEqual(CommandPalette.parse("  #426  "), .number(repo: nil, digits: "426"))
        XCTAssertEqual(CommandPalette.parse("acent-os#426"), .number(repo: "acent-os", digits: "426"))
        XCTAssertEqual(CommandPalette.parse("acent-labs/acent-os#426"), .number(repo: "acent-labs/acent-os", digits: "426"))
        XCTAssertEqual(CommandPalette.parse("로그인"), .text("로그인"))
        XCTAssertEqual(CommandPalette.parse("acent-os"), .text("acent-os"))
    }

    func testExactNumberRanksAbovePrefixContainsAndTitle() {
        let items = [
            item("a", title: "다른 작업", number: 4260, repo: "acent-labs/acent-os"),
            item("b", title: "포함 번호", number: 1426, repo: "acent-labs/acent-os"),
            item("c", title: "명령 팔레트", number: 426, repo: "acent-labs/acent-os"),
            item("d", title: "제목에 426이 있는 메모", number: 12, repo: "acent-labs/acent-project")
        ]

        XCTAssertEqual(ids(CommandPalette.results(items: items, query: "426")), ["c", "a", "b", "d"])
        XCTAssertEqual(ids(CommandPalette.results(items: items, query: "#426")), ["c", "a", "b", "d"])
    }

    func testRepoQualifiedNumberSearchKeepsMatchingRepository() {
        let items = [
            item("os", title: "OS 이슈", number: 426, repo: "acent-labs/acent-os"),
            item("project", title: "앱 이슈", number: 426, repo: "acent-labs/acent-project"),
            item("other", title: "다른 번호", number: 42, repo: "acent-labs/acent-os")
        ]

        XCTAssertEqual(ids(CommandPalette.results(items: items, query: "acent-os#426")), ["os"])
        XCTAssertEqual(ids(CommandPalette.results(items: items, query: "acent-labs/acent-os#426")), ["os"])
        XCTAssertEqual(ids(CommandPalette.results(items: items, query: "acent-os#42")), ["other", "os"])
    }

    func testTitleAndRepositorySearchFollowNumberMatches() {
        let items = [
            item("title", title: "팔레트 검색", number: 10, repo: "demo/app"),
            item("repo", title: "다른 제목", number: 11, repo: "acent-labs/acent-os"),
            item("miss", title: "관련 없음", number: 12, repo: "demo/other")
        ]

        XCTAssertEqual(ids(CommandPalette.results(items: items, query: "팔레트")), ["title"])
        XCTAssertEqual(ids(CommandPalette.results(items: items, query: "acent-os")), ["repo"])
        XCTAssertEqual(ids(CommandPalette.results(items: items, query: "없는검색어")), [])
    }

    func testDedupMergesSameRepositoryNumber() throws {
        let issue = try deskIssue(id: "issue-426", title: "목록 이슈", number: 426, repo: "acent-labs/acent-os")
        var work = Work(placeholder: "issue-426", title: "대시보드 이슈", kind: .issue)
        work.repo = "acent-labs/acent-os"
        work.number = 426
        work.state = "OPEN"
        let projectItem = try pitem("card-426", title: "보드 이슈", number: 426, repo: "acent-labs/acent-os")
        let project = Project(
            id: "project", number: 1, title: "Demo", desc: "", url: nil, closed: false, owner: "acent-labs",
            repos: ["acent-labs/acent-os"], fields: [], items: [projectItem], viewerCanUpdate: true, loadedAt: Date()
        )

        let collected = CommandPalette.collect(
            issues: [issue],
            works: [work],
            projectItems: [(project, projectItem)]
        )

        XCTAssertEqual(collected.count, 1)
        XCTAssertEqual(collected[0].number, 426)
        XCTAssertEqual(collected[0].repo, "acent-labs/acent-os")
        XCTAssertEqual(collected[0].followRef?.item.id, "card-426")
        XCTAssertEqual(collected[0].title, "목록 이슈")
    }

    func testOrganizationFilterBoostsMatchingOwnerWithoutHidingOthers() {
        let items = [
            item("other", title: "다른 조직", number: 426, repo: "demo/other"),
            item("acent", title: "ACENT 이슈", number: 426, repo: "acent-labs/acent-os")
        ]

        XCTAssertEqual(
            ids(CommandPalette.results(items: items, query: "426", organization: "acent-labs")),
            ["acent", "other"]
        )
        XCTAssertEqual(
            Set(ids(CommandPalette.results(items: items, query: "426", organization: "acent-labs"))),
            ["acent", "other"]
        )
    }

    func testEmptyQueryShowsRecentOpenItemsFirst() {
        let older = Date(timeIntervalSince1970: 100)
        let newer = Date(timeIntervalSince1970: 200)
        let items = [
            item("closed", title: "닫힘", number: 1, repo: "demo/app", state: "CLOSED", updated: newer),
            item("old-open", title: "오래된 열림", number: 2, repo: "demo/app", state: "OPEN", updated: older),
            item("new-open", title: "최근 열림", number: 3, repo: "demo/app", state: "OPEN", updated: newer)
        ]

        XCTAssertEqual(ids(CommandPalette.results(items: items, query: "")), ["new-open", "old-open", "closed"])
    }

    func testEmptyQueryRespectsRecentLimit() {
        let items = (1...20).map { index in
            item("i\(index)", title: "항목 \(index)", number: index, repo: "demo/app",
                 updated: Date(timeIntervalSince1970: TimeInterval(index)))
        }
        XCTAssertEqual(CommandPalette.results(items: items, query: "").count, CommandPalette.recentLimit)
        XCTAssertEqual(CommandPalette.results(items: items, query: "").first?.number, 20)
    }

    private func ids(_ items: [CommandPaletteItem]) -> [String] { items.map(\.id) }

    private func item(
        _ id: String,
        title: String,
        number: Int?,
        repo: String,
        state: String = "OPEN",
        updated: Date? = nil
    ) -> CommandPaletteItem {
        CommandPaletteItem(
            id: id, kind: .issue, title: title, number: number, repo: repo,
            state: state, updated: updated, workID: id, followRef: nil
        )
    }

    private func deskIssue(id: String, title: String, number: Int, repo: String) throws -> DeskIssue {
        let json: [String: Any] = [
            "id": id,
            "repository": ["id": "repo", "nameWithOwner": repo, "isArchived": false],
            "number": number,
            "title": title,
            "url": "https://example.org/\(id)",
            "state": "OPEN",
            "updatedAt": "2026-12-01T00:00:00Z",
            "labels": ["nodes": []],
            "assignees": ["nodes": []],
            "comments": ["totalCount": 0],
            "locked": false,
            "viewerCanUpdate": true,
            "viewerCanAssign": true,
            "viewerCanLabel": true,
            "viewerCanSetMilestone": true,
            "viewerCanClose": true,
            "viewerCanReopen": true
        ]
        return try JSONDecoder().decode(DeskIssue.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func pitem(_ id: String, title: String, number: Int, repo: String) throws -> PItem {
        let json: [String: Any] = [
            "id": id, "type": "ISSUE", "isArchived": false,
            "content": [
                "id": id, "title": title, "kind": "Issue", "state": "OPEN",
                "number": number, "repository": ["nameWithOwner": repo]
            ],
            "fieldValues": ["nodes": []]
        ]
        return PItem(try JSONDecoder().decode(ItemNode.self, from: JSONSerialization.data(withJSONObject: json)))
    }
}
