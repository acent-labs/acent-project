import ACENTProjectCore
import SwiftUI

struct IssueMetadataEditor: View {
    @Environment(AppStore.self) private var store
    @Bindable var desk: IssueWorkspace
    let issue: DeskIssue
    var projectID: String?

    @State private var picker: IssueField?
    @State private var showProperties = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            coreChipRow
            labelsAndPropertiesRow
            if desk.saving {
                ProgressView(L10n.t("이슈 속성을 저장하는 중"))
                    .font(IOSFont.caption)
            }
            if let error = desk.saveError {
                Text(error).font(IOSFont.caption).foregroundStyle(IOSTheme.danger)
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
        .sheet(isPresented: $showProperties) {
            IssuePropertiesSheet(desk: desk, issue: issue, projectID: projectID)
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

    private var currentIssue: DeskIssue {
        desk.details[issue.id] ?? issue
    }

    private var coreChipRow: some View {
        IOSWrapLayout(spacing: 6) {
            stateChip
            ForEach(projectLinks) { link in
                if let status = IssueDetailMetadata.statusField(in: link.project) {
                    projectSelectChip(
                        link,
                        field: status,
                        icon: "clock",
                        tint: IOSTheme.info,
                        fill: IOSTheme.bgBlueTint
                    )
                }
            }
            assigneeChip
            ForEach(projectLinks) { link in
                if let priority = IssueDetailMetadata.priorityField(in: link.project) {
                    projectSelectChip(
                        link,
                        field: priority,
                        icon: "flag.fill",
                        tint: IOSTheme.warning,
                        fill: IOSTheme.warningFill
                    )
                }
            }
        }
    }

    private var labelsAndPropertiesRow: some View {
        IOSWrapLayout(spacing: 6) {
            if currentIssue.labels.list.isEmpty {
                Button {
                    picker = .labels
                } label: {
                    InlineMetaChip(
                        value: L10n.t("+ 라벨"),
                        tint: IOSTheme.interactive,
                        fill: IOSTheme.bgGrayTint,
                        bordered: true,
                        showsChevron: false
                    )
                }
                .buttonStyle(.plain)
                .disabled(!currentIssue.canEdit(.labels) || desk.saving)
                .accessibilityLabel(L10n.t("라벨 편집"))
            } else {
                ForEach(currentIssue.labels.list) { LabelChip(label: $0) }
                Button {
                    picker = .labels
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(IOSTheme.interactive)
                        .frame(width: 28, height: 28)
                        .background(IOSTheme.bgGrayTint, in: Capsule())
                        .overlay(Capsule().strokeBorder(IOSTheme.divider, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(!currentIssue.canEdit(.labels) || desk.saving)
                .accessibilityLabel(L10n.t("라벨 편집"))
            }
            Button {
                showProperties = true
            } label: {
                InlineMetaChip(
                    icon: "ellipsis",
                    value: L10n.propertiesChip(filled: filledSecondaryCount),
                    tint: IOSTheme.interactive,
                    fill: IOSTheme.bgGrayTint,
                    bordered: true,
                    showsChevron: false
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.propertiesChip(filled: filledSecondaryCount))
        }
    }

    private var stateChip: some View {
        let open = currentIssue.open
        return Menu {
            Button {
                if !open { Task { await desk.toggleState(currentIssue) } }
            } label: {
                if open {
                    Label(L10n.t("열림"), systemImage: "checkmark")
                } else {
                    Text(L10n.t("열림"))
                }
            }
            Button {
                if open { Task { await desk.toggleState(currentIssue) } }
            } label: {
                if open {
                    Text(L10n.t("이슈 닫기"))
                } else {
                    Label(L10n.t("닫힘"), systemImage: "checkmark")
                }
            }
        } label: {
            InlineMetaChip(
                showsDot: true,
                value: open ? L10n.t("열림") : L10n.t("닫힘"),
                tint: open ? IOSTheme.success : IOSTheme.fgMuted,
                fill: open ? IOSTheme.successFill : IOSTheme.bgGrayTint
            )
        }
        .disabled(!currentIssue.canSetState || desk.saving)
        .accessibilityLabel(open ? L10n.t("열림") : L10n.t("닫힘"))
    }

    private var assigneeChip: some View {
        Button {
            picker = .assignees
        } label: {
            InlineMetaChip(
                icon: "person",
                value: assigneeChipText,
                tint: IOSTheme.fg,
                fill: IOSTheme.bgGrayTint,
                bordered: true
            )
        }
        .buttonStyle(.plain)
        .disabled(!currentIssue.canEdit(.assignees) || desk.saving)
        .accessibilityLabel(L10n.t("담당자"))
    }

    private var assigneeChipText: String {
        let names = currentIssue.assignees.list.map(\.name)
        if names.isEmpty { return L10n.t("담당자") }
        return names.map { "@" + $0 }.joined(separator: ", ")
    }

    @ViewBuilder
    private func projectSelectChip(
        _ link: IssueProjectLink,
        field: PField,
        icon: String,
        tint: Color,
        fill: Color
    ) -> some View {
        let value = chipValue(link.item.displayValue(for: field) ?? L10n.t("미지정"), link: link)
        let editable = store.issueProjectFieldTarget(link.project, link.item, field) != nil
        if editable {
            Menu {
                projectSelectMenu(link, field: field)
            } label: {
                InlineMetaChip(icon: icon, value: value, tint: tint, fill: fill)
            }
            .disabled(desk.saving)
            .accessibilityLabel("\(link.project.title) \(field.name)")
        } else {
            InlineMetaChip(icon: icon, value: value, tint: tint, fill: fill, showsChevron: false)
                .accessibilityLabel("\(link.project.title) \(field.name)")
        }
    }

    @ViewBuilder
    private func projectSelectMenu(_ link: IssueProjectLink, field: PField) -> some View {
        let selected = link.item.single[field.id]
        Button(L10n.t("미지정")) {
            Task { await saveProject(link, field: field, raw: nil) }
        }
        ForEach(field.options) { option in
            Button {
                Task { await saveProject(link, field: field, raw: option.id) }
            } label: {
                if selected == option.id {
                    Label(option.name, systemImage: "checkmark")
                } else {
                    Text(option.name)
                }
            }
        }
    }

    private func chipValue(_ value: String, link: IssueProjectLink) -> String {
        projectLinks.count > 1 ? "\(value) · \(link.project.title)" : value
    }

    private func saveProject(_ link: IssueProjectLink, field: PField, raw: String?) async {
        guard let project = store.displayedProject(link.project.id),
              let item = project.items.first(where: { $0.id == link.item.id }),
              let card = store.issueProjectFieldTarget(project, item, field)
        else { return }
        await store.changeIssueProjectField(card, raw: raw)
    }
}

private struct IssuePropertiesSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Bindable var desk: IssueWorkspace
    let issue: DeskIssue
    var projectID: String?

    @State private var picker: IssueField?
    @State private var projectPicker: ProjectFieldPick?
    @State private var textDraft = ""
    @State private var dateDraft = Date()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    sectionHeader(L10n.t("이슈 속성"))
                    milestoneRow
                    ForEach(projectLinks) { link in
                        let fields = IssueDetailMetadata.secondaryProjectFields(in: link.project)
                        if !fields.isEmpty {
                            sectionHeader(projectSectionTitle(link))
                            ForEach(fields) { field in
                                projectFieldRow(link, field: field)
                            }
                        }
                    }
                    if desk.saving {
                        ProgressView(L10n.t("이슈 속성을 저장하는 중"))
                            .font(IOSFont.caption)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)
                    }
                    if let error = desk.saveError {
                        Text(error)
                            .font(IOSFont.caption)
                            .foregroundStyle(IOSTheme.danger)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 8)
                    }
                }
                .padding(.bottom, 24)
            }
            .iosCanvasBackground()
            .navigationTitle(L10n.t("속성"))
            .navigationBarTitleDisplayMode(.inline)
            .iosThemedNavigationBar()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.t("완료")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .sheet(item: $picker) { field in
            IssueFieldPickerSheet(desk: desk, issue: currentIssue, field: field)
        }
        .sheet(item: $projectPicker) { pick in
            ProjectFieldEditorSheet(
                pick: pick,
                textDraft: $textDraft,
                dateDraft: $dateDraft
            )
        }
    }

    private var projectLinks: [IssueProjectLink] {
        store.projectLinks(forIssue: issue.id, preferredProjectID: projectID)
    }

    private var currentIssue: DeskIssue {
        desk.details[issue.id] ?? issue
    }

    private func projectSectionTitle(_ link: IssueProjectLink) -> String {
        projectLinks.count > 1 ? "\(L10n.t("프로젝트 필드")) · \(link.project.title)" : L10n.t("프로젝트 필드")
    }

    private func sectionHeader(_ title: String) -> some View {
        Text(title)
            .font(IOSFont.caption.weight(.semibold))
            .foregroundStyle(IOSTheme.fgMuted)
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 6)
    }

    private var milestoneRow: some View {
        let filled = currentIssue.milestone != nil
        return Button {
            picker = .milestone
        } label: {
            propertyRow(
                label: L10n.t("마일스톤"),
                value: currentIssue.milestone?.name ?? L10n.t("미지정"),
                filled: filled,
                showsChevron: currentIssue.canEdit(.milestone)
            )
        }
        .buttonStyle(.plain)
        .disabled(!currentIssue.canEdit(.milestone) || desk.saving)
    }

    @ViewBuilder
    private func projectFieldRow(_ link: IssueProjectLink, field: PField) -> some View {
        let display = link.item.displayValue(for: field)
        let filled = !(display?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let value = filled ? (display ?? L10n.t("미지정")) : L10n.t("미지정")
        let editable = store.issueProjectFieldTarget(link.project, link.item, field) != nil && !desk.saving
        if field.dataType == "SINGLE_SELECT" || field.dataType == "ITERATION" {
            if editable {
                Menu {
                    projectOptionMenu(link, field: field)
                } label: {
                    propertyRow(label: field.name, value: value, filled: filled, showsChevron: true)
                }
            } else {
                propertyRow(label: field.name, value: value, filled: filled, showsChevron: false)
            }
        } else {
            Button {
                projectPicker = ProjectFieldPick(link: link, field: field)
                textDraft = link.item.storedValue(for: field) ?? ""
                if field.dataType == "DATE", let raw = link.item.dates[field.id], let day = Fmt.day(raw) {
                    dateDraft = day
                } else {
                    dateDraft = Date()
                }
            } label: {
                propertyRow(label: field.name, value: value, filled: filled, showsChevron: editable)
            }
            .buttonStyle(.plain)
            .disabled(!editable)
        }
    }

    @ViewBuilder
    private func projectOptionMenu(_ link: IssueProjectLink, field: PField) -> some View {
        let options = field.dataType == "ITERATION" ? field.iterations : field.options
        let selected = field.dataType == "ITERATION" ? link.item.iterationIDs[field.id] : link.item.single[field.id]
        Button(L10n.t("미지정")) {
            Task { await saveProject(link, field: field, raw: nil) }
        }
        ForEach(options) { option in
            Button {
                Task { await saveProject(link, field: field, raw: option.id) }
            } label: {
                if selected == option.id {
                    Label(option.name, systemImage: "checkmark")
                } else {
                    Text(option.name)
                }
            }
        }
    }

    private func propertyRow(label: String, value: String, filled: Bool, showsChevron: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: 8) {
                Text(label)
                    .font(IOSFont.callout)
                    .foregroundStyle(IOSTheme.fgMuted)
                    .lineLimit(1)
                Text(":")
                    .font(IOSFont.callout)
                    .foregroundStyle(IOSTheme.fgMuted)
                Text(value)
                    .font(IOSFont.callout)
                    .foregroundStyle(filled ? IOSTheme.fg : IOSTheme.fgSubtle)
                    .lineLimit(1)
                Spacer(minLength: 8)
                if showsChevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(IOSTheme.fgSubtle)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Rectangle()
                .fill(IOSTheme.divider)
                .frame(height: 1)
                .padding(.leading, 16)
        }
        .contentShape(Rectangle())
    }

    private func saveProject(_ link: IssueProjectLink, field: PField, raw: String?) async {
        guard let project = store.displayedProject(link.project.id),
              let item = project.items.first(where: { $0.id == link.item.id }),
              let card = store.issueProjectFieldTarget(project, item, field)
        else { return }
        await store.changeIssueProjectField(card, raw: raw)
    }
}

private struct ProjectFieldPick: Identifiable {
    var id: String { link.id + "/" + field.id }
    let link: IssueProjectLink
    let field: PField
}

private struct ProjectFieldEditorSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let pick: ProjectFieldPick
    @Binding var textDraft: String
    @Binding var dateDraft: Date
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                if pick.field.dataType == "DATE" {
                    DatePicker(pick.field.name, selection: $dateDraft, displayedComponents: .date)
                    Button(L10n.t("저장")) {
                        Task { await save(raw: Fmt.dayString(dateDraft)) }
                    }
                    Button(L10n.t("필드 비우기"), role: .destructive) {
                        Task { await save(raw: nil) }
                    }
                } else {
                    TextField(pick.field.dataType == "NUMBER" ? L10n.t("숫자") : L10n.t("텍스트"), text: $textDraft)
                        .keyboardType(pick.field.dataType == "NUMBER" ? .decimalPad : .default)
                    Button(L10n.t("저장")) {
                        Task { await save(raw: textDraft) }
                    }
                    Button(L10n.t("필드 비우기"), role: .destructive) {
                        Task { await save(raw: nil) }
                    }
                }
                if let problem {
                    Text(problem).font(IOSFont.caption).foregroundStyle(IOSTheme.danger)
                }
            }
            .iosThemedScrollBackground()
            .navigationTitle(pick.field.name)
            .navigationBarTitleDisplayMode(.inline)
            .iosThemedNavigationBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.t("취소")) { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func save(raw: String?) async {
        guard let project = store.displayedProject(pick.link.project.id),
              let item = project.items.first(where: { $0.id == pick.link.item.id }),
              let card = store.issueProjectFieldTarget(project, item, pick.field)
        else {
            dismiss()
            return
        }
        if let raw, ProjectFieldWrite.parse(field: pick.field, raw: raw) == nil {
            if pick.field.dataType == "NUMBER" {
                problem = L10n.t("숫자를 입력해 주세요.")
            } else {
                problem = L10n.t("텍스트를 입력해 주세요.")
            }
            return
        }
        problem = nil
        await store.changeIssueProjectField(card, raw: raw)
        if let error = store.statusErrors[pick.link.project.id] {
            problem = error
            return
        }
        dismiss()
    }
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
