import Foundation

/// 담당자 그룹 드롭 규칙 (#98).
/// 놓은 그룹의 담당자 집합으로 이슈 담당자를 **바꿉니다**. 여러 명인 그룹이면 그 조합 그대로 맞추고,
/// "담당자 없음"이면 담당자를 모두 비웁니다. 기존 담당자에 대상만 더하지 않습니다.
package enum IssueAssigneeDrop {
    package static let unassignedGroup = "담당자 없음"

    package static func groupName(for assignees: [IssueOption]) -> String {
        let people = assignees.map { "@" + $0.name }.sorted()
        return people.isEmpty ? unassignedGroup : people.joined(separator: ", ")
    }

    /// 그룹 이름에서 로그인 목록을 읽는다. 담당자 그룹이 아니면 nil.
    package static func logins(in groupName: String) -> [String]? {
        if groupName == unassignedGroup { return [] }
        let parts = groupName.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard !parts.isEmpty else { return nil }
        var logins: [String] = []
        for part in parts {
            guard part.hasPrefix("@") else { return nil }
            let login = String(part.dropFirst())
            guard !login.isEmpty else { return nil }
            logins.append(login)
        }
        return logins
    }

    /// 드롭 후 남아야 할 담당자 로그인. 이미 같으면 빈 변경이 아니라 현재와 동일한 목록을 돌려 준다.
    package static func resultingLogins(current: [IssueOption], droppingOn groupName: String) -> [String]? {
        guard let target = logins(in: groupName) else { return nil }
        return target
    }

    package static func isUnchanged(current: [IssueOption], droppingOn groupName: String) -> Bool {
        guard let target = resultingLogins(current: current, droppingOn: groupName) else { return true }
        return Set(current.map { $0.name.lowercased() }) == Set(target.map { $0.lowercased() })
    }

    package static func canDrag(_ issue: DeskIssue) -> Bool {
        issue.canEdit(.assignees)
    }

    package static func dragDeniedReason(_ issue: DeskIssue) -> String? {
        if issue.repository.isArchived { return L10n.t("보관된 저장소의 이슈는 담당자를 바꿀 수 없습니다.") }
        if !issue.viewerCanAssign { return L10n.t("이 이슈의 담당자를 변경할 권한이 없습니다.") }
        return nil
    }

    package static func dragHelp(for issue: DeskIssue, grouping: IssueGrouping) -> String {
        guard grouping == .assignee else { return "" }
        return dragDeniedReason(issue) ?? L10n.t("다른 담당자 그룹으로 끌어 담당자를 바꿉니다.")
    }
}
