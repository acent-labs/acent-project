import ACENTProjectCore
import SwiftUI

/// 보드·표·간트 항목의 오른쪽 클릭 메뉴. 읽기 동작 뒤에 상태·우선순위 하위 메뉴를 둔다.
struct ProjectItemContextMenu: View {
    @Environment(AppStore.self) private var store
    let project: Project
    let item: PItem
    let span: Span?
    var surface: ContextMenuSurface = .boardCard

    var body: some View {
        let live = store.displayedProject(project.id) ?? project
        let current = live.items.first { $0.id == item.id } ?? item
        let entries = ContextMenus.projectItem(
            surface: surface, project: live, item: current,
            canEditFields: store.canEditFields(live),
            saving: store.isSavingStatus(live.id),
            projectError: store.projectErrors[live.id] != nil)
        ForEach(entries) { entry in
            if entry.dividerBefore { Divider() }
            switch entry.action {
            case .open, .editProperties:
                Button(entry.title) {
                    store.openProjectItem(FollowRef(project: live, item: current, span: span))
                }
                .help(entry.help ?? "")
            case .openGitHub:
                if let url = current.work.url ?? live.url {
                    Button(entry.title) { store.open(url) }
                }
            case .copyLink:
                if let url = current.work.url ?? live.url {
                    Button(entry.title) { store.copy(url.absoluteString) }
                }
            case .status, .priority:
                fieldMenu(entry, project: live, item: current)
            default:
                EmptyView()
            }
        }
    }

    @ViewBuilder
    private func fieldMenu(_ entry: ContextMenuEntry, project: Project, item: PItem) -> some View {
        let field = entry.action == .status ? project.explicitStatus : project.priorityField
        Menu(entry.title) {
            ForEach(entry.children) { choice in
                Button(choice.selected ? "✓ \(choice.title)" : choice.title) {
                    apply(choice, field: field, project: project, item: item)
                }
                .disabled(!choice.enabled)
            }
        }
        .disabled(!entry.enabled)
        .help(entry.help ?? "")
    }

    private func apply(_ choice: ContextMenuChoice, field: PField?, project: Project, item: PItem) {
        guard let field, let card = store.fieldTarget(project, item, field) else { return }
        Task {
            if let optionID = choice.optionID {
                await store.changeField(card, to: optionID)
            } else {
                await store.clearField(card)
            }
        }
    }
}

/// 이슈 목록 행의 담당자·라벨·마일스톤 하위 메뉴.
struct IssueMembershipMenu: View {
    let desk: IssueWorkspace
    let issue: DeskIssue
    let field: IssueField
    let entry: ContextMenuEntry
    @State private var options: IssueChoices?
    @State private var problem: String?

    var body: some View {
        Menu(entry.title) {
            if let options {
                let choices = ContextMenus.issueFieldChoices(
                    field: field, issue: issue, options: options.values, writable: entry.enabled && !desk.saving)
                ForEach(choices) { choice in
                    Button(choice.selected ? "✓ \(choice.title)" : choice.title) {
                        apply(choice, options: options)
                    }
                    .disabled(!choice.enabled)
                }
                if choices.isEmpty {
                    Text(L10n.t("선택 가능한 항목이 없습니다."))
                }
            } else if let problem {
                Text(problem)
            } else {
                Text(L10n.t("불러오는 중"))
            }
        }
        .disabled(!entry.enabled)
        .help(entry.help ?? "")
        .task(id: "\(issue.id)-\(field.rawValue)-\(issue.updatedAt)") {
            guard entry.enabled else { return }
            do { options = try await desk.choices(field, for: issue) }
            catch { if !LoadCancellation.shouldIgnore(error) { problem = error.localizedDescription } }
        }
    }

    private func apply(_ choice: ContextMenuChoice, options: IssueChoices) {
        Task {
            if let optionID = choice.optionID {
                let option = (issue.values(field) + options.values).first { $0.id == optionID }
                await desk.set(option, from: options, on: issue)
            } else {
                await desk.clearAll(field, on: issue)
            }
        }
    }
}
