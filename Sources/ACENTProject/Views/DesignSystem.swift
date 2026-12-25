import ACENTProjectCore
import SwiftUI

enum ACENTButtonKind {
    case primary, accent, ghost, text, danger
}

enum ACENTButtonSize {
    case sm, md, lg

    var fontPx: CGFloat {
        switch self {
        case .sm: return 13
        case .md: return 14
        case .lg: return 15
        }
    }

    var vertical: CGFloat {
        switch self {
        case .sm: return 6
        case .md: return 10
        case .lg: return 12
        }
    }

    var horizontal: CGFloat {
        switch self {
        case .sm: return 12
        case .md: return 18
        case .lg: return 22
        }
    }
}

struct ACENTButtonStyle: ButtonStyle {
    var kind: ACENTButtonKind
    var size: ACENTButtonSize
    var fullWidth = false

    init(_ kind: ACENTButtonKind = .ghost, size: ACENTButtonSize = .md, fullWidth: Bool = false) {
        self.kind = kind
        self.size = size
        self.fullWidth = fullWidth
    }

    func makeBody(configuration: Configuration) -> some View {
        ACENTButtonBody(configuration: configuration, kind: kind, size: size, fullWidth: fullWidth)
    }
}

private struct ACENTButtonBody: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(\.isEnabled) private var enabled
    let configuration: ButtonStyleConfiguration
    let kind: ACENTButtonKind
    let size: ACENTButtonSize
    let fullWidth: Bool
    @State private var hovering = false

    var body: some View {
        let horizontal = kind == .text && size == .md ? 6 : size.horizontal
        configuration.label
            .font(fonts.font(size.fontPx, .semibold))
            .lineLimit(1)
            .labelStyle(ACENTButtonLabelStyle())
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.horizontal, horizontal)
            .padding(.vertical, size.vertical)
            .foregroundStyle(foreground)
            .background(fill, in: RoundedRectangle(cornerRadius: Radius.md))
            .overlay {
                if kind == .ghost {
                    RoundedRectangle(cornerRadius: Radius.md).strokeBorder(Theme.border)
                }
            }
            .opacity(kind == .text && hovering && enabled ? 0.6 : 1)
            .scaleEffect(configuration.isPressed && enabled ? 0.985 : 1)
            .contentShape(RoundedRectangle(cornerRadius: Radius.md))
            .onHover { hovering = $0 }
            .animation(Motion.fast, value: hovering)
            .animation(Motion.press, value: configuration.isPressed)
    }

    private var foreground: Color {
        guard enabled else { return Theme.fgMuted }
        switch kind {
        case .primary: return Theme.onPrimary
        case .accent: return Theme.fgOnAccent
        case .ghost, .text: return configuration.role == .destructive ? Theme.danger : Theme.fg
        case .danger: return Theme.danger
        }
    }

    private var fill: Color {
        if !enabled {
            return kind == .text ? .clear : Theme.bgGrayTint
        }
        switch kind {
        case .primary: return hovering ? Theme.primaryFillHover : Theme.primaryFill
        case .accent: return hovering ? Theme.interactiveFillHover : Theme.interactiveFill
        case .ghost, .danger: return hovering ? Theme.bgGrayTint : .clear
        case .text: return .clear
        }
    }
}

private struct ACENTButtonLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.sm) {
            configuration.icon
            configuration.title
        }
    }
}

struct ACENTIconButtonStyle: ButtonStyle {
    var bordered = false

    func makeBody(configuration: Configuration) -> some View {
        ACENTIconButtonBody(configuration: configuration, bordered: bordered)
    }
}

private struct ACENTIconButtonBody: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(\.isEnabled) private var enabled
    let configuration: ButtonStyleConfiguration
    let bordered: Bool
    @State private var hovering = false

    var body: some View {
        let side: CGFloat = bordered ? 32 : 28
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: fonts.px(16) * 0.875, weight: .regular))
            .frame(width: side, height: side)
            .foregroundStyle(hovering && enabled ? Theme.fg : Theme.fgMuted)
            .background(hovering && enabled ? Theme.bgGrayTint : (bordered ? Theme.bgElevated : .clear),
                        in: RoundedRectangle(cornerRadius: Radius.md))
            .overlay {
                if bordered { RoundedRectangle(cornerRadius: Radius.md).strokeBorder(Theme.border) }
            }
            .opacity(enabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed && enabled ? 0.985 : 1)
            .contentShape(RoundedRectangle(cornerRadius: Radius.md))
            .onHover { hovering = $0 }
            .animation(Motion.fast, value: hovering)
    }
}

struct ACENTLinkButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ACENTLinkBody(configuration: configuration)
    }
}

private struct ACENTLinkBody: View {
    @Environment(\.isEnabled) private var enabled
    let configuration: ButtonStyleConfiguration
    @State private var hovering = false

    var body: some View {
        configuration.label
            .foregroundStyle(enabled ? Theme.interactive : Theme.fgMuted)
            .opacity(hovering && enabled ? 0.7 : 1)
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .animation(Motion.fast, value: hovering)
    }
}

struct ACENTRowButtonStyle: ButtonStyle {
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        ACENTRowBody(configuration: configuration, selected: selected)
    }
}

private struct ACENTRowBody: View {
    let configuration: ButtonStyleConfiguration
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        configuration.label
            .background(selected ? Theme.bgBlueTint : (hovering ? Theme.bgGrayTint : .clear))
            .overlay(alignment: .leading) {
                if selected { Rectangle().fill(Theme.accent).frame(width: 3) }
            }
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
            .animation(Motion.fast, value: hovering)
    }
}

struct ACENTField: ViewModifier {
    @Environment(\.deskFonts) private var fonts
    @Environment(\.isEnabled) private var enabled
    var error = false
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(fonts.body)
            .focused($focused)
            .padding(.horizontal, Space.md)
            .padding(.vertical, 10)
            .foregroundStyle(enabled ? Theme.fg : Theme.fgMuted)
            .background(enabled ? Theme.bgElevated : Theme.bgGrayTint, in: RoundedRectangle(cornerRadius: Radius.md))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.md)
                    .strokeBorder(error ? Theme.danger : (focused ? Theme.interactive : Theme.border))
            }
            .background {
                if focused && !error {
                    RoundedRectangle(cornerRadius: Radius.md).stroke(Theme.focusRing, lineWidth: 6)
                }
            }
            .animation(Motion.fast, value: focused)
    }
}

extension View {
    func acentField(error: Bool = false) -> some View {
        modifier(ACENTField(error: error))
    }
}

enum CardStyle {
    case border, elevated, tinted
}

struct ACENTCard: ViewModifier {
    var style: CardStyle
    var padding: EdgeInsets?

    func body(content: Content) -> some View {
        let inset = padding ?? EdgeInsets(top: Space.xl, leading: 22, bottom: Space.xl, trailing: 22)
        switch style {
        case .border:
            content.padding(inset)
                .background(Theme.bgElevated, in: RoundedRectangle(cornerRadius: Radius.md))
                .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(Theme.border))
        case .elevated:
            content.padding(inset)
                .background(Theme.bgElevated, in: RoundedRectangle(cornerRadius: Radius.lg))
                .acentShadow(.md)
        case .tinted:
            content.padding(inset)
                .background(Theme.bgBlueTint, in: RoundedRectangle(cornerRadius: Radius.md))
        }
    }
}

extension View {
    func acentCard(_ style: CardStyle = .border, padding: EdgeInsets? = nil) -> some View {
        modifier(ACENTCard(style: style, padding: padding))
    }

    func acentPanel() -> some View {
        background(Theme.bgElevated, in: RoundedRectangle(cornerRadius: Radius.md))
            .overlay(RoundedRectangle(cornerRadius: Radius.md).strokeBorder(Theme.border))
    }
}

enum TagTone {
    case solid, accent, outline, muted, danger, warning, info, ai, success
}

struct Tag: View {
    @Environment(\.deskFonts) private var fonts
    let text: String
    var tone: TagTone = .muted
    var dot = false
    var color: Color?

    var body: some View {
        HStack(spacing: 6) {
            if dot || color != nil {
                Circle().fill(color ?? foreground).frame(width: 6, height: 6)
            }
            Text(text).lineLimit(1)
        }
        .font(fonts.badge)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .foregroundStyle(foreground)
        .background(fill, in: RoundedRectangle(cornerRadius: Radius.sm))
        .overlay {
            if tone == .outline { RoundedRectangle(cornerRadius: Radius.sm).strokeBorder(Theme.border) }
        }
        .fixedSize()
    }

    private var foreground: Color {
        switch tone {
        case .solid: return Theme.onPrimary
        case .accent, .info, .ai: return Theme.info
        case .outline: return Theme.fg
        case .muted: return Theme.fgMuted
        case .danger: return Theme.danger
        case .warning: return Theme.warning
        case .success: return Theme.success
        }
    }

    private var fill: Color {
        switch tone {
        case .solid: return Theme.primaryFill
        case .accent: return Theme.tagAccentFill
        case .outline: return Theme.bgElevated
        case .muted: return Theme.bgGrayTint
        case .danger: return Theme.dangerFill
        case .warning: return Theme.warningFill
        case .info: return Theme.infoFill
        case .ai: return Theme.aiFill
        case .success: return Theme.successFill
        }
    }
}

struct FilterChip<Label: View>: View {
    let active: Bool
    let action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: action) { label }
            .buttonStyle(FilterChipStyle(active: active))
            .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct FilterChipStyle: ButtonStyle {
    var active: Bool

    func makeBody(configuration: Configuration) -> some View {
        FilterChipBody(configuration: configuration, active: active)
    }
}

private struct FilterChipBody: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(\.isEnabled) private var enabled
    let configuration: ButtonStyleConfiguration
    let active: Bool
    @State private var hovering = false

    var body: some View {
        configuration.label
            .font(fonts.font(12, .semibold))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, Space.md)
            .frame(height: fonts.px(28))
            .foregroundStyle(active ? Theme.onPrimary : (enabled ? Theme.fg : Theme.fgMuted))
            .background(active ? Theme.primaryFill : (hovering && enabled ? Theme.bgGrayTint : Theme.bgElevated), in: Capsule(style: .circular))
            .overlay(Capsule(style: .circular).strokeBorder(active ? Theme.primaryFill : Theme.border))
            .contentShape(Capsule(style: .circular))
            .scaleEffect(configuration.isPressed && enabled ? 0.985 : 1)
            .onHover { hovering = $0 }
            .animation(Motion.fast, value: hovering)
    }
}

struct UnderlineTabs<Value: Hashable>: View {
    @Environment(\.deskFonts) private var fonts
    let title: String
    @Binding var selection: Value
    let options: [(id: Value, name: String)]

    var body: some View {
        HStack(spacing: Space.xl) {
            ForEach(options, id: \.id) { option in
                let selected = selection == option.id
                Button { selection = option.id } label: {
                    Text(option.name)
                        .font(fonts.font(14, .semibold))
                        .foregroundStyle(selected ? Theme.fg : Theme.fgMuted)
                        .padding(.vertical, Space.sm)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(selected ? Theme.interactive : .clear).frame(height: 2)
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .overlay(alignment: .bottom) { RuleLine() }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(title)
    }
}

struct PropertyRow<Value: View>: View {
    @Environment(\.deskFonts) private var fonts
    let label: String
    let icon: String
    @ViewBuilder var value: Value

    var body: some View {
        HStack(alignment: .center, spacing: Space.md) {
            HStack(spacing: Space.sm) {
                Image(systemName: icon)
                    .font(.system(size: fonts.px(13), weight: .regular))
                    .foregroundStyle(Theme.fgMuted)
                    .frame(width: fonts.px(16))
                Text(label).font(fonts.callout).foregroundStyle(Theme.fgMuted).lineLimit(1)
            }
            .frame(width: fonts.px(112), alignment: .leading)
            value
                .font(fonts.callout)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(minHeight: fonts.px(32))
    }
}

struct PropertyValueLabel: View {
    @Environment(\.deskFonts) private var fonts
    @Environment(\.isEnabled) private var enabled
    let text: String
    var placeholder = false
    var color: Color?
    var editable = true
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            if let color { Circle().fill(color).frame(width: 8, height: 8) }
            Text(text)
                .foregroundStyle(placeholder ? Theme.fgSubtle : Theme.fg)
                .lineLimit(1)
                .truncationMode(.tail)
            if editable && enabled && hovering {
                Image(systemName: "chevron.down")
                    .font(.system(size: fonts.px(10), weight: .semibold))
                    .foregroundStyle(Theme.fgMuted)
            }
        }
        .font(fonts.callout)
        .padding(.horizontal, Space.sm)
        .padding(.vertical, Space.xs)
        .background(hovering && editable && enabled ? Theme.bgGrayTint : .clear, in: RoundedRectangle(cornerRadius: Radius.sm))
        .contentShape(RoundedRectangle(cornerRadius: Radius.sm))
        .onHover { hovering = $0 }
        .animation(Motion.fast, value: hovering)
    }
}

struct InlineMenu<Content: View>: View {
    let text: String
    var placeholder = false
    var color: Color?
    var editable = true
    @ViewBuilder var content: Content

    var body: some View {
        if editable {
            Menu {
                content
            } label: {
                PropertyValueLabel(text: text, placeholder: placeholder, color: color, editable: true)
            }
            .menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .fixedSize()
        } else {
            PropertyValueLabel(text: text, placeholder: placeholder, color: color, editable: false)
        }
    }
}

struct ACENTChipToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        FilterChip(active: configuration.isOn) { configuration.isOn.toggle() } label: {
            configuration.label.labelStyle(ACENTChipLabelStyle())
        }
    }
}

private struct ACENTChipLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.xs) {
            configuration.icon
            configuration.title
        }
    }
}

struct SearchField: View {
    @Environment(\.deskFonts) private var fonts
    let prompt: String
    @Binding var text: String
    @FocusState private var focused: Bool

    init(_ prompt: String, text: Binding<String>) {
        self.prompt = prompt
        _text = text
    }

    var body: some View {
        HStack(spacing: Space.sm) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: fonts.px(13)))
                .foregroundStyle(Theme.fgMuted)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .font(fonts.callout)
                .foregroundStyle(Theme.fg)
                .focused($focused)
            if !text.isEmpty {
                Button { text = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.fgSubtle)
                }
                .buttonStyle(.plain)
                .help(L10n.t("검색어 지우기"))
            }
        }
        .padding(.horizontal, Space.md)
        .frame(height: fonts.px(36))
        .background(Theme.bgGrayTint, in: RoundedRectangle(cornerRadius: Radius.md))
        .overlay {
            RoundedRectangle(cornerRadius: Radius.md)
                .strokeBorder(focused ? Theme.interactive : .clear)
        }
        .background {
            if focused { RoundedRectangle(cornerRadius: Radius.md).stroke(Theme.focusRing, lineWidth: 6) }
        }
        .animation(Motion.fast, value: focused)
    }
}
