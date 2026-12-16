import SwiftUI
import CoreText
import XCTest
@testable import ACENTProject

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
        XCTAssertFalse(DeskFonts.choices.dropFirst().contains { NSFont(name: $0.id, size: 12)?.familyName == BrandFont.family })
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
