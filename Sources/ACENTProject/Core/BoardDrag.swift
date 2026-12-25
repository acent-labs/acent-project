import Foundation

/// 보드 카드를 어느 열에 놓을 수 있는지 정하는 규칙 (#96).
package enum BoardColumnDrop: Equatable {
    /// 이 열에는 놓을 수 없다.
    case none
    /// 단일 선택 값을 이 옵션으로 바꾼다.
    case move(String)
    /// "미지정" 열. Status·우선순위 값을 비운다.
    case clear
}

/// 끌고 있는 동안 열을 어떻게 보여 줄지.
package enum BoardColumnHighlight: Equatable {
    case idle
    /// 놓을 수 있는 열.
    case allowed
    /// 지금 카드가 있는 열.
    case current
    /// 권한·저장 중 등으로 값을 바꿀 수 없는 열.
    case blocked
}

package enum BoardDrag {
    /// "미지정" 열의 id. 보드 열 목록과 같다.
    package static let unassignedID = ""
    package static let unassignedName = "미지정"

    /// Status 또는 우선순위로 묶었을 때만 카드를 끌어 값을 바꿀 수 있다.
    package static func isWritableGroup(_ field: PField, project: Project) -> Bool {
        field.dataType == "SINGLE_SELECT" &&
            (field.id == project.explicitStatus?.id || field.id == project.priorityField?.id)
    }

    /// 그룹 필드·쓰기 권한·대상 열·현재 값으로 드롭 결과를 정한다.
    package static func drop(columnID: String?, original: String?, groupField: PField,
                     project: Project, canEdit: Bool) -> BoardColumnDrop {
        guard canEdit, isWritableGroup(groupField, project: project), let columnID else { return .none }
        if columnID == unassignedID {
            return original == nil ? .none : .clear
        }
        guard groupField.options.contains(where: { $0.id == columnID }), columnID != original else { return .none }
        return .move(columnID)
    }

    package static func highlight(columnID: String, original: String?, groupField: PField,
                          project: Project, canEdit: Bool, dragging: Bool) -> BoardColumnHighlight {
        guard dragging else { return .idle }
        if !canEdit || !isWritableGroup(groupField, project: project) { return .blocked }
        let current = original ?? unassignedID
        if columnID == current { return .current }
        switch drop(columnID: columnID, original: original, groupField: groupField,
                    project: project, canEdit: canEdit) {
        case .none: return .blocked
        case .move, .clear: return .allowed
        }
    }

    /// 끌고 있는 카드 옆에 보여 줄 바뀔 값 이름. 예: "진행 중", "미지정".
    package static func targetName(_ drop: BoardColumnDrop, field: PField) -> String? {
        switch drop {
        case .none: return nil
        case .clear: return unassignedName
        case .move(let id): return field.options.first { $0.id == id }?.name
        }
    }

    /// 빈 "미지정" 열은 평소에는 숨기고, Status·우선순위 보드에서 끄는 동안에만 놓기 대상으로 연다.
    package static func showsUnassignedColumn(itemCount: Int, groupField: PField, project: Project, dragging: Bool) -> Bool {
        itemCount > 0 || (dragging && isWritableGroup(groupField, project: project))
    }
}
