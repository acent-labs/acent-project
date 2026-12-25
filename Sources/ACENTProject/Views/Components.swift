import ACENTProjectCore
import SwiftUI

struct DeskSegments<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(id: Value, name: String)]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(options, id: \.id) { option in
                FilterChip(active: selection == option.id) { selection = option.id } label: {
                    Text(option.name)
                }
            }
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

struct DeskMenu<Value: Hashable>: View {
    @Environment(\.deskFonts) private var fonts
    let title: String
    @Binding var selection: Value
    let options: [(id: Value, name: String)]
    @State private var hovering = false

    var body: some View {
        let name = options.first { $0.id == selection }?.name ?? title
        Menu {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.id) { option in Text(option.name).tag(option.id) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: Space.sm) {
                Text(name).font(fonts.font(13, .semibold)).lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.down").font(.system(size: fonts.px(10), weight: .semibold))
                    .foregroundStyle(Theme.fgMuted)
            }
            .padding(.horizontal, Space.md).padding(.vertical, 6)
            .foregroundStyle(Theme.fg)
            .background(hovering ? Theme.bgGrayTint : Theme.bgElevated, in: RoundedRectangle(cornerRadius: Radius.md))
            .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(Theme.border))
            .contentShape(RoundedRectangle(cornerRadius: Radius.md))
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .fixedSize()
        .onHover { hovering = $0 }
        .accessibilityLabel(title)
        .accessibilityValue(name)
        .help(name)
    }
}

func ciColor(_ state: String?) -> Color {
    switch state?.uppercased() {
    case "SUCCESS": return Theme.success
    case "FAILURE", "ERROR", "TIMED_OUT", "STARTUP_FAILURE", "ACTION_REQUIRED": return Theme.danger
    case "CANCELLED", "SKIPPED", "NEUTRAL", "STALE": return Theme.fgMuted
    case nil, "": return .clear
    default: return Theme.warning
    }
}

func ciLabel(_ state: String?) -> String {
    switch state?.uppercased() {
    case "SUCCESS": return L10n.t("CI 통과")
    case "FAILURE", "TIMED_OUT", "STARTUP_FAILURE": return L10n.t("CI 실패")
    case "ERROR": return L10n.t("CI 오류")
    case "CANCELLED": return L10n.t("취소됨")
    case "SKIPPED": return L10n.t("건너뜀")
    case "PENDING", "EXPECTED", "IN_PROGRESS", "QUEUED", "WAITING", "REQUESTED": return L10n.t("CI 진행 중")
    case nil, "": return ""
    default: return state ?? ""
    }
}

func optionColor(_ name: String?) -> Color {
    switch name {
    case "BLUE": return Color(hex: 0x0969DA)
    case "GREEN": return Color(hex: 0x1F883D)
    case "YELLOW": return Color(hex: 0xBF8700)
    case "ORANGE": return Color(hex: 0xBC4C00)
    case "RED": return Color(hex: 0xCF222E)
    case "PINK": return Color(hex: 0xBF3989)
    case "PURPLE": return Color(hex: 0x8250DF)
    default: return Theme.fgMuted
    }
}

enum ChipTone { case plain, bad, ok, warn, info }

struct Chip: View {
    @Environment(\.deskFonts) private var fonts
    let text: String
    var tone: ChipTone = .plain

    var body: some View {
        Text(text)
            .font(fonts.pill)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundStyle(fg)
            .background(bg, in: Capsule(style: .circular))
            .fixedSize()
    }

    private var fg: Color {
        switch tone {
        case .plain: return Theme.fgMuted
        case .bad: return Theme.danger
        case .ok: return Theme.success
        case .warn: return Theme.warning
        case .info: return Theme.info
        }
    }

    private var bg: Color {
        switch tone {
        case .plain: return Theme.bgGrayTint
        case .bad: return Theme.dangerFill
        case .ok: return Theme.successFill
        case .warn: return Theme.warningFill
        case .info: return Theme.infoFill
        }
    }
}

struct Dot: View {
    let color: Color
    var size: CGFloat = 8
    var body: some View { Circle().fill(color).frame(width: size, height: size) }
}

struct CIChip: View {
    let state: String?
    var body: some View {
        let l = ciLabel(state)
        if !l.isEmpty {
            let tone: ChipTone = {
                switch state?.uppercased() {
                case "SUCCESS": return .ok
                case "FAILURE", "ERROR", "TIMED_OUT", "STARTUP_FAILURE": return .bad
                case "CANCELLED", "SKIPPED": return .plain
                default: return .warn
                }
            }()
            Chip(text: l, tone: tone)
        }
    }
}

struct ReviewChip: View {
    let decision: String?
    var body: some View {
        switch decision ?? "" {
        case "APPROVED": Chip(text: L10n.t("승인됨"), tone: .ok)
        case "CHANGES_REQUESTED": Chip(text: L10n.t("변경 요청"), tone: .warn)
        case "REVIEW_REQUIRED": Chip(text: L10n.t("리뷰 필요"))
        default: EmptyView()
        }
    }
}

/// 이슈·PR 번호를 카드와 목록에서 바로 읽히게 하는 배지.
struct WorkNumberBadge: View {
    @Environment(\.deskFonts) private var fonts
    let text: String

    var body: some View {
        Text(text)
            .font(fonts.monoNumber)
            .monospacedDigit()
            .foregroundStyle(Theme.fg)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Theme.bgGrayTint, in: RoundedRectangle(cornerRadius: Radius.sm))
            .overlay(RoundedRectangle(cornerRadius: Radius.sm).strokeBorder(Theme.border.opacity(0.85)))
            .fixedSize()
            .lineLimit(1)
            .accessibilityLabel(text)
    }
}

struct KindIcon: View {
    let kind: WorkKind
    var body: some View {
        switch kind {
        case .pr:
            Image(systemName: "arrow.triangle.pull").foregroundStyle(Theme.accent)
        case .issue:
            Image(systemName: "smallcircle.filled.circle").foregroundStyle(Theme.accent)
        case .draft:
            Image(systemName: "note.text").foregroundStyle(Theme.fgMuted)
        case .hidden:
            Image(systemName: "lock").foregroundStyle(Theme.fgMuted)
        }
    }
}

struct WorkRow: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    let work: Work
    var showRepo = true
    var repository: String?

    var body: some View {
        Button {
            if work.kind == .pr {
                store.openPull(work, repository: repository)
            } else if work.kind == .issue, let repo = work.repo ?? repository {
                store.openIssues(repo: repo, issueID: work.id)
            } else {
                store.open(work.url)
            }
        } label: {
            HStack(alignment: .top, spacing: Space.md) {
                KindIcon(kind: work.kind).font(.system(size: fonts.px(14))).frame(width: fonts.px(16)).padding(.top, 2)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.sm) {
                        Text(work.title).font(fonts.body).foregroundStyle(Theme.fg).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(Fmt.rel(work.updated)).font(fonts.caption).foregroundStyle(Theme.fgMuted).monospacedDigit().fixedSize()
                    }
                    WrapLayout(spacing: 6) {
                        if !work.numberLabel.isEmpty { WorkNumberBadge(text: work.numberLabel) }
                        if showRepo, !work.repoShortName.isEmpty {
                            Text(work.repoShortName).lineLimit(1).truncationMode(.middle)
                        } else if showRepo, !work.ref.isEmpty {
                            Text(work.ref).lineLimit(1).truncationMode(.middle)
                        }
                        CIChip(state: work.ci)
                        ReviewChip(decision: work.review)
                        if work.mergeable == "CONFLICTING" { Chip(text: L10n.t("충돌"), tone: .bad) }
                        if work.isDraft { Chip(text: L10n.t("초안")) }
                        ForEach(work.labels.prefix(2), id: \.name) { Chip(text: $0.name) }
                        if let a = work.author { Text("@\(a)").lineLimit(1) }
                    }
                    .font(fonts.caption)
                    .foregroundStyle(Theme.fgMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
        }
        .buttonStyle(ACENTRowButtonStyle())
        .help(work.url?.absoluteString ?? "")
        .contextMenu {
            ForEach(ContextMenus.workRow(work: work, repository: repository)) { entry in
                switch entry.action {
                case .open:
                    Button(entry.title) {
                        if work.kind == .pr {
                            store.openPull(work, repository: repository)
                        } else if work.kind == .issue, let repo = work.repo ?? repository {
                            store.openIssues(repo: repo, issueID: work.id)
                        } else {
                            store.open(work.url)
                        }
                    }
                case .openGitHub:
                    if let url = work.url { Button(entry.title) { store.open(url) } }
                case .copyLink:
                    if let url = work.url { Button(entry.title) { store.copy(url.absoluteString) } }
                case .copyReference:
                    if let reference = ContextMenus.workReference(work, repository: repository) {
                        Button(entry.title) { store.copy(reference) }
                    }
                default:
                    EmptyView()
                }
            }
        }
    }
}

struct FollowRow: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    let ref: FollowRef
    var trailing: String = ""
    var trailingHot = false

    var body: some View {
        Button { store.openProjectItem(ref) } label: {
            HStack(alignment: .top, spacing: Space.md) {
                KindIcon(kind: ref.item.work.kind).font(.system(size: fonts.px(14))).frame(width: fonts.px(16)).padding(.top, 2)
                VStack(alignment: .leading, spacing: 6) {
                    Text(ref.item.work.title).font(fonts.body).foregroundStyle(Theme.fg).lineLimit(1)
                    WrapLayout(spacing: 6) {
                        Text(ref.project.title)
                        if let sp = ref.span { Text("~\(Fmt.md(sp.end))") }
                        if ref.item.work.assignees.isEmpty {
                            if ref.item.work.kind == .issue || ref.item.work.kind == .pr { Chip(text: L10n.t("담당자 없음"), tone: .warn) }
                        } else {
                            Text(ref.item.work.assignees.map { "@" + $0 }.joined(separator: " "))
                        }
                    }
                    .font(fonts.caption)
                    .foregroundStyle(Theme.fgMuted)
                    .lineLimit(1)
                }
                Spacer(minLength: Space.sm)
                Text(trailing).font(trailingHot ? fonts.label : fonts.caption).monospacedDigit()
                    .foregroundStyle(trailingHot ? Theme.followUpText : Theme.fgMuted)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
        }
        .buttonStyle(ACENTRowButtonStyle())
        .contextMenu {
            ForEach(ContextMenus.followRow(ref: ref)) { entry in
                switch entry.action {
                case .open:
                    Button(entry.title) { store.openProjectItem(ref) }
                case .openGitHub:
                    if let url = ref.item.work.url ?? ref.project.url {
                        Button(entry.title) { store.open(url) }
                    }
                case .copyLink:
                    if let url = ref.item.work.url ?? ref.project.url {
                        Button(entry.title) { store.copy(url.absoluteString) }
                    }
                case .copyReference:
                    if let reference = ContextMenus.workReference(ref.item.work, repository: nil) {
                        Button(entry.title) { store.copy(reference) }
                    }
                default:
                    EmptyView()
                }
            }
        }
    }
}

struct Panel<Content: View>: View {
    @Environment(\.deskFonts) private var fonts
    let title: String
    var count: String = ""
    var hot = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.sm) {
                if hot { FollowUpMark(height: fonts.px(16)) }
                Text(title).font(fonts.headline).foregroundStyle(Theme.fg)
                Spacer()
                Text(count).font(fonts.label).monospacedDigit().foregroundStyle(hot ? Theme.followUpText : Theme.fgMuted)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            BorderLine()
            content
        }
        .clipShape(RoundedRectangle(cornerRadius: Radius.md))
        .acentPanel()
    }
}

struct PanelDivider: View {
    var body: some View { RuleLine() }
}

struct EmptyLine: View {
    @Environment(\.deskFonts) private var fonts
    let text: String
    var body: some View {
        Text(text)
            .font(fonts.callout)
            .foregroundStyle(Theme.fgMuted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
    }
}

struct LoadingLine: View {
    @Environment(\.deskFonts) private var fonts
    var text = L10n.t("불러오는 중")
    var body: some View {
        HStack(spacing: Space.sm) { ProgressView().controlSize(.small); Text(text).foregroundStyle(Theme.fgMuted) }
            .font(fonts.callout)
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
    }
}

struct Tile: View {
    @Environment(\.deskFonts) private var fonts
    let value: String
    let label: String
    var hot = false
    var action: (() -> Void)?

    var body: some View {
        let card = VStack(alignment: .leading, spacing: Space.xs) {
            Text(value).font(fonts.metric).monospacedDigit().foregroundStyle(hot ? Theme.followUpText : Theme.fg)
            Text(label).font(fonts.caption).foregroundStyle(Theme.fgMuted).lineLimit(2, reservesSpace: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .acentCard(hot ? .tinted : .border, padding: EdgeInsets(top: Space.lg, leading: Space.xl, bottom: Space.lg, trailing: Space.xl))
        .contentShape(Rectangle())
        if let action {
            Button(action: action) { card }.buttonStyle(.plain)
        } else {
            card
        }
    }
}

struct WarningBanner: View {
    @Environment(\.deskFonts) private var fonts
    let messages: [String]
    var body: some View {
        if !messages.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                ForEach(Array(messages.prefix(4).enumerated()), id: \.offset) { _, m in
                    Label(m, systemImage: "exclamationmark.triangle").font(fonts.caption).textSelection(.enabled)
                }
            }
            .foregroundStyle(Theme.warning)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.md)
            .background(Theme.warningFill, in: RoundedRectangle(cornerRadius: Radius.md))
        }
    }
}

struct RepoLoadNotice: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store

    var body: some View {
        if !store.repoNotices.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                Label(L10n.t("일부 저장소를 불러오지 못했습니다."), systemImage: "exclamationmark.triangle")
                    .fontWeight(.semibold)
                ForEach(Array(store.repoNotices.prefix(2).enumerated()), id: \.offset) { _, message in
                    Text(message).lineLimit(2).textSelection(.enabled)
                }
                Button(store.isRefreshing ? L10n.t("다시 불러오는 중…") : L10n.t("다시 시도")) {
                    Task { await store.refreshAll() }
                }
                .buttonStyle(ACENTLinkButtonStyle())
                .disabled(store.isRefreshing)
            }
            .font(fonts.caption)
            .foregroundStyle(Theme.warning)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.sm)
            .background(Theme.warningFill, in: RoundedRectangle(cornerRadius: Radius.md))
            .help(store.repoNotices.joined(separator: "\n"))
        }
    }
}

struct ReferenceWarningIndicator: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(\.openURL) private var openURL
    @Environment(AppStore.self) private var store
    @State private var shown = false

    var body: some View {
        if !store.referenceWarnings.isEmpty {
            Button {
                shown.toggle()
            } label: {
                Label("\(store.referenceWarnings.count)", systemImage: "exclamationmark.triangle")
            }
            .buttonStyle(.automatic)
            .help(L10n.noticesCount(store.referenceWarnings.count))
            .popover(isPresented: $shown, arrowEdge: .bottom) {
                VStack(alignment: .leading, spacing: Space.md) {
                    Text(L10n.t("참고용 경고")).font(fonts.headline)
                    ForEach(store.referenceWarnings) { warning in
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(warning.title).font(fonts.callout).textSelection(.enabled)
                            HStack(spacing: Space.sm) {
                                if let organization = warning.organization {
                                    Button(L10n.t("이 조직 무시")) { store.ignoreOrganization(organization) }
                                        .buttonStyle(ACENTLinkButtonStyle())
                                }
                                if let url = warning.approvalURL(clientID: store.githubClientID) {
                                    Button(L10n.t("승인 페이지 열기")) { openURL(url) }
                                        .buttonStyle(ACENTLinkButtonStyle())
                                }
                                Button(L10n.t("복사")) { store.copy(warning.copyText) }
                                    .buttonStyle(ACENTLinkButtonStyle())
                            }
                            DisclosureGroup(L10n.t("원본 메시지")) {
                                Text(warning.detail).font(fonts.caption).textSelection(.enabled)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(.vertical, Space.xs)
                        Divider()
                    }
                }
                .padding(Space.lg)
                .frame(width: 380, alignment: .leading)
                .presentationCompactAdaptation(.popover)
            }
        }
    }
}

extension Optional where Wrapped == Int {
    var text: String { map(String.init) ?? "–" }
}
