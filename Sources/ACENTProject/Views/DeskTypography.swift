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
        max(0, size * (lineHeight - naturalLineHeight))
    }
}

enum DeskWeight {
    case regular, semibold

    var font: Font.Weight { self == .regular ? .regular : .semibold }
}

struct DeskFonts: Equatable {
    static let nameKey = "deskFontName"
    static let choices: [(id: String, name: String)] = {
        BrandFont.register()
        let manager = NSFontManager.shared
        let required = CharacterSet(charactersIn: "가"..."힣").union(CharacterSet(charactersIn: "Git123"))
        let families = manager.availableFontFamilies.compactMap { family -> (id: String, name: String)? in
            guard !family.hasPrefix("."), family != BrandFont.family,
                  let font = manager.font(withFamily: family, traits: [], weight: 5, size: 16),
                  font.coveredCharacterSet.isSuperset(of: required) else { return nil }
            return (font.fontName, manager.localizedName(forFamily: family, face: nil))
        }
        return [("", "Pretendard (ACENT 기본)")] + families.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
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
        if !name.isEmpty { return .custom(name, fixedSize: size).weight(weight.font) }
        if BrandFont.isAvailable { return .custom(BrandFont.family, fixedSize: size).weight(weight.font) }
        return .system(size: size, weight: weight.font)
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

    var bodyLineSpacing: CGFloat { BrandFont.lineSpacing(size: px(16), lineHeight: 1.5) }
    var denseLineSpacing: CGFloat { BrandFont.lineSpacing(size: px(16), lineHeight: 1.4) }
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
