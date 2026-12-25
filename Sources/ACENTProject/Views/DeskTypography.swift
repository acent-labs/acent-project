import ACENTProjectCore
import SwiftUI
import AppKit
import CoreText

enum DeskTextSize: Int, CaseIterable {
    case small = 14
    case standard = 16
    case large = 18
    case extraLarge = 20

    static let key = "deskTextSize"
}

enum BrandFont {
    static let family = "Pretendard Variable"
    static let file = "PretendardVariable"
    static let choiceID = family
    static let naturalLineHeight: CGFloat = 1.193

    @discardableResult
    static func register() -> Bool {
        if isAvailable { return true }
        guard let url = fontURL else { return false }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        return isAvailable
    }

    static var fontURL: URL? {
        if let url = Bundle.main.url(forResource: file, withExtension: "woff2", subdirectory: "Fonts") { return url }
        if Bundle.main.bundleURL.pathExtension == "app" { return nil }
        return Bundle.module.url(forResource: file, withExtension: "woff2", subdirectory: "Fonts")
    }

    static var isAvailable: Bool {
        NSFontManager.shared.availableMembers(ofFontFamily: family)?.isEmpty == false
    }

    static func lineSpacing(size: CGFloat, lineHeight: CGFloat) -> CGFloat {
        DefaultFont.lineSpacing(size: size, lineHeight: lineHeight, naturalLineHeight: naturalLineHeight)
    }
}

/// macOS 기본 한글 글꼴. 공개 패밀리명과 웨이트별 PostScript 이름을 쓴다.
enum DefaultFont {
    static let family = "Apple SD Gothic Neo"
    static let choiceLabel = "Apple SD Gothic Neo (기본)"
    static let naturalLineHeight: CGFloat = 1.2

    static let regular = "AppleSDGothicNeo-Regular"
    static let medium = "AppleSDGothicNeo-Medium"
    static let semibold = "AppleSDGothicNeo-SemiBold"
    static let bold = "AppleSDGothicNeo-Bold"

    static var isAvailable: Bool {
        NSFont(name: regular, size: 16)?.familyName == family
    }

    static func postScriptName(for weight: DeskWeight) -> String {
        switch weight {
        case .regular: return regular
        case .medium: return medium
        case .semibold: return semibold
        case .bold: return bold
        }
    }

    static func lineSpacing(size: CGFloat, lineHeight: CGFloat, naturalLineHeight: CGFloat = naturalLineHeight) -> CGFloat {
        max(0, size * (lineHeight - naturalLineHeight))
    }
}

enum DeskWeight {
    case regular, medium, semibold, bold

    var font: Font.Weight {
        switch self {
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        }
    }

    var nsWeight: Int {
        switch self {
        case .regular: return 5
        case .medium: return 6
        case .semibold: return 8
        case .bold: return 9
        }
    }
}

struct DeskFonts: Equatable {
    static let nameKey = "deskFontName"
    static let choices: [(id: String, name: String)] = {
        BrandFont.register()
        let manager = NSFontManager.shared
        let required = CharacterSet(charactersIn: "가"..."힣").union(CharacterSet(charactersIn: "Git123"))
        let families = manager.availableFontFamilies.compactMap { family -> (id: String, name: String)? in
            guard !family.hasPrefix("."), family != BrandFont.family, family != DefaultFont.family,
                  let font = manager.font(withFamily: family, traits: [], weight: 5, size: 16),
                  font.coveredCharacterSet.isSuperset(of: required) else { return nil }
            return (font.fontName, manager.localizedName(forFamily: family, face: nil))
        }
        var options: [(id: String, name: String)] = [("", DefaultFont.choiceLabel)]
        if BrandFont.isAvailable {
            options.append((BrandFont.choiceID, BrandFont.family))
        }
        return options + families.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }()

    let size: DeskTextSize
    let name: String

    init(size: DeskTextSize = .standard, name: String = "") {
        self.size = size
        self.name = !name.isEmpty && Self.choices.contains(where: { $0.id == name }) ? name : ""
    }

    var points: CGFloat { CGFloat(size.rawValue) }
    var scale: CGFloat { points / 16 }

    func px(_ value: CGFloat) -> CGFloat { value * scale }

    func font(_ px: CGFloat, _ weight: DeskWeight = .regular) -> Font {
        let size = self.px(px)
        if name == BrandFont.choiceID {
            if BrandFont.isAvailable { return .custom(BrandFont.family, fixedSize: size).weight(weight.font) }
        } else if !name.isEmpty {
            return .custom(name, fixedSize: size).weight(weight.font)
        }
        if DefaultFont.isAvailable {
            return .custom(DefaultFont.postScriptName(for: weight), fixedSize: size)
        }
        return .system(size: size, weight: weight.font)
    }

    func nsFont(_ px: CGFloat, _ weight: DeskWeight = .regular) -> NSFont {
        let size = self.px(px)
        if name == BrandFont.choiceID, BrandFont.isAvailable,
           let font = NSFontManager.shared.font(withFamily: BrandFont.family, traits: [], weight: weight.nsWeight, size: size) {
            return font
        }
        if !name.isEmpty, name != BrandFont.choiceID, let selected = NSFont(name: name, size: size) {
            if weight == .regular { return selected }
            if let family = selected.familyName,
               let weighted = NSFontManager.shared.font(withFamily: family, traits: [], weight: weight.nsWeight, size: size) {
                return weighted
            }
            return selected
        }
        if let font = NSFont(name: DefaultFont.postScriptName(for: weight), size: size) {
            return font
        }
        let systemWeight: NSFont.Weight = {
            switch weight {
            case .regular: return .regular
            case .medium: return .medium
            case .semibold: return .semibold
            case .bold: return .bold
            }
        }()
        return NSFont.systemFont(ofSize: size, weight: systemWeight)
    }

    var body: Font { font(16) }
    var headline: Font { font(16, .semibold) }
    var callout: Font { font(14) }
    var caption: Font { font(12) }
    var label: Font { font(12, .semibold) }
    var badge: Font { font(12, .semibold) }
    var pill: Font { font(11, .semibold) }
    /// 이슈·PR 번호처럼 카드에서 바로 스캔해야 하는 고정폭 숫자.
    var monoNumber: Font { .system(size: px(13), weight: .semibold, design: .monospaced) }
    var eyebrow: Font { font(12, .semibold) }
    var button: Font { font(14, .semibold) }
    var title: Font { font(20, .semibold) }
    var metric: Font { font(28, .semibold) }

    var naturalLineHeight: CGFloat {
        name == BrandFont.choiceID ? BrandFont.naturalLineHeight : DefaultFont.naturalLineHeight
    }

    func lineSpacing(size: CGFloat, lineHeight: CGFloat) -> CGFloat {
        DefaultFont.lineSpacing(size: size, lineHeight: lineHeight, naturalLineHeight: naturalLineHeight)
    }

    var bodyLineSpacing: CGFloat { lineSpacing(size: px(16), lineHeight: 1.5) }
    var denseLineSpacing: CGFloat { lineSpacing(size: px(16), lineHeight: 1.4) }
    var captionTracking: CGFloat { px(12) * 0.02 }
    var eyebrowTracking: CGFloat { px(12) * 0.08 }
}

private enum DeskFontsKey: EnvironmentKey {
    static let defaultValue = DeskFonts()
}

extension EnvironmentValues {
    var deskFonts: DeskFonts {
        get { self[DeskFontsKey.self] }
        set { self[DeskFontsKey.self] = newValue }
    }
}

struct DeskTypography: ViewModifier {
    @AppStorage(DeskTextSize.key) private var size = DeskTextSize.standard
    @AppStorage(DeskFonts.nameKey) private var name = ""
    @Bindable private var language = LanguageStore.shared

    func body(content: Content) -> some View {
        let fonts = DeskFonts(size: size, name: name)
        let _ = language.language
        content
            .environment(\.deskFonts, fonts)
            .environment(\.appLanguage, language.language)
            .environment(\.locale, language.language.locale)
            .font(fonts.body)
            .foregroundStyle(Theme.fg, Theme.fgMuted, Theme.fgSubtle)
            .tint(Theme.interactive)
            .buttonStyle(ACENTButtonStyle(.ghost, size: .sm))
            .controlSize(fonts.points > 16 ? .large : .regular)
            .environment(\.defaultMinListRowHeight, fonts.points + 14)
    }
}

struct Eyebrow: View {
    @Environment(\.deskFonts) private var fonts
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text.uppercased())
            .font(fonts.eyebrow)
            .tracking(fonts.eyebrowTracking)
            .foregroundStyle(Theme.fgMuted)
    }
}

struct TypographySettings: View {
    @Environment(\.deskFonts) private var fonts
    @AppStorage(DeskTextSize.key) private var size = DeskTextSize.standard
    @AppStorage(DeskFonts.nameKey) private var name = ""
    @Bindable private var language = LanguageStore.shared

    var body: some View {
        Section {
            LabeledContent(L10n.t("언어")) {
                DeskMenu(title: L10n.t("언어"), selection: $language.preference,
                         options: AppLanguagePreference.allCases.map { ($0, $0.title) })
            }
            LabeledContent(L10n.t("글꼴")) {
                DeskMenu(title: L10n.t("글꼴"), selection: Binding(get: { fonts.name }, set: { name = $0 }),
                         options: DeskFonts.choices.map { ($0.id, $0.id.isEmpty ? L10n.t($0.name) : $0.name) })
            }
            LabeledContent(L10n.t("글자 크기")) {
                DeskSegments(title: L10n.t("글자 크기"), selection: $size, options: DeskTextSize.allCases.map {
                    ($0, L10n.textSize($0.rawValue, standard: $0 == .standard))
                })
            }
            LabeledContent(L10n.t("미리보기")) {
                Text(L10n.previewHome(AppIdentity.name)).font(fonts.body).foregroundStyle(Theme.fg)
            }
        }
    }
}
