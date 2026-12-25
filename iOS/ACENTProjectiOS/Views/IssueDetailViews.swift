import ACENTProjectCore
import SwiftUI

struct IssueMetadataEditor: View {
    @Environment(AppStore.self) private var store
    @Bindable var desk: IssueWorkspace
    let issue: DeskIssue
    var projectID: String?

    @State private var picker: IssueField?
    @State private var projectPicker: ProjectFieldPick?
    @State private var textDraft = ""
    @State private var dateDraft = Date()
    @State private var fieldProblem: String?
    @State private var showMoreProperties = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            coreGrid
            labelsRow
            morePropertiesToggle
            if showMoreProperties {
                secondaryGrid
            }
            if desk.saving {
                ProgressView(L10n.t("이슈 속성을 저장하는 중"))
                    .font(IOSFont.caption)
            }
            if let error = desk.saveError {
                Text(error).font(IOSFont.caption).foregroundStyle(IOSTheme.danger)
            }
            if let fieldProblem {
                Text(fieldProblem).font(IOSFont.caption).foregroundStyle(IOSTheme.danger)
            }
            ForEach(projectLinks) { link in
                if let error = store.statusErrors[link.project.id] {
                    Text(error).font(IOSFont.caption).foregroundStyle(IOSTheme.danger)
                }
            }
        }
        .sheet(item: $picker) { field in
            IssueFieldPickerSheet(desk: desk, issue: currentIssue, field: field)
        }
        .sheet(item: $projectPicker) { pick in
            projectEditor(pick)
        }
        .task(id: issue.id) {
            await store.loadProjects(forIssue: issue.id, preferredProjectID: projectID)
        }
    }

    private var projectLinks: [IssueProjectLink] {
        store.projectLinks(forIssue: issue.id, preferredProjectID: projectID)
    }

    private var filledSecondaryCount: Int {
        IssueDetailMetadata.filledSecondaryCount(issue: currentIssue, links: projectLinks)
    }

    private var coreGrid: some View {
        LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 8) {
            stateCell
            ForEach(projectLinks) { link in
                if let status = IssueDetailMetadata.statusField(in: link.project) {
                    projectCell(link, field: status, title: coreTitle(L10n.t("진행 현황"), link: link))
                }
            }
            metadataCell(field: .assignees, title: L10n.t("담당자"), value: assigneeText)
            ForEach(projectLinks) { link in
                if let priority = IssueDetailMetadata.priorityField(in: link.project) {
                    projectCell(link, field: priority, title: coreTitle(L10n.t("우선순위"), link: link))
                }
            }
        }
    }

    private var secondaryGrid: some View {
        LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 8) {
            metadataCell(
                field: .milestone,
                title: L10n.t("마일스톤"),
                value: currentIssue.milestone?.name ?? L10n.t("없음")
            )
            ForEach(projectLinks) { link in
                ForEach(IssueDetailMetadata.secondaryProjectFields(in: link.project)) { field in
                    projectCell(link, field: field, title: coreTitle(field.name, link: link))
                }
            }
        }
    }

    private var gridColumns: [GridItem] {
        [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
    }

    private var morePropertiesToggle: some View {
        Button {
            withAnimation(.easeInOut(duration: 0.2)) {
                showMoreProperties.toggle()
            }
        } label: {
            HStack(spacing: 6) {
                Text(L10n.moreProperties(filled: filledSecondaryCount, expanded: showMoreProperties))
                    .font(IOSFont.caption.weight(.semibold))
                    .foregroundStyle(IOSTheme.interactive)
                Spacer()
                Image(systemName: showMoreProperties ? "chevron.up" : "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(IOSTheme.fgMuted)
            }
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L10n.moreProperties(filled: filledSecondaryCount, expanded: showMoreProperties))
    }

    private func coreTitle(_ title: String, link: IssueProjectLink) -> String {
        projectLinks.count > 1 ? "\(title) · \(link.project.title)" : title
    }

    private var currentIssue: DeskIssue {
        desk.details[issue.id] ?? issue
    }

    private var assigneeText: String {
        let names = currentIssue.assignees.list.map(\.name)
        return names.isEmpty ? L10n.t("없음") : names.map { "@" + $0 }.joined(separator: ", ")
    }

    private var stateCell: some View {
        Button {
            Task { await desk.toggleState(currentIssue) }
        } label: {
            MetadataGridCell(
                title: L10n.t("상태"),
                value: currentIssue.open ? L10n.t("열림") : L10n.t("닫힘"),
                tint: currentIssue.open ? IOSTheme.success : IOSTheme.fgMuted,
                editable: currentIssue.canSetState && !desk.saving
            )
        }
        .buttonStyle(.plain)
        .disabled(!currentIssue.canSetState || desk.saving)
        .accessibilityLabel(currentIssue.open ? L10n.t("이슈 닫기") : L10n.t("다시 열기"))
    }

    private var labelsRow: some View {
        Button {
            picker = .labels
        } label: {
            IOSWrapLayout(spacing: 6) {
                Text(L10n.t("라벨"))
                    .font(IOSFont.caption)
                    .foregroundStyle(IOSTheme.fgMuted)
                if currentIssue.labels.list.isEmpty {
                    MetadataChip(title: L10n.t("라벨"), value: L10n.t("없음"), editable: currentIssue.canEdit(.labels))
                } else {
                    ForEach(currentIssue.labels.list) { LabelChip(label: $0) }
                }
                if currentIssue.canEdit(.labels) {
                    Image(systemName: "plus.circle")
                        .font(IOSFont.caption)
                        .foregroundStyle(IOSTheme.interactive)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(!currentIssue.canEdit(.labels) || desk.saving)
        .accessibilityLabel(L10n.t("라벨 편집"))
    }

    private func metadataCell(field: IssueField, title: String, value: String) -> some View {
        Button {
            picker = field
        } label: {
            MetadataGridCell(
                title: title,
                value: value,
                editable: currentIssue.canEdit(field) && !desk.saving
            )
        }
        .buttonStyle(.plain)
        .disabled(!currentIssue.canEdit(field) || desk.saving)
    }

    private func projectCell(_ link: IssueProjectLink, field: PField, title: String) -> some View {
        let value = link.item.displayValue(for: field) ?? L10n.t("미지정")
        let editable = store.issueProjectFieldTarget(link.project, link.item, field) != nil
        return Button {
            projectPicker = ProjectFieldPick(link: link, field: field)
            textDraft = link.item.storedValue(for: field) ?? ""
            if field.dataType == "DATE", let raw = link.item.dates[field.id], let day = Fmt.day(raw) {
                dateDraft = day
            } else {
                dateDraft = Date()
            }
        } label: {
            MetadataGridCell(title: title, value: value, editable: editable)
        }
        .buttonStyle(.plain)
        .disabled(!editable)
        .accessibilityLabel("\(link.project.title) \(title)")
    }

    @ViewBuilder
    private func projectEditor(_ pick: ProjectFieldPick) -> some View {
        let field = pick.field
        NavigationStack {
            Group {
                switch field.dataType {
                case "SINGLE_SELECT":
                    optionList(pick, options: field.options, selected: pick.link.item.single[field.id])
                case "ITERATION":
                    optionList(pick, options: field.iterations, selected: pick.link.item.iterationIDs[field.id])
                case "DATE":
                    Form {
                        DatePicker(field.name, selection: $dateDraft, displayedComponents: .date)
                        Button(L10n.t("저장")) {
                            Task { await saveProject(pick, raw: Fmt.dayString(dateDraft)) }
                        }
                        Button(L10n.t("필드 비우기"), role: .destructive) {
                            Task { await saveProject(pick, raw: nil) }
                        }
                    }
                    .iosThemedScrollBackground()
                default:
                    Form {
                        TextField(field.dataType == "NUMBER" ? L10n.t("숫자") : L10n.t("텍스트"), text: $textDraft)
                            .keyboardType(field.dataType == "NUMBER" ? .decimalPad : .default)
                        Button(L10n.t("저장")) {
                            Task { await saveProject(pick, raw: textDraft) }
                        }
                        Button(L10n.t("필드 비우기"), role: .destructive) {
                            Task { await saveProject(pick, raw: nil) }
                        }
                    }
                    .iosThemedScrollBackground()
                }
            }
            .iosCanvasBackground()
            .navigationTitle(field.name)
            .navigationBarTitleDisplayMode(.inline)
            .iosThemedNavigationBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("취소")) { projectPicker = nil }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func optionList(_ pick: ProjectFieldPick, options: [OptionNode], selected: String?) -> some View {
        List {
            Button(L10n.t("미지정")) {
                Task { await saveProject(pick, raw: nil) }
            }
            ForEach(options) { option in
                Button {
                    Task { await saveProject(pick, raw: option.id) }
                } label: {
                    HStack {
                        Text(option.name).foregroundStyle(IOSTheme.fg)
                        Spacer()
                        if selected == option.id {
                            Image(systemName: "checkmark").foregroundStyle(IOSTheme.interactive)
                        }
                    }
                }
            }
        }
        .iosThemedScrollBackground()
    }

    private func saveProject(_ pick: ProjectFieldPick, raw: String?) async {
        guard let project = store.displayedProject(pick.link.project.id),
              let item = project.items.first(where: { $0.id == pick.link.item.id }),
              let card = store.issueProjectFieldTarget(project, item, pick.field)
        else {
            projectPicker = nil
            return
        }
        if pick.field.dataType == "NUMBER", let raw, ProjectFieldWrite.parse(field: pick.field, raw: raw) == nil {
            fieldProblem = L10n.t("숫자를 입력해 주세요.")
            return
        }
        fieldProblem = nil
        await store.changeIssueProjectField(card, raw: raw)
        projectPicker = nil
    }
}

private struct ProjectFieldPick: Identifiable {
    var id: String { link.id + "/" + field.id }
    let link: IssueProjectLink
    let field: PField
}

struct IssueFieldPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Bindable var desk: IssueWorkspace
    let issue: DeskIssue
    let field: IssueField
    @State private var options: IssueChoices?
    @State private var problem: String?
    @State private var search = ""
    @State private var selected: Set<String> = []

    var body: some View {
        NavigationStack {
            Group {
                if let options {
                    List {
                        if field == .milestone {
                            Button(L10n.t("마일스톤 해제")) {
                                Task {
                                    await desk.set(nil, from: options, on: current)
                                    dismiss()
                                }
                            }
                        }
                        if field != .milestone, !selected.isEmpty {
                            Button(field == .labels ? L10n.t("라벨 모두 해제") : L10n.t("담당자 없음")) {
                                selected = []
                            }
                        }
                        ForEach(filtered(options)) { option in
                            Button {
                                toggle(option, options: options)
                            } label: {
                                HStack {
                                    if field == .labels {
                                        Circle()
                                            .fill(Color(githubHex: option.color) ?? IOSTheme.fgMuted)
                                            .frame(width: 8, height: 8)
                                    }
                                    Text(field == .assignees ? "@" + option.name : option.name)
                                        .foregroundStyle(IOSTheme.fg)
                                    Spacer()
                                    if isSelected(option) {
                                        Image(systemName: "checkmark").foregroundStyle(IOSTheme.interactive)
                                    }
                                }
                            }
                        }
                        if filtered(options).isEmpty {
                            Text(L10n.t("선택 가능한 항목이 없습니다.")).foregroundStyle(IOSTheme.fgMuted)
                        }
                    }
                    .iosThemedScrollBackground()
                } else if let problem {
                    ContentUnavailableView(problem, systemImage: "exclamationmark.triangle")
                } else {
                    ProgressView()
                }
            }
            .iosCanvasBackground()
            .navigationTitle(L10n.t(field.rawValue))
            .navigationBarTitleDisplayMode(.inline)
            .iosThemedNavigationBar()
            .searchable(text: $search, prompt: L10n.t("찾기"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("취소")) { dismiss() }
                }
                if field != .milestone {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.t("적용")) {
                            Task { await apply(options) }
                        }
                        .disabled(desk.saving || options == nil)
                    }
                }
            }
            .task {
                selected = Set(current.values(field).map(\.id))
                do { options = try await desk.choices(field, for: current) }
                catch { if !LoadCancellation.shouldIgnore(error) { problem = error.localizedDescription } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var current: DeskIssue { desk.details[issue.id] ?? issue }

    private func filtered(_ options: IssueChoices) -> [IssueOption] {
        let existing = current.values(field)
        let all = existing + options.values.filter { candidate in !existing.contains { $0.id == candidate.id } }
        guard !search.isEmpty else { return all }
        return all.filter { $0.name.localizedCaseInsensitiveContains(search) }
    }

    private func isSelected(_ option: IssueOption) -> Bool {
        field == .milestone ? current.milestone?.id == option.id : selected.contains(option.id)
    }

    private func toggle(_ option: IssueOption, options: IssueChoices) {
        if field == .milestone {
            Task {
                await desk.set(option, from: options, on: current)
                dismiss()
            }
            return
        }
        if selected.contains(option.id) { selected.remove(option.id) }
        else { selected.insert(option.id) }
    }

    private func apply(_ options: IssueChoices?) async {
        guard let options else { return }
        let chosen = (current.values(field) + options.values).reduce(into: [IssueOption]()) { result, option in
            if selected.contains(option.id), !result.contains(where: { $0.id == option.id }) {
                result.append(option)
            }
        }
        await desk.setMembership(field, to: chosen, on: current)
        if desk.saveError == nil { dismiss() }
    }
}
