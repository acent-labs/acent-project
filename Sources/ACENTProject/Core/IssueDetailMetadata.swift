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

    package static func statusField(in project: Project) -> PField? {
        project.explicitStatus ?? project.statusField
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
