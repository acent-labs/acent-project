import Foundation

/// 저장소·이슈 화면이 연결된 프로젝트 Status로 이슈를 나눌 때 쓰는 규칙.
package enum IssueStatusGrouping {
    package struct Column: Identifiable {
        package let id: String
        package let name: String
        package var issues: [DeskIssue]

        package init(id: String, name: String, issues: [DeskIssue]) {
            self.id = id
            self.name = name
            self.issues = issues
        }

        package var count: Int { issues.count }
    }

    /// 저장소에 연결된 프로젝트 Status를 우선하고, 없으면 열림/닫힘으로 나눈다.
    package static func columns(issues: [DeskIssue], projects: [Project], repo: String = "") -> [Column] {
        let relevant = relevantProjects(projects, repo: repo)
        if let project = preferredProject(relevant, issues: issues),
           ProjectStatusGrouping.statusField(in: project) != nil {
            return projectColumns(project: project, issues: issues, projects: relevant)
        }
        return fallbackColumns(issues: issues)
    }

    package static func columnID(for issue: DeskIssue, projects: [Project], repo: String = "") -> String {
        columns(issues: [issue], projects: projects, repo: repo).first { !$0.issues.isEmpty }?.id
            ?? (issue.open ? ProjectStatusGrouping.openFallbackID : ProjectStatusGrouping.closedFallbackID)
    }

    private static func relevantProjects(_ projects: [Project], repo: String) -> [Project] {
        guard !repo.isEmpty else { return projects }
        return projects.filter { project in
            project.repos.contains(repo) || project.items.contains { $0.work.repo == repo }
        }
    }

    private static func preferredProject(_ projects: [Project], issues: [DeskIssue]) -> Project? {
        let ids = Set(issues.map(\.id))
        return projects
            .filter { ProjectStatusGrouping.statusField(in: $0) != nil }
            .max { lhs, rhs in
                let left = lhs.items.filter { ids.contains($0.work.id) }.count
                let right = rhs.items.filter { ids.contains($0.work.id) }.count
                if left != right { return left < right }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedDescending
            }
    }

    private static func projectColumns(project: Project, issues: [DeskIssue], projects: [Project]) -> [Column] {
        let field = ProjectStatusGrouping.statusField(in: project)!
        var buckets: [String: [DeskIssue]] = [:]
        var unassigned: [DeskIssue] = []
        for issue in issues {
            if let item = project.items.first(where: { $0.work.id == issue.id }) {
                let column = ProjectStatusGrouping.columnID(for: item, in: project)
                if column == ProjectStatusGrouping.unassignedID {
                    unassigned.append(issue)
                } else {
                    buckets[column, default: []].append(issue)
                }
                continue
            }
            if let match = statusMatch(for: issue, projects: projects, field: field) {
                buckets[match, default: []].append(issue)
            } else {
                unassigned.append(issue)
            }
        }
        var columns = field.options.map { option in
            Column(id: option.id, name: option.name, issues: buckets[option.id] ?? [])
        }
        if !unassigned.isEmpty {
            columns.append(Column(id: ProjectStatusGrouping.unassignedID, name: L10n.t(BoardDrag.unassignedName), issues: unassigned))
        }
        return columns
    }

    private static func statusMatch(for issue: DeskIssue, projects: [Project], field: PField) -> String? {
        for project in projects {
            guard let item = project.items.first(where: { $0.work.id == issue.id }),
                  let other = ProjectStatusGrouping.statusField(in: project),
                  let option = project.option(other, item)
            else { continue }
            if let same = field.options.first(where: { $0.name == option.name }) {
                return same.id
            }
        }
        return nil
    }

    private static func fallbackColumns(issues: [DeskIssue]) -> [Column] {
        let open = issues.filter(\.open)
        let closed = issues.filter { !$0.open }
        var columns = [Column(id: ProjectStatusGrouping.openFallbackID, name: L10n.t("열림"), issues: open)]
        if !closed.isEmpty {
            columns.append(Column(id: ProjectStatusGrouping.closedFallbackID, name: L10n.t("닫힘"), issues: closed))
        }
        return columns
    }
}
