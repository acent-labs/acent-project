import SwiftUI
import CoreText
import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

@MainActor
final class TypographyTests: XCTestCase {
    private struct Sample: View {
        @Environment(\.deskFonts) private var fonts

        var body: some View {
            VStack {
                Text("프로젝트 홈")
                Text("\(AppIdentity.name) #128").font(fonts.caption)
            }
            .fixedSize()
        }
    }

    func testStoredSizeAppliesToRenderedTextAndFallsBackToStandard() async throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        func measure() throws -> CGSize {
            let view = Sample().modifier(DeskTypography()).defaultAppStorage(defaults)
            return try XCTUnwrap(ImageRenderer(content: view).nsImage).size
        }

        let original = try measure()
        var previous = CGSize.zero
        for size in DeskTextSize.allCases {
            defaults.set(size.rawValue, forKey: DeskTextSize.key)
            let current = try measure()
            XCTAssertGreaterThan(current.width, previous.width)
            XCTAssertGreaterThan(current.height, previous.height)
            if size == .standard { XCTAssertEqual(current, original) }
            previous = current
        }
        defaults.set(-1, forKey: DeskTextSize.key)
        XCTAssertEqual(try measure(), original)
    }

    func testUnavailableFontPreservesSizeAndUsesSystemFont() {
        let missing = DeskFonts(size: .large, name: UUID().uuidString)
        XCTAssertEqual(missing, DeskFonts(size: .large))
        XCTAssertEqual(missing.points, 18)
        for option in DeskFonts.choices {
            XCTAssertEqual(DeskFonts(name: option.id).name, option.id)
        }
    }

    func testBundledBrandFontRegistersWithRegularAndSemiboldFaces() throws {
        let url = try XCTUnwrap(BrandFont.fontURL)
        let descriptors = try XCTUnwrap(CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor])
        let names = Set(descriptors.compactMap { CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String })
        XCTAssertTrue(names.isSuperset(of: ["PretendardVariable-Regular", "PretendardVariable-SemiBold"]))
        XCTAssertTrue(BrandFont.register())
        XCTAssertTrue(BrandFont.register())
        let regular = try XCTUnwrap(NSFont(name: "PretendardVariable-Regular", size: 16))
        let semibold = try XCTUnwrap(NSFont(name: "PretendardVariable-SemiBold", size: 16))
        XCTAssertEqual(regular.familyName, BrandFont.family)
        XCTAssertEqual(semibold.familyName, BrandFont.family)
        XCTAssertEqual(DeskFonts.choices.first?.id, "")
        XCTAssertEqual(DeskFonts.choices.first?.name, DefaultFont.choiceLabel)
        XCTAssertTrue(DeskFonts.choices.contains { $0.id == BrandFont.choiceID && $0.name == BrandFont.family })
        XCTAssertFalse(DeskFonts.choices.dropFirst().contains { NSFont(name: $0.id, size: 12)?.familyName == DefaultFont.family })
    }

    func testDefaultFontUsesAppleSDGothicNeoFacesForEveryWeight() throws {
        XCTAssertTrue(DefaultFont.isAvailable)
        let expected: [(DeskWeight, String)] = [
            (.regular, "AppleSDGothicNeo-Regular"),
            (.medium, "AppleSDGothicNeo-Medium"),
            (.semibold, "AppleSDGothicNeo-SemiBold"),
            (.bold, "AppleSDGothicNeo-Bold")
        ]
        let fonts = DeskFonts()
        XCTAssertEqual(fonts.name, "")
        for (weight, postScript) in expected {
            XCTAssertEqual(DefaultFont.postScriptName(for: weight), postScript)
            let face = try XCTUnwrap(NSFont(name: postScript, size: 16))
            XCTAssertEqual(face.familyName, DefaultFont.family)
            XCTAssertEqual(face.fontName, postScript)
            XCTAssertEqual(fonts.nsFont(16, weight).fontName, postScript)
            XCTAssertEqual(fonts.nsFont(16, weight).familyName, DefaultFont.family)
        }
        XCTAssertEqual(NSFontManager.shared.weight(of: try XCTUnwrap(NSFont(name: DefaultFont.regular, size: 16))), 5)
        XCTAssertEqual(NSFontManager.shared.weight(of: try XCTUnwrap(NSFont(name: DefaultFont.medium, size: 16))), 6)
        XCTAssertEqual(NSFontManager.shared.weight(of: try XCTUnwrap(NSFont(name: DefaultFont.semibold, size: 16))), 8)
        XCTAssertEqual(NSFontManager.shared.weight(of: try XCTUnwrap(NSFont(name: DefaultFont.bold, size: 16))), 9)
    }

    func testExplicitPretendardSelectionKeepsBundledBrandFont() throws {
        XCTAssertTrue(BrandFont.register())
        let fonts = DeskFonts(name: BrandFont.choiceID)
        XCTAssertEqual(fonts.name, BrandFont.choiceID)
        let regular = fonts.nsFont(16, .regular)
        let semibold = fonts.nsFont(16, .semibold)
        XCTAssertEqual(regular.familyName, BrandFont.family)
        XCTAssertEqual(semibold.familyName, BrandFont.family)
        XCTAssertNotEqual(regular.fontName, DefaultFont.regular)
    }

    func testDefaultFontLabelsAreLocalizedInKoreanAndEnglish() {
        LanguageStore.shared.pin(.korean)
        XCTAssertEqual(L10n.t(DefaultFont.choiceLabel), "Apple SD Gothic Neo (기본)")
        LanguageStore.shared.pin(.english)
        XCTAssertEqual(L10n.t(DefaultFont.choiceLabel), "Apple SD Gothic Neo (Default)")
        LanguageStore.shared.pin(.korean)
    }

    func testEmptyStoredFontNameUsesAppleSDGothicNeoWhileSavedCustomFontIsKept() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(DeskFonts(name: defaults.string(forKey: DeskFonts.nameKey) ?? "").nsFont(16).fontName, DefaultFont.regular)

        defaults.set("", forKey: DeskFonts.nameKey)
        XCTAssertEqual(DeskFonts(name: defaults.string(forKey: DeskFonts.nameKey) ?? "").name, "")
        XCTAssertEqual(DeskFonts(name: "").nsFont(16, .semibold).fontName, DefaultFont.semibold)

        defaults.set(BrandFont.choiceID, forKey: DeskFonts.nameKey)
        XCTAssertEqual(DeskFonts(name: defaults.string(forKey: DeskFonts.nameKey) ?? "").name, BrandFont.choiceID)
        XCTAssertEqual(DeskFonts(name: BrandFont.choiceID).nsFont(16).familyName, BrandFont.family)
    }

    func testGanttDatesFitNarrowAndLongTimelines() {
        for size in DeskTextSize.allCases {
            let label = CGFloat(size.rawValue) * 3.5
            for width: CGFloat in [0, 60, 320, 640, 1200] {
                for days in [29, 71, 200, 366, 2000] {
                    let ticks = GanttView.tickOffsets(days: days, width: width, labelWidth: label)
                    if width < label {
                        XCTAssertTrue(ticks.isEmpty)
                        continue
                    }
                    XCTAssertEqual(ticks.first, 0)
                    var end: CGFloat = 0
                    for tick in ticks {
                        let x = CGFloat(tick) * width / CGFloat(days)
                        XCTAssertGreaterThanOrEqual(x, end)
                        end = x + label
                        XCTAssertLessThanOrEqual(end, width)
                    }
                }
            }
        }
    }
}
