import Foundation

/// 프로젝트 카드를 눌렀을 때 어디로 열지 결정한다 (#94).
package enum ProjectCardDestination: Equatable {
    /// 연결된 GitHub 이슈 상세. 값은 이슈 node id.
    case issue(String)
    /// 연결된 GitHub PR 상세.
    case pull
    /// 초안·숨김·연결이 불완전한 항목은 기존 속성 시트.
    case sheet
}

package enum ProjectCardOpen {
    package static func destination(_ work: Work) -> ProjectCardDestination {
        switch work.kind {
        case .issue:
            guard work.repo != nil, !work.id.isEmpty else { return .sheet }
            return .issue(work.id)
        case .pr:
            guard work.repo != nil, work.number != nil else { return .sheet }
            return .pull
        case .draft, .hidden:
            return .sheet
        }
    }
}

/// 프로젝트에서 연 이슈 상세. 이슈 목록 화면과 상태를 섞지 않도록 별도 작업 공간을 쓴다.
package struct ProjectIssueSession: Identifiable {
    package init(desk: IssueWorkspace, issueID: String, project: FollowRef) {
        self.desk = desk
        self.issueID = issueID
        self.project = project
    }

    package let desk: IssueWorkspace
    package let issueID: String
    package let project: FollowRef
    package var id: String { project.id + "/" + issueID }
}

/// 상세 화면 옆 프로젝트 속성 패널이 읽는 현재 값.
package struct ProjectInspectorState: Equatable {
    package init(projectID: String, itemID: String, statusOptionID: String?, statusName: String, priorityOptionID: String?, priorityName: String, dates: [String: String], canEdit: Bool, saving: Bool) {
        self.projectID = projectID
        self.itemID = itemID
        self.statusOptionID = statusOptionID
        self.statusName = statusName
        self.priorityOptionID = priorityOptionID
        self.priorityName = priorityName
        self.dates = dates
        self.canEdit = canEdit
        self.saving = saving
    }

    package let projectID: String
    package let itemID: String
    package let statusOptionID: String?
    package let statusName: String
    package let priorityOptionID: String?
    package let priorityName: String
    package let dates: [String: String]
    package let canEdit: Bool
    package let saving: Bool
}

package extension AppStore {
    package func inspectorState(for ref: FollowRef) -> ProjectInspectorState {
        let project = displayedProject(ref.project.id) ?? ref.project
        let item = project.items.first { $0.id == ref.item.id } ?? ref.item
        let status = project.option(project.explicitStatus, item)
        let priority = project.option(project.priorityField, item)
        return ProjectInspectorState(
            projectID: project.id,
            itemID: item.id,
            statusOptionID: status?.id,
            statusName: status?.name ?? L10n.t("미지정"),
            priorityOptionID: priority?.id,
            priorityName: priority?.name ?? L10n.t("미지정"),
            dates: item.dates,
            canEdit: canEditFields(project) && item.work.kind != .hidden,
            saving: isSavingStatus(project.id)
        )
    }
}
