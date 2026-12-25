import Foundation

/// 오른쪽 클릭 메뉴가 붙는 위치 (#99).
package enum ContextMenuSurface: String, Equatable, CaseIterable {
    case workRow
    case followRow
    case issueRow
    case boardCard
    case tableRow
    case ganttBar
    case ganttUndated
    case ciRun
    case savedView
    case sidebarProject
}

/// 메뉴 항목 종류. 읽기 동작은 열기 → GitHub에서 열기 → 링크 복사 순서를 지킨다.
package enum ContextMenuAction: Equatable {
    case open
    case openGitHub
    case copyLink
    case copyReference
    case editProperties
    case issueProperties
    case addSubIssue
    case toggleIssueState
    case retryFailedJobs
    case renameSavedView
    case moveSavedViewUp
    case moveSavedViewDown
    case deleteSavedView
    case status
    case priority
    case assignee
    case label
    case milestone
    case openBoard
    case openTable
    case openGantt
    case openInsights
    case refreshProject
    case addProjectItem
    case moveSidebarProjectUp
    case moveSidebarProjectDown
    case hideSidebarProject
    case unhideSidebarProject
}

package struct ContextMenuEntry: Equatable, Identifiable {
    package var id: String { actionID }
    package let action: ContextMenuAction
    package let title: String
    package let enabled: Bool
    package let help: String?
    package let dividerBefore: Bool
    package let children: [ContextMenuChoice]

    package var actionID: String {
        switch action {
        case .open: return "open"
        case .openGitHub: return "openGitHub"
        case .copyLink: return "copyLink"
        case .copyReference: return "copyReference"
        case .editProperties: return "editProperties"
        case .issueProperties: return "issueProperties"
        case .addSubIssue: return "addSubIssue"
        case .toggleIssueState: return "toggleIssueState"
        case .retryFailedJobs: return "retryFailedJobs"
        case .renameSavedView: return "renameSavedView"
        case .moveSavedViewUp: return "moveSavedViewUp"
        case .moveSavedViewDown: return "moveSavedViewDown"
        case .deleteSavedView: return "deleteSavedView"
        case .status: return "status"
        case .priority: return "priority"
        case .assignee: return "assignee"
        case .label: return "label"
        case .milestone: return "milestone"
        case .openBoard: return "openBoard"
        case .openTable: return "openTable"
        case .openGantt: return "openGantt"
        case .openInsights: return "openInsights"
        case .refreshProject: return "refreshProject"
        case .addProjectItem: return "addProjectItem"
        case .moveSidebarProjectUp: return "moveSidebarProjectUp"
        case .moveSidebarProjectDown: return "moveSidebarProjectDown"
        case .hideSidebarProject: return "hideSidebarProject"
        case .unhideSidebarProject: return "unhideSidebarProject"
        }
    }

    package init(_ action: ContextMenuAction, title: String, enabled: Bool = true, help: String? = nil,
         dividerBefore: Bool = false, children: [ContextMenuChoice] = []) {
        self.action = action
        self.title = title
        self.enabled = enabled
        self.help = help
        self.dividerBefore = dividerBefore
        self.children = children
    }
}

/// 하위 메뉴의 선택지. `optionID == nil`이면 값 비우기.
package struct ContextMenuChoice: Equatable, Identifiable {
    package init(optionID: String?, title: String, selected: Bool, enabled: Bool) {
        self.optionID = optionID
        self.title = title
        self.selected = selected
        self.enabled = enabled
    }

    package var id: String { optionID ?? "_clear" }
    package let optionID: String?
    package let title: String
    package let selected: Bool
    package let enabled: Bool
}

package enum ProjectMenuWriteBlock: Equatable {
    case hidden
    case closed
    case partial
    case projectError
    case noPermission
    case saving

    package var help: String {
        switch self {
        case .hidden: return L10n.t("숨김 항목의 값은 바꿀 수 없습니다.")
        case .closed: return L10n.t("닫힌 프로젝트의 값은 바꿀 수 없습니다.")
        case .partial: return L10n.t("부분 조회 중에는 값을 바꿀 수 없습니다.")
        case .projectError: return L10n.t("프로젝트를 다시 불러온 뒤에 값을 바꿀 수 있습니다.")
        case .noPermission: return L10n.t("프로젝트 쓰기 권한이 없어 값을 바꿀 수 없습니다.")
        case .saving: return L10n.t("값을 저장하는 중입니다.")
        }
    }
}

package enum IssueMenuWriteBlock: Equatable {
    case archived
    case noPermission(IssueField)
    case saving

    package var help: String {
        switch self {
        case .archived: return L10n.t("보관된 저장소의 이슈는 속성을 바꿀 수 없습니다.")
        case .noPermission(.assignees): return L10n.t("이 이슈의 담당자를 변경할 권한이 없습니다.")
        case .noPermission(.labels): return L10n.t("이 이슈의 라벨을 변경할 권한이 없습니다.")
        case .noPermission(.milestone): return L10n.t("이 이슈의 마일스톤을 변경할 권한이 없습니다.")
        case .saving: return L10n.t("이슈를 저장하는 중입니다.")
        }
    }
}

package enum CIRetryBlock: Equatable {
    case unavailable
    case busy

    package var help: String {
        switch self {
        case .unavailable: return L10n.t("지금은 실패한 작업을 재실행할 수 없습니다.")
        case .busy: return L10n.t("재실행을 처리하는 중입니다.")
        }
    }
}

/// 위치·항목 종류·권한에 따른 오른쪽 클릭 메뉴 구성.
package enum ContextMenus {
    package static var unassignedTitle: String { L10n.t("미지정") }
    package static var clearAssigneesTitle: String { L10n.t("담당자 없음") }
    package static var clearLabelsTitle: String { L10n.t("라벨 모두 해제") }
    package static var clearMilestoneTitle: String { L10n.t("마일스톤 해제") }

    package static func projectWriteBlock(project: Project, item: PItem, canEditFields: Bool,
                                  saving: Bool, projectError: Bool) -> ProjectMenuWriteBlock? {
        if item.work.kind == .hidden { return .hidden }
        if project.closed { return .closed }
        if project.cardAccess.isPartial { return .partial }
        if projectError { return .projectError }
        if !canEditFields { return .noPermission }
        if saving { return .saving }
        return nil
    }

    package static func issueWriteBlock(_ issue: DeskIssue, field: IssueField, saving: Bool) -> IssueMenuWriteBlock? {
        if issue.repository.isArchived { return .archived }
        if !issue.canEdit(field) { return .noPermission(field) }
        if saving { return .saving }
        return nil
    }

    package static func fieldChoices(field: PField, current: String?, writable: Bool) -> [ContextMenuChoice] {
        var choices = field.options.map { option in
            ContextMenuChoice(optionID: option.id, title: option.name,
                              selected: option.id == current, enabled: writable && option.id != current)
        }
        if current != nil {
            choices.append(ContextMenuChoice(optionID: nil, title: unassignedTitle,
                                             selected: false, enabled: writable))
        }
        return choices
    }

    package static func issueFieldChoices(field: IssueField, issue: DeskIssue, options: [IssueOption],
                                  writable: Bool) -> [ContextMenuChoice] {
        let current = issue.values(field)
        let currentIDs = Set(current.map(\.id))
        var merged = current
        for option in options where !currentIDs.contains(option.id) {
            merged.append(option)
        }
        var choices = merged.map { option in
            let selected = currentIDs.contains(option.id)
            let title = field == .assignees ? "@" + option.name : option.name
            let enabled: Bool
            if field == .milestone {
                enabled = writable && !selected
            } else {
                enabled = writable
            }
            return ContextMenuChoice(optionID: option.id, title: title, selected: selected, enabled: enabled)
        }
        if !current.isEmpty {
            let clearTitle: String
            switch field {
            case .assignees: clearTitle = clearAssigneesTitle
            case .labels: clearTitle = clearLabelsTitle
            case .milestone: clearTitle = clearMilestoneTitle
            }
            choices.append(ContextMenuChoice(optionID: nil, title: clearTitle, selected: false, enabled: writable))
        }
        return choices
    }

    package static func workRow(work: Work, repository: String?) -> [ContextMenuEntry] {
        var items = [ContextMenuEntry(.open, title: L10n.t("열기"))]
        if work.url != nil {
            items.append(ContextMenuEntry(.openGitHub, title: L10n.t("GitHub에서 열기")))
            items.append(ContextMenuEntry(.copyLink, title: L10n.t("링크 복사")))
        }
        if let reference = workReference(work, repository: repository) {
            items.append(ContextMenuEntry(.copyReference, title: L10n.copyReference(reference)))
        }
        return items
    }

    package static func followRow(ref: FollowRef) -> [ContextMenuEntry] {
        var items = [ContextMenuEntry(.open, title: L10n.t("열기"))]
        if ref.item.work.url != nil || ref.project.url != nil {
            items.append(ContextMenuEntry(.openGitHub, title: L10n.t("GitHub에서 열기")))
            items.append(ContextMenuEntry(.copyLink, title: L10n.t("링크 복사")))
        }
        if let reference = workReference(ref.item.work, repository: nil) {
            items.append(ContextMenuEntry(.copyReference, title: L10n.copyReference(reference)))
        }
        return items
    }

    package static func issueRow(issue: DeskIssue, saving: Bool) -> [ContextMenuEntry] {
        var items: [ContextMenuEntry] = [
            ContextMenuEntry(.open, title: L10n.t("열기")),
            ContextMenuEntry(.openGitHub, title: L10n.t("GitHub에서 열기")),
            ContextMenuEntry(.copyLink, title: L10n.t("링크 복사")),
            ContextMenuEntry(.copyReference, title: L10n.copyReference(issue.reference))
        ]
        for field in IssueField.allCases {
            let block = issueWriteBlock(issue, field: field, saving: saving)
            items.append(ContextMenuEntry(action(for: field), title: L10n.t(field.rawValue),
                                          enabled: block == nil, help: block?.help,
                                          dividerBefore: field == .assignees))
        }
        items.append(ContextMenuEntry(.issueProperties, title: L10n.t("속성…")))
        items.append(ContextMenuEntry(.addSubIssue, title: L10n.t("하위 이슈 추가")))
        let stateEnabled = issue.canSetState && !saving
        let stateHelp: String?
        if saving {
            stateHelp = IssueMenuWriteBlock.saving.help
        } else if !issue.canSetState {
            stateHelp = issue.repository.isArchived
                ? L10n.t("보관된 저장소의 이슈는 닫거나 다시 열 수 없습니다.")
                : L10n.t("이 이슈를 닫거나 다시 열 권한이 없습니다.")
        } else {
            stateHelp = nil
        }
        items.append(ContextMenuEntry(.toggleIssueState, title: issue.open ? L10n.t("닫기") : L10n.t("다시 열기"),
                                      enabled: stateEnabled, help: stateHelp, dividerBefore: true))
        return items
    }

    package static func projectItem(surface: ContextMenuSurface, project: Project, item: PItem,
                            canEditFields: Bool, saving: Bool, projectError: Bool) -> [ContextMenuEntry] {
        var items = [ContextMenuEntry(.open, title: L10n.t("상세 열기"))]
        if item.work.url != nil || project.url != nil {
            items.append(ContextMenuEntry(.openGitHub, title: L10n.t("GitHub에서 열기")))
            items.append(ContextMenuEntry(.copyLink, title: L10n.t("링크 복사")))
        }
        let block = projectWriteBlock(project: project, item: item, canEditFields: canEditFields,
                                      saving: saving, projectError: projectError)
        let writable = block == nil
        if let status = project.explicitStatus {
            items.append(ContextMenuEntry(.status, title: L10n.t("상태 이동"), enabled: writable, help: block?.help,
                                          dividerBefore: true,
                                          children: fieldChoices(field: status, current: item.single[status.id],
                                                                 writable: writable)))
        }
        if let priority = project.priorityField {
            items.append(ContextMenuEntry(.priority, title: L10n.t("우선순위"), enabled: writable, help: block?.help,
                                          dividerBefore: project.explicitStatus == nil,
                                          children: fieldChoices(field: priority, current: item.single[priority.id],
                                                                 writable: writable)))
        }
        if item.work.kind != .hidden {
            items.append(ContextMenuEntry(.editProperties, title: L10n.t("속성 편집"),
                                          help: L10n.t("상태·우선순위·날짜는 상세에서 바꿉니다."),
                                          dividerBefore: true))
        }
        _ = surface
        return items
    }

    package static func ciRun(run: RunNode, canRetry: Bool, busy: Bool) -> [ContextMenuEntry] {
        var items = [
            ContextMenuEntry(.openGitHub, title: L10n.t("GitHub에서 열기")),
            ContextMenuEntry(.copyLink, title: L10n.t("링크 복사"))
        ]
        if run.canRetry {
            let block: CIRetryBlock? = busy ? .busy : (canRetry ? nil : .unavailable)
            items.append(ContextMenuEntry(.retryFailedJobs, title: L10n.t("실패한 작업 재실행"),
                                          enabled: block == nil, help: block?.help, dividerBefore: true))
        }
        return items
    }

    package static func savedView(index: Int, count: Int) -> [ContextMenuEntry] {
        [
            ContextMenuEntry(.renameSavedView, title: L10n.t("이름 바꾸기")),
            ContextMenuEntry(.moveSavedViewUp, title: L10n.t("위로"), enabled: index > 0,
                             help: index > 0 ? nil : L10n.t("이미 맨 위입니다.")),
            ContextMenuEntry(.moveSavedViewDown, title: L10n.t("아래로"), enabled: index + 1 < count,
                             help: index + 1 < count ? nil : L10n.t("이미 맨 아래입니다.")),
            ContextMenuEntry(.deleteSavedView, title: L10n.t("보기 삭제"), dividerBefore: true)
        ]
    }

    /// 사이드바 프로젝트 행. 열기 보기 → GitHub에서 열기 → 링크 복사 순서를 유지한다.
    package static func sidebarProject(hasURL: Bool, index: Int, count: Int, hidden: Bool,
                               canRefresh: Bool, refreshHelp: String? = nil,
                               canAddItem: Bool, addItemHelp: String? = nil) -> [ContextMenuEntry] {
        var items = [
            ContextMenuEntry(.openBoard, title: L10n.t("보드로 열기")),
            ContextMenuEntry(.openTable, title: L10n.t("표로 열기")),
            ContextMenuEntry(.openGantt, title: L10n.t("간트로 열기")),
            ContextMenuEntry(.openInsights, title: L10n.t("인사이트로 열기"))
        ]
        if hasURL {
            items.append(ContextMenuEntry(.openGitHub, title: L10n.t("GitHub에서 열기"), dividerBefore: true))
            items.append(ContextMenuEntry(.copyLink, title: L10n.t("링크 복사")))
        }
        items.append(ContextMenuEntry(.refreshProject, title: L10n.t("이 프로젝트 새로고침"),
                                      enabled: canRefresh, help: canRefresh ? nil : refreshHelp,
                                      dividerBefore: true))
        items.append(ContextMenuEntry(.addProjectItem, title: L10n.t("새 항목 추가"),
                                      enabled: canAddItem, help: canAddItem ? nil : addItemHelp))
        items.append(ContextMenuEntry(.moveSidebarProjectUp, title: L10n.t("위로 이동"), enabled: index > 0,
                                      help: index > 0 ? nil : L10n.t("이미 맨 위입니다."), dividerBefore: true))
        items.append(ContextMenuEntry(.moveSidebarProjectDown, title: L10n.t("아래로 이동"),
                                      enabled: index + 1 < count,
                                      help: index + 1 < count ? nil : L10n.t("이미 맨 아래입니다.")))
        if hidden {
            items.append(ContextMenuEntry(.unhideSidebarProject, title: L10n.t("사이드바에 다시 표시")))
        } else {
            items.append(ContextMenuEntry(.hideSidebarProject, title: L10n.t("사이드바에서 숨기기")))
        }
        return items
    }

    package static func workReference(_ work: Work, repository: String?) -> String? {
        if !work.ref.isEmpty, work.number != nil { return work.ref }
        guard let repo = work.repo ?? repository, let number = work.number else { return nil }
        return "\(repo)#\(number)"
    }

    package static func opensPullDetail(_ work: Work, repository: String? = nil) -> Bool {
        work.kind == .pr && (work.repo ?? repository) != nil && work.number != nil
    }

    private static func action(for field: IssueField) -> ContextMenuAction {
        switch field {
        case .assignees: return .assignee
        case .labels: return .label
        case .milestone: return .milestone
        }
    }
}
