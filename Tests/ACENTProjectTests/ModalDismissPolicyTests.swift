import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class ModalDismissPolicyTests: XCTestCase {
    func testSafeModalDismissesOnOutsideClick() {
        XCTAssertEqual(ModalOutsideClick.decision(unsavedInput: false, busy: false), .dismiss)
        XCTAssertTrue(ModalOutsideClick.allowsDismiss(unsavedInput: false, busy: false))
    }

    func testUnsavedBusyAndConfirmationStayOpen() {
        XCTAssertEqual(ModalOutsideClick.decision(unsavedInput: true, busy: false), .keepOpen)
        XCTAssertEqual(ModalOutsideClick.decision(unsavedInput: false, busy: true), .keepOpen)
        XCTAssertEqual(ModalOutsideClick.decision(unsavedInput: false, busy: false, confirmation: true), .keepOpen)
        XCTAssertEqual(ModalOutsideClick.decision(unsavedInput: true, busy: true, confirmation: true), .keepOpen)
    }

    func testIssueCreateProtectsTypedDraft() {
        XCTAssertFalse(ModalOutsideClick.issueCreateHasUnsavedInput(IssueText()))
        XCTAssertFalse(ModalOutsideClick.issueCreateHasUnsavedInput(IssueText(title: "  ", body: "\n")))
        XCTAssertTrue(ModalOutsideClick.issueCreateHasUnsavedInput(IssueText(title: "새 이슈", body: "")))
        XCTAssertTrue(ModalOutsideClick.issueCreateHasUnsavedInput(IssueText(title: "", body: "본문")))
        XCTAssertTrue(ModalOutsideClick.allowsDismiss(
            unsavedInput: ModalOutsideClick.issueCreateHasUnsavedInput(IssueText()),
            busy: false))
        XCTAssertFalse(ModalOutsideClick.allowsDismiss(
            unsavedInput: ModalOutsideClick.issueCreateHasUnsavedInput(IssueText(title: "초안", body: "")),
            busy: false))
        XCTAssertFalse(ModalOutsideClick.allowsDismiss(unsavedInput: false, busy: true))
    }

    func testIssueEditProtectsChangedText() {
        let original = IssueText(title: "원래 제목", body: "원래 본문")
        XCTAssertTrue(ModalOutsideClick.issueEditHasUnsavedInput(current: original, original: nil))
        XCTAssertFalse(ModalOutsideClick.issueEditHasUnsavedInput(current: original, original: original))
        XCTAssertTrue(ModalOutsideClick.issueEditHasUnsavedInput(
            current: IssueText(title: "바뀐 제목", body: "원래 본문"), original: original))
        XCTAssertTrue(ModalOutsideClick.issueEditHasUnsavedInput(
            current: IssueText(title: "원래 제목", body: "바뀐 본문"), original: original))
    }

    func testSaveViewAndPullDraftGuards() {
        XCTAssertFalse(ModalOutsideClick.saveViewHasUnsavedInput(""))
        XCTAssertFalse(ModalOutsideClick.saveViewHasUnsavedInput("  "))
        XCTAssertTrue(ModalOutsideClick.saveViewHasUnsavedInput("이번 주"))
        XCTAssertFalse(ModalOutsideClick.pullHasUnsavedInput(draft: ""))
        XCTAssertTrue(ModalOutsideClick.pullHasUnsavedInput(draft: " "))
        XCTAssertTrue(ModalOutsideClick.pullHasUnsavedInput(draft: "댓글"))
    }

    func testPresentationCatalog() {
        XCTAssertEqual(Set(ModalOutsideClick.Presentation.allCases.map(\.rawValue)), [
            "itemDetail", "projectIssue", "pullDetail", "issueCreate", "issueEdit",
            "relationPicker", "saveView", "popover", "confirmation"
        ])
        XCTAssertTrue(ModalOutsideClick.presentationKeepsNativeOutsideClick(.popover))
        XCTAssertFalse(ModalOutsideClick.presentationKeepsNativeOutsideClick(.itemDetail))
        XCTAssertTrue(ModalOutsideClick.presentationIsProtectedConfirmation(.confirmation))
        XCTAssertFalse(ModalOutsideClick.presentationIsProtectedConfirmation(.saveView))
    }

    func testOutsideClickHitIgnoresTitleBarNestedSheetModalAndPopover() {
        XCTAssertTrue(SheetOutsideClickHit.isOutsideClick(
            clickedParent: true, clickInParentContent: true,
            sheetHasNestedSheet: false, modalPresented: false, sheetHasVisibleChildWindow: false))
        XCTAssertFalse(SheetOutsideClickHit.isOutsideClick(
            clickedParent: false, clickInParentContent: true,
            sheetHasNestedSheet: false, modalPresented: false, sheetHasVisibleChildWindow: false))
        XCTAssertFalse(SheetOutsideClickHit.isOutsideClick(
            clickedParent: true, clickInParentContent: false,
            sheetHasNestedSheet: false, modalPresented: false, sheetHasVisibleChildWindow: false))
        XCTAssertFalse(SheetOutsideClickHit.isOutsideClick(
            clickedParent: true, clickInParentContent: true,
            sheetHasNestedSheet: true, modalPresented: false, sheetHasVisibleChildWindow: false))
        XCTAssertFalse(SheetOutsideClickHit.isOutsideClick(
            clickedParent: true, clickInParentContent: true,
            sheetHasNestedSheet: false, modalPresented: true, sheetHasVisibleChildWindow: false))
        XCTAssertFalse(SheetOutsideClickHit.isOutsideClick(
            clickedParent: true, clickInParentContent: true,
            sheetHasNestedSheet: false, modalPresented: false, sheetHasVisibleChildWindow: true))
    }
}
