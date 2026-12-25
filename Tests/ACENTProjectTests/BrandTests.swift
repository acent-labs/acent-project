import AppKit
import SwiftUI
import XCTest
@testable import ACENTProject
@testable import ACENTProjectCore

final class BrandTests: XCTestCase {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    func testWordmarkFollowsProductLineup() {
        let acent = WordmarkShape.acent.cgPath.boundingBoxOfPath
        let product = WordmarkShape.product.cgPath.boundingBoxOfPath
        let size = WordmarkGlyphs.size
        XCTAssertFalse(acent.isEmpty)
        XCTAssertFalse(product.isEmpty)
        XCTAssertEqual(acent.height, WordmarkGlyphs.acentHeight, accuracy: 0.1)
        XCTAssertEqual(product.minY, acent.minY, accuracy: 0.05)
        XCTAssertEqual(product.maxY, acent.maxY, accuracy: 0.05)
        XCTAssertEqual(product.minX - acent.maxX, 47.69, accuracy: 0.05)
        XCTAssertGreaterThan(product.width, acent.width)
        XCTAssertEqual(acent.minX, 0, accuracy: 0.5)
        XCTAssertEqual(acent.minY, 0, accuracy: 0.5)
        XCTAssertEqual(product.maxX, size.width, accuracy: 0.5)
        XCTAssertEqual(size.height, WordmarkGlyphs.acentHeight, accuracy: 0.05)
    }

    func testWordmarkSizeFollowsACENTCapHeight() {
        let size = ACENTProjectWordmark.size(capHeight: 10)
        XCTAssertEqual(size.height, 10, accuracy: 0.01)
        XCTAssertEqual(size.width / size.height, WordmarkGlyphs.size.width / WordmarkGlyphs.size.height, accuracy: 0.01)
        let rect = CGRect(origin: .zero, size: size)
        let acent = WordmarkShape(base: WordmarkShape.acent).path(in: rect).cgPath.boundingBoxOfPath
        XCTAssertEqual(acent.height, 10, accuracy: 0.05)
    }

    func testSidebarLogoFitsNarrowestSidebarAtEveryTextSize() {
        let available = Sidebar.minWidth - Sidebar.logoInset * 2
        for textSize in DeskTextSize.allCases {
            let size = ACENTProjectWordmark.size(capHeight: Sidebar.logoCapHeight(CGFloat(textSize.rawValue)))
            XCTAssertLessThanOrEqual(size.width, available, "\(textSize)")
            XCTAssertLessThan(size.height, CGFloat(textSize.rawValue), "\(textSize)")
        }
        let standard = ACENTProjectWordmark.size(capHeight: Sidebar.logoCapHeight(CGFloat(DeskTextSize.standard.rawValue)))
        XCTAssertEqual(standard.height, 10, accuracy: 0.01)
    }

    func testSidebarIconsExistAndShareOutlineStyle() {
        for icon in SidebarIcon.allCases {
            XCTAssertNotNil(NSImage(systemSymbolName: icon.rawValue, accessibilityDescription: nil), icon.rawValue)
            // 채움형(.fill)과 섞지 않는다. 이슈 아이콘의 가운데 점은 GitHub 이슈 표시와 같은 모양이다.
            XCTAssertFalse(icon.rawValue.hasSuffix(".fill"), icon.rawValue)
        }
        XCTAssertEqual(Set(SidebarIcon.allCases.map(\.rawValue)).count, SidebarIcon.allCases.count)
    }

    func testWordmarkFitsGivenHeightAndKeepsRatio() {
        let rect = CGRect(x: 0, y: 0, width: 400, height: 13)
        let acent = WordmarkShape(base: WordmarkShape.acent).path(in: rect).cgPath.boundingBoxOfPath
        let product = WordmarkShape(base: WordmarkShape.product).path(in: rect).cgPath.boundingBoxOfPath
        let whole = acent.union(product)
        XCTAssertTrue(rect.insetBy(dx: -0.5, dy: -0.5).contains(whole))
        XCTAssertEqual(whole.height, 13, accuracy: 0.2)
        XCTAssertEqual(whole.width / whole.height, WordmarkGlyphs.size.width / WordmarkGlyphs.size.height, accuracy: 0.3)
    }

    func testAppIconSetHasEverySizeIconutilNeeds() throws {
        let set = root.appendingPathComponent("Resources/AppIcon.iconset")
        for base in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let name = "icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"
                let data = try Data(contentsOf: set.appendingPathComponent(name))
                let image = try XCTUnwrap(NSBitmapImageRep(data: data), name)
                XCTAssertEqual(image.pixelsWide, base * scale, name)
                XCTAssertEqual(image.pixelsHigh, base * scale, name)
                XCTAssertTrue(image.hasAlpha, name)
            }
        }
        let files = try FileManager.default.contentsOfDirectory(atPath: set.path).filter { $0.hasSuffix(".png") }
        XCTAssertEqual(files.count, 10)
    }

    func testAppIconCornersStayTransparentAndPlateIsWhite() throws {
        let data = try Data(contentsOf: root.appendingPathComponent("Resources/AppIcon.iconset/icon_512x512@2x.png"))
        let image = try XCTUnwrap(NSBitmapImageRep(data: data))
        // macOS 14~15 격자: 1024 캔버스의 모서리는 비우고, 824 본체 안쪽은 흰 면이다.
        XCTAssertEqual(image.colorAt(x: 4, y: 4)?.alphaComponent ?? 1, 0, accuracy: 0.01)
        let plate = try XCTUnwrap(image.colorAt(x: 140, y: 512)?.usingColorSpace(.sRGB))
        XCTAssertEqual(plate.alphaComponent, 1, accuracy: 0.01)
        XCTAssertEqual(plate.redComponent, 1, accuracy: 0.01)
        XCTAssertEqual(plate.greenComponent, 1, accuracy: 0.01)
        XCTAssertEqual(plate.blueComponent, 1, accuracy: 0.01)
    }
}
