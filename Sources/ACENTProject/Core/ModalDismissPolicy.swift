import Foundation

/// 모달 바깥 클릭으로 닫을지 결정한다. 화면 종류별 보호 이유는 README에 적어 둔다.
package enum ModalOutsideClick {
    package enum Decision: Equatable {
        case dismiss
        case keepOpen
    }

    /// 바깥 클릭으로 바로 닫히는 화면과, 실수로 닫히면 안 되는 화면.
    package enum Presentation: String, CaseIterable {
        case itemDetail
        case projectIssue
        case pullDetail
        case issueCreate
        case issueEdit
        case relationPicker
        case saveView
        case popover
        case confirmation
    }

    /// 확인 창은 항상 유지하고, 저장 중이거나 미저장 입력이 있으면 닫지 않는다.
    package static func decision(unsavedInput: Bool, busy: Bool, confirmation: Bool = false) -> Decision {
        if confirmation || unsavedInput || busy { return .keepOpen }
        return .dismiss
    }

    package static func allowsDismiss(unsavedInput: Bool, busy: Bool, confirmation: Bool = false) -> Bool {
        decision(unsavedInput: unsavedInput, busy: busy, confirmation: confirmation) == .dismiss
    }

    package static func hasText(_ value: String) -> Bool {
        !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// 새 이슈·하위 이슈: 제목이나 본문에 글자가 있으면 초안으로 본다.
    package static func issueCreateHasUnsavedInput(_ text: IssueText) -> Bool {
        hasText(text.title) || hasText(text.body)
    }

    /// 이슈 편집: 원본과 제목·본문이 다르면 미저장 변경이다.
    package static func issueEditHasUnsavedInput(current: IssueText, original: IssueText?) -> Bool {
        guard let original else { return true }
        return current != original
    }

    package static func saveViewHasUnsavedInput(_ name: String) -> Bool {
        hasText(name)
    }

    /// 기존 Esc·interactiveDismissDisabled와 같이, 공백만 있어도 초안으로 본다.
    package static func pullHasUnsavedInput(draft: String) -> Bool {
        !draft.isEmpty
    }

    package static func presentationKeepsNativeOutsideClick(_ presentation: Presentation) -> Bool {
        presentation == .popover
    }

    package static func presentationIsProtectedConfirmation(_ presentation: Presentation) -> Bool {
        presentation == .confirmation
    }
}

/// 부모 창 클릭이 시트 바깥 클릭인지 가른다. 제목 표시줄·중첩 시트·팝오버는 그대로 둔다.
package enum SheetOutsideClickHit {
    package static func isOutsideClick(
        clickedParent: Bool,
        clickInParentContent: Bool,
        sheetHasNestedSheet: Bool,
        modalPresented: Bool,
        sheetHasVisibleChildWindow: Bool
    ) -> Bool {
        clickedParent
            && clickInParentContent
            && !sheetHasNestedSheet
            && !modalPresented
            && !sheetHasVisibleChildWindow
    }
}
