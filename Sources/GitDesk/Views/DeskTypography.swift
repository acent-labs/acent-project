import SwiftUI

enum DeskTextSize: Int, CaseIterable {
    case small = 14
    case standard = 16
    case large = 18
    case extraLarge = 20

    static let key = "deskTextSize"
}

struct DeskFonts: Equatable {
    static let nameKey = "deskFontName"
    static let choices: [(id: String, name: String)] = {
        let manager = NSFontManager.shared
        let required = CharacterSet(charactersIn: "가"..."힣").union(CharacterSet(charactersIn: "Git123"))
        let families = manager.availableFontFamilies.compactMap { family -> (id: String, name: String)? in
            guard !family.hasPrefix("."),
                  let font = manager.font(withFamily: family, traits: [], weight: 5, size: 16),
                  font.coveredCharacterSet.isSuperset(of: required) else { return nil }
            return (font.fontName, manager.localizedName(forFamily: family, face: nil))
        }
        return [("", "시스템 기본")] + families.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }()

    let size: DeskTextSize
    let name: String

    init(size: DeskTextSize = .standard, name: String = "") {
        self.size = size
        self.name = !name.isEmpty && Self.choices.contains(where: { $0.id == name }) ? name : ""
    }

    private func font(_ points: CGFloat) -> Font {
        name.isEmpty ? .system(size: points) : .custom(name, fixedSize: points)
    }

    var points: CGFloat { CGFloat(size.rawValue) }
    var body: Font { font(points) }
    var callout: Font { font(points - 1) }
    var caption: Font { font(points - 2) }
    var badge: Font { font(points - 3) }
    var headline: Font { body.weight(.semibold) }
    var title: Font { font(points + 4).bold() }
    var metric: Font { font(points + 10).bold() }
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

    func body(content: Content) -> some View {
        let fonts = DeskFonts(size: size, name: name)
        content
            .environment(\.deskFonts, fonts)
            .font(fonts.body)
            .controlSize(fonts.points > 16 ? .large : .regular)
            .environment(\.defaultMinListRowHeight, fonts.points + 14)
    }
}

struct TypographySettings: View {
    @Environment(\.deskFonts) private var fonts
    @AppStorage(DeskTextSize.key) private var size = DeskTextSize.standard
    @AppStorage(DeskFonts.nameKey) private var name = ""

    var body: some View {
        Section {
            LabeledContent("글꼴") {
                DeskMenu(title: "글꼴", selection: Binding(get: { fonts.name }, set: { name = $0 }),
                         options: DeskFonts.choices)
            }
            LabeledContent("글자 크기") {
                DeskSegments(title: "글자 크기", selection: $size, options: DeskTextSize.allCases.map {
                    ($0, $0 == .standard ? "\($0.rawValue) pt (기본)" : "\($0.rawValue) pt")
                })
            }
            LabeledContent("미리보기") {
                Text("프로젝트 홈 · \(AppIdentity.name) #128").font(fonts.body).foregroundStyle(.primary)
            }
        }
    }
}
