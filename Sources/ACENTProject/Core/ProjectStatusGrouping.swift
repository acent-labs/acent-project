import Foundation

/// 모바일 프로젝트 화면이 이슈·카드를 상태별로 묶고 거를 때 쓰는 규칙.
package enum ProjectStatusGrouping {
    package static let unassignedID = "__unassigned__"
    package static let openFallbackID = "__open__"
    package static let closedFallbackID = "__closed__"

    package struct Column: Equatable, Identifiable {
        package let id: String
        package let name: String
        package var items: [PItem]

        package init(id: String, name: String, items: [PItem]) {
            self.id = id
            self.name = name
            self.items = items
        }

        package var count: Int { items.count }
    }

    /// GitHub Projects Status(또는 상태) 필드. 없으면 nil이고, 화면은 열림/닫힘으로 나눈다.
    package static func statusField(in project: Project) -> PField? {
        if let explicit = project.explicitStatus, !explicit.options.isEmpty {
            return explicit
        }
        if let named = project.singleFields.first(where: { $0.name.contains("상태") }), !named.options.isEmpty {
            return named
        }
        return nil
    }

    /// 프로젝트 Status 옵션 순서를 유지하고, 값이 없는 카드는 미지정으로 모은다.
    /// Status가 없으면 이슈·PR의 열림/닫힘을 쓴다.
    package static func columns(for project: Project) -> [Column] {
        columns(for: project, items: project.items)
    }

    package static func columns(for project: Project, items: [PItem]) -> [Column] {
        if let field = statusField(in: project) {
            return statusColumns(field: field, items: items)
        }
        return fallbackColumns(items: items)
    }

    /// `filterID`가 nil이거나 비어 있으면 모든 열을 그대로 둔다.
    package static func visibleColumns(_ columns: [Column], filterID: String?) -> [Column] {
        guard let filterID, !filterID.isEmpty else { return columns }
        return columns.filter { $0.id == filterID }
    }

    package static func columnID(for item: PItem, in project: Project) -> String {
        if let field = statusField(in: project) {
            if let option = project.option(field, item), field.options.contains(where: { $0.id == option.id }) {
                return option.id
            }
            return unassignedID
        }
        return item.work.isClosed ? closedFallbackID : openFallbackID
    }

    private static func statusColumns(field: PField, items: [PItem]) -> [Column] {
        let known = Set(field.options.map(\.id))
        var columns = field.options.map { option in
            Column(id: option.id, name: option.name, items: items.filter { $0.single[field.id] == option.id })
        }
        let unassigned = items.filter { item in
            guard let value = item.single[field.id] else { return true }
            return !known.contains(value)
        }
        if !unassigned.isEmpty {
            columns.append(Column(id: unassignedID, name: L10n.t(BoardDrag.unassignedName), items: unassigned))
        }
        return columns
    }

    private static func fallbackColumns(items: [PItem]) -> [Column] {
        let open = items.filter { !$0.work.isClosed }
        let closed = items.filter(\.work.isClosed)
        var columns = [Column(id: openFallbackID, name: L10n.t("열림"), items: open)]
        if !closed.isEmpty {
            columns.append(Column(id: closedFallbackID, name: L10n.t("닫힘"), items: closed))
        }
        return columns
    }
}
