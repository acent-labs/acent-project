import SwiftUI

struct DeskSegments<Value: Hashable>: View {
    @Environment(\.deskFonts) private var fonts
    let title: String
    @Binding var selection: Value
    let options: [(id: Value, name: String)]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.id) { option in
                let selected = selection == option.id
                Button { selection = option.id } label: {
                    Text(option.name)
                        .font(fonts.body.weight(selected ? .semibold : .regular))
                        .foregroundStyle(Color.primary)
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .background(selected ? Theme.surface : .clear, in: Capsule())
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .fixedSize()
        .padding(3)
        .background(.quaternary, in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

struct DeskMenu<Value: Hashable>: View {
    @Environment(\.deskFonts) private var fonts
    let title: String
    @Binding var selection: Value
    let options: [(id: Value, name: String)]

    var body: some View {
        let name = options.first { $0.id == selection }?.name ?? title
        Menu {
            Picker(title, selection: $selection) {
                ForEach(options, id: \.id) { option in Text(option.name).tag(option.id) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 7) {
                Text(name).font(fonts.callout).lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.down").font(fonts.badge.weight(.medium))
            }
            .padding(.horizontal, 10).padding(.vertical, 6)
            .foregroundStyle(Color.primary)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        }
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(name)
        .help(name)
    }
}

// MARK: - 색

enum Palette {
    static let red = Color(red: 0.77, green: 0.15, blue: 0.12)
    static let green = Color(red: 0.12, green: 0.48, blue: 0.20)
    static let orange = Color(red: 0.70, green: 0.31, blue: 0.0)
    static let yellow = Color(red: 0.79, green: 0.54, blue: 0.0)
    static let blue = Color(red: 0.04, green: 0.36, blue: 0.77)
    static let gray = Color(red: 0.54, green: 0.54, blue: 0.56)
}

func ciColor(_ state: String?) -> Color {
    switch state?.uppercased() {
    case "SUCCESS": return Palette.green
    case "FAILURE", "ERROR", "TIMED_OUT", "STARTUP_FAILURE", "ACTION_REQUIRED": return Palette.red
    case "CANCELLED", "SKIPPED", "NEUTRAL", "STALE": return Palette.gray
    case nil, "": return .clear
    default: return Palette.yellow
    }
}

func ciLabel(_ state: String?) -> String {
    switch state?.uppercased() {
    case "SUCCESS": return "CI 통과"
    case "FAILURE", "TIMED_OUT", "STARTUP_FAILURE": return "CI 실패"
    case "ERROR": return "CI 오류"
    case "CANCELLED": return "취소됨"
    case "SKIPPED": return "건너뜀"
    case "PENDING", "EXPECTED", "IN_PROGRESS", "QUEUED", "WAITING", "REQUESTED": return "CI 진행 중"
    case nil, "": return ""
    default: return state ?? ""
    }
}

/// GitHub Projects 단일 선택 옵션 색
func optionColor(_ name: String?) -> Color {
    switch name {
    case "BLUE": return Palette.blue
    case "GREEN": return Palette.green
    case "YELLOW": return Palette.yellow
    case "ORANGE": return Palette.orange
    case "RED": return Palette.red
    case "PINK": return Color(red: 0.75, green: 0.2, blue: 0.5)
    case "PURPLE": return Color(red: 0.45, green: 0.3, blue: 0.75)
    default: return Palette.gray
    }
}

// MARK: - 작은 부품

enum ChipTone { case plain, bad, ok, warn }

struct Chip: View {
    @Environment(\.deskFonts) private var fonts
    let text: String
    var tone: ChipTone = .plain

    var body: some View {
        Text(text)
            .font(fonts.badge)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .foregroundStyle(fg)
            .background(bg, in: Capsule())
    }

    private var fg: Color {
        switch tone {
        case .plain: return .secondary
        case .bad: return Palette.red
        case .ok: return Palette.green
        case .warn: return Palette.orange
        }
    }

    private var bg: Color {
        switch tone {
        case .plain: return Color.secondary.opacity(0.12)
        case .bad: return Palette.red.opacity(0.12)
        case .ok: return Palette.green.opacity(0.12)
        case .warn: return Palette.orange.opacity(0.13)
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
        case "APPROVED": Chip(text: "승인됨", tone: .ok)
        case "CHANGES_REQUESTED": Chip(text: "변경 요청", tone: .warn)
        case "REVIEW_REQUIRED": Chip(text: "리뷰 필요")
        default: EmptyView()
        }
    }
}

struct KindIcon: View {
    let kind: WorkKind
    var body: some View {
        switch kind {
        case .pr:
            Image(systemName: "arrow.triangle.pull").foregroundStyle(Palette.green)
        case .issue:
            Image(systemName: "smallcircle.filled.circle").foregroundStyle(Palette.blue)
        case .draft:
            Image(systemName: "note.text").foregroundStyle(.secondary)
        case .hidden:
            Image(systemName: "lock").foregroundStyle(.secondary)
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
            HStack(alignment: .top, spacing: 10) {
                KindIcon(kind: work.kind).font(fonts.body).frame(width: 16).padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(work.title).lineLimit(1)
                    HStack(spacing: 6) {
                        if showRepo, !work.ref.isEmpty { Text(work.ref) }
                        else if let n = work.number { Text("#\(n)") }
                        CIChip(state: work.ci)
                        ReviewChip(decision: work.review)
                        if work.mergeable == "CONFLICTING" { Chip(text: "충돌", tone: .bad) }
                        if work.isDraft { Chip(text: "초안") }
                        ForEach(work.labels.prefix(2), id: \.name) { Chip(text: $0.name) }
                        if let a = work.author { Text("@\(a)") }
                    }
                    .font(fonts.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Text(Fmt.rel(work.updated)).font(fonts.caption).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(work.url?.absoluteString ?? "")
    }
}

/// 프로젝트 항목 한 줄 (팔로업 목록). 누르면 상세 시트.
struct FollowRow: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(AppStore.self) private var store
    let ref: FollowRef
    var trailing: String = ""
    var trailingHot = false

    var body: some View {
        Button { store.openItem = ref } label: {
            HStack(alignment: .top, spacing: 10) {
                KindIcon(kind: ref.item.work.kind).font(fonts.body).frame(width: 16).padding(.top, 1)
                VStack(alignment: .leading, spacing: 3) {
                    Text(ref.item.work.title).lineLimit(1)
                    HStack(spacing: 6) {
                        Text(ref.project.title)
                        if let sp = ref.span { Text("~\(Fmt.md(sp.end))") }
                        if ref.item.work.assignees.isEmpty {
                            if ref.item.work.kind == .issue || ref.item.work.kind == .pr { Chip(text: "담당자 없음", tone: .warn) }
                        } else {
                            Text(ref.item.work.assignees.map { "@" + $0 }.joined(separator: " "))
                        }
                    }
                    .font(fonts.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                Spacer(minLength: 8)
                Text(trailing).font(fonts.caption.weight(trailingHot ? .semibold : .regular))
                    .foregroundStyle(trailingHot ? Theme.followUpText : Color.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
            HStack(spacing: 8) {
                if hot { FollowUpMark(height: fonts.points) }
                Text(title).font(fonts.headline)
                Spacer()
                Text(count).font(fonts.callout.weight(.semibold)).foregroundStyle(hot ? Theme.followUpText : Color.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            content
        }
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.hairline))
    }
}

struct PanelDivider: View {
    var body: some View { RuleLine().padding(.leading, 12) }
}

struct EmptyLine: View {
    @Environment(\.deskFonts) private var fonts
    let text: String
    var body: some View {
        Text(text)
            .font(fonts.callout)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
    }
}

struct LoadingLine: View {
    @Environment(\.deskFonts) private var fonts
    var text = "불러오는 중"
    var body: some View {
        HStack(spacing: 8) { ProgressView().controlSize(.small); Text(text).foregroundStyle(.secondary) }
            .font(fonts.callout)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
    }
}

struct Tile: View {
    @Environment(\.deskFonts) private var fonts
    let value: String
    let label: String
    var hot = false
    var action: (() -> Void)?

    var body: some View {
        let card = VStack(alignment: .leading, spacing: 2) {
            Text(value).font(fonts.metric).foregroundStyle(hot ? Theme.followUpText : Color.primary)
            Text(label).font(fonts.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(hot ? Theme.followUpFill : Theme.surface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .leading) {
            if hot { FollowUpMark().padding(.vertical, 12) }
        }
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.hairline))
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
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(messages.prefix(4).enumerated()), id: \.offset) { _, m in
                    Label(m, systemImage: "exclamationmark.triangle").font(fonts.caption)
                }
            }
            .foregroundStyle(Palette.orange)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(Palette.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
        }
    }
}

extension Optional where Wrapped == Int {
    var text: String { map(String.init) ?? "–" }
}
