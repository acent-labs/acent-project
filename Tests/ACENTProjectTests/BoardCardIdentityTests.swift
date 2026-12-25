import SwiftUI
import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class BoardCardIdentityTests: XCTestCase {
    func testIssueAndPullNumbersAreSplitFromRepository() {
        var issue = Work(placeholder: "i-426", title: "보드 번호", kind: .issue)
        issue.repo = "acent-labs/acent-os"
        issue.number = 426
        XCTAssertEqual(issue.repoShortName, "acent-os")
        XCTAssertEqual(issue.numberLabel, "#426")
        XCTAssertEqual(issue.shortRef, "acent-os#426")
        XCTAssertEqual(issue.ref, "acent-labs/acent-os#426")

        let identity = BoardCardIdentity(issue)
        XCTAssertTrue(identity.showsNumber)
        XCTAssertEqual(identity.numberLabel, "#426")
        XCTAssertEqual(identity.repoName, "acent-os")
        XCTAssertNil(identity.draftLabel)
        XCTAssertEqual(identity.accessibilityLabel, "이슈 #426 acent-os")

        var pull = Work(placeholder: "p-12", title: "PR 카드", kind: .pr)
        pull.repo = "demo/app"
        pull.number = 12
        let pullIdentity = BoardCardIdentity(pull)
        XCTAssertEqual(pullIdentity.numberLabel, "#12")
        XCTAssertEqual(pullIdentity.repoName, "app")
        XCTAssertEqual(pullIdentity.accessibilityLabel, "PR #12 app")
    }

    func testDraftAndHiddenCardsDoNotInventNumbers() {
        let draft = Work(placeholder: "d-1", title: "메모", kind: .draft)
        XCTAssertEqual(draft.numberLabel, "")
        XCTAssertEqual(draft.repoShortName, "")
        let draftIdentity = BoardCardIdentity(draft)
        XCTAssertFalse(draftIdentity.showsNumber)
        XCTAssertEqual(draftIdentity.draftLabel, "메모")
        XCTAssertEqual(draftIdentity.accessibilityLabel, "메모")

        var numberedDraft = Work(placeholder: "d-2", title: "번호 있는 초안", kind: .draft)
        numberedDraft.number = 7
        numberedDraft.repo = "demo/notes"
        let numbered = BoardCardIdentity(numberedDraft)
        XCTAssertTrue(numbered.showsNumber)
        XCTAssertNil(numbered.draftLabel)
        XCTAssertEqual(numbered.accessibilityLabel, "메모 #7 notes")

        let hidden = Work(placeholder: "h-1", title: "접근이 제한된 카드", kind: .hidden)
        let hiddenIdentity = BoardCardIdentity(hidden)
        XCTAssertFalse(hiddenIdentity.showsNumber)
        XCTAssertEqual(hiddenIdentity.repoName, "")
        XCTAssertNil(hiddenIdentity.draftLabel)
        XCTAssertEqual(hiddenIdentity.accessibilityLabel, "항목")
    }

    func testMissingRepositoryStillShowsNumber() {
        var issue = Work(placeholder: "i-9", title: "저장소 없음", kind: .issue)
        issue.number = 9
        XCTAssertEqual(issue.numberLabel, "#9")
        XCTAssertEqual(issue.repoShortName, "")
        XCTAssertEqual(issue.shortRef, "")
        let identity = BoardCardIdentity(issue)
        XCTAssertTrue(identity.showsNumber)
        XCTAssertEqual(identity.repoName, "")
        XCTAssertEqual(identity.accessibilityLabel, "이슈 #9")
    }

    func testFlowChipsStayVisibleForIssueMetaAndHideEmptyDrafts() {
        var issue = Work(placeholder: "i-1", title: "이슈", kind: .issue)
        XCTAssertTrue(FlowChips.isVisible(work: issue, span: nil))

        let draft = Work(placeholder: "d-1", title: "메모", kind: .draft)
        XCTAssertFalse(FlowChips.isVisible(work: draft, span: nil))

        var assignedDraft = Work(placeholder: "d-2", title: "담당 메모", kind: .draft)
        assignedDraft.assignees = ["lee"]
        XCTAssertTrue(FlowChips.isVisible(work: assignedDraft, span: nil))

        issue.ci = "SUCCESS"
        XCTAssertTrue(FlowChips.isVisible(work: issue, span: nil))
        XCTAssertTrue(FlowChips.isVisible(work: draft, span: Span(start: Date(), end: Date())))
    }

    @MainActor
    func testBoardCardRendersIssueAndDraftWithoutCrashing() throws {
        let store = AppStore(snapshotURL: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),
                             githubLogin: nil)
        let project = Project(id: "p", number: 1, title: "Demo", desc: "", url: nil, closed: false, owner: "demo",
                              repos: ["acent-labs/acent-os"], fields: [], items: [], viewerCanUpdate: true, loadedAt: Date())
        var issue = Work(placeholder: "i-426", title: "보드 카드 번호를 강조", kind: .issue)
        issue.repo = "acent-labs/acent-os"
        issue.number = 426
        issue.assignees = ["june"]
        let issueItem = try item(id: "i-426", work: issue)
        let draftItem = try item(id: "d-1", work: Work(placeholder: "d-1", title: "초안 메모", kind: .draft), type: "DRAFT_ISSUE")

        func render(_ item: PItem) throws -> NSImage {
            let view = BoardCard(project: project, item: item, span: nil, late: false)
                .environment(store)
                .modifier(DeskTypography())
                .frame(width: 250)
            return try XCTUnwrap(ImageRenderer(content: view).nsImage)
        }

        let issueImage = try render(issueItem)
        let draftImage = try render(draftItem)
        XCTAssertGreaterThan(issueImage.size.width, 200)
        XCTAssertGreaterThan(issueImage.size.height, 40)
        XCTAssertGreaterThan(draftImage.size.height, 30)
        XCTAssertGreaterThan(issueImage.size.height, draftImage.size.height)
    }

    private func item(id: String, work: Work, type: String = "ISSUE") throws -> PItem {
        var content: [String: Any] = ["id": work.id, "title": work.title, "kind": work.kind == .pr ? "PullRequest" : (work.kind == .draft ? "DraftIssue" : "Issue"), "state": "OPEN"]
        if let number = work.number { content["number"] = number }
        if let repo = work.repo { content["repository"] = ["nameWithOwner": repo] }
        if !work.assignees.isEmpty {
            content["assignees"] = ["nodes": work.assignees.map { ["login": $0] }]
        }
        let json: [String: Any] = [
            "id": id, "type": type, "isArchived": false,
            "content": content, "fieldValues": ["nodes": []]
        ]
        return PItem(try JSONDecoder().decode(ItemNode.self, from: JSONSerialization.data(withJSONObject: json)))
    }
}
