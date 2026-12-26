import Foundation

package struct IssueProjectLink: Equatable, Identifiable {
    package var id: String { project.id + "/" + item.id }
    package let project: Project
    package let item: PItem

    package init(project: Project, item: PItem) {
        self.project = project
        self.item = item
    }
}

package struct IssueProjectRef: Decodable, Equatable {
    package let id: String
    package let project: ProjectRef?

    package struct ProjectRef: Decodable, Equatable {
        package let id: String
        package let title: String?
    }
}

/// 이슈 상세 메타데이터 칩과 프로젝트 연결을 계산한다.
package enum IssueDetailMetadata {
    package static let editableProjectTypes = ProjectFieldKind.issueEditable

    package static func links(issueID: String, projects: [Project], preferredProjectID: String? = nil) -> [IssueProjectLink] {
        var result: [IssueProjectLink] = []
        var seen = Set<String>()
        let ordered = projects.sorted { lhs, rhs in
            if lhs.id == preferredProjectID { return true }
            if rhs.id == preferredProjectID { return false }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
        for project in ordered {
            guard let item = project.items.first(where: { $0.work.id == issueID }) else { continue }
            guard seen.insert(project.id).inserted else { continue }
            result.append(IssueProjectLink(project: project, item: item))
        }
        return result
    }

    package static func editableFields(in project: Project) -> [PField] {
        project.fields.filter { editableProjectTypes.contains($0.dataType) }
    }

    /// 상세 상단 Status 칩. 이름이 Status/상태인 필드만 쓰고, 다른 SingleSelect로 대체하지 않는다.
    package static func statusField(in project: Project) -> PField? {
        project.explicitStatus
    }

    /// 상세 상단 Priority 칩. Status와 같은 필드면 돌려주지 않는다.
    package static func priorityField(in project: Project) -> PField? {
        guard let priority = project.priorityField else { return nil }
        if priority.id == statusField(in: project)?.id { return nil }
        return priority
    }

    /// Status와 Priority는 상세 상단 칩에 두고, 나머지 편집 필드는 Half-Sheet에 둔다.
    package static func isCoreProjectField(_ field: PField, in project: Project) -> Bool {
        field.id == statusField(in: project)?.id || field.id == priorityField(in: project)?.id
    }

    package static func coreProjectFields(in project: Project) -> [PField] {
        editableFields(in: project).filter { isCoreProjectField($0, in: project) }
    }

    package static func secondaryProjectFields(in project: Project) -> [PField] {
        editableFields(in: project).filter { !isCoreProjectField($0, in: project) }
    }

    package static func hasFilledValue(_ item: PItem, field: PField) -> Bool {
        guard let value = item.displayValue(for: field)?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            return false
        }
        return !value.isEmpty
    }

    /// Half-Sheet 추가 속성 중 값이 있는 개수. 마일스톤과 Status·Priority 이외 프로젝트 필드를 센다.
    package static func filledSecondaryCount(issue: DeskIssue, links: [IssueProjectLink]) -> Int {
        var count = issue.milestone == nil ? 0 : 1
        for link in links {
            for field in secondaryProjectFields(in: link.project) where hasFilledValue(link.item, field: field) {
                count += 1
            }
        }
        return count
    }

    package static func membershipDelta(current: [IssueOption], target: [IssueOption]) -> (add: [IssueOption], remove: [IssueOption]) {
        let currentIDs = Set(current.map(\.id))
        let targetIDs = Set(target.map(\.id))
        return (
            add: target.filter { !currentIDs.contains($0.id) },
            remove: current.filter { !targetIDs.contains($0.id) }
        )
    }
}

package extension DeskIssue {
    package func updating(
        state: String? = nil,
        labels: [IssueOption]? = nil,
        assignees: [IssueOption]? = nil,
        milestone: IssueOption?? = nil
    ) -> DeskIssue {
        DeskIssue(
            id: id,
            createdParent: createdParent,
            repository: repository,
            number: number,
            title: title,
            body: body,
            url: url,
            state: state ?? self.state,
            updatedAt: updatedAt,
            author: author,
            labels: labels.map { Conn(nodes: $0.map { Optional($0) }, pageInfo: self.labels.pageInfo, totalCount: $0.count) } ?? self.labels,
            assignees: assignees.map { Conn(nodes: $0.map { Optional($0) }, pageInfo: self.assignees.pageInfo, totalCount: $0.count) } ?? self.assignees,
            milestone: milestone ?? self.milestone,
            comments: comments,
            locked: locked,
            viewerCanUpdate: viewerCanUpdate,
            viewerCanAssign: viewerCanAssign,
            viewerCanLabel: viewerCanLabel,
            viewerCanSetMilestone: viewerCanSetMilestone,
            viewerCanClose: viewerCanClose,
            viewerCanReopen: viewerCanReopen
        )
    }
}
