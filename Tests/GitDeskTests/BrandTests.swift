import AppKit
import SwiftUI
import XCTest
@testable import ACENTProject

final class BrandTests: XCTestCase {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    func testWordmarkPutsWeightOnBrand() {
        let acent = WordmarkShape.acent.cgPath.boundingBoxOfPath
        let product = WordmarkShape.product.cgPath.boundingBoxOfPath
        let size = WordmarkGlyphs.size
        XCTAssertFalse(acent.isEmpty)
        XCTAssertFalse(product.isEmpty)
        XCTAssertEqual(acent.height, WordmarkGlyphs.acentHeight, accuracy: 0.1)
        // 브랜드가 크다: 제품명은 ACENT 윗선보다 낮게 시작한다 (대문자 높이 0.83, j 점 포함해도 ACENT보다 낮다).
        XCTAssertGreaterThan(product.minY - acent.minY, acent.height * 0.08)
        // 기준선은 ACENT 아랫선, 내림 획(j)만 그 아래로 내려간다.
        XCTAssertGreaterThan(product.maxY, acent.maxY)
        XCTAssertLessThan(product.maxY - acent.maxY, acent.height * 0.35)
        // ACENT 뒤 간격은 ACENT 높이의 0.45.
        XCTAssertEqual((product.minX - acent.maxX) / acent.height, 0.45, accuracy: 0.03)
        // 생성 크기는 윤곽에 딱 맞는다 (여백 없음).
        XCTAssertEqual(acent.minX, 0, accuracy: 0.5)
        XCTAssertEqual(acent.minY, 0, accuracy: 0.5)
        XCTAssertEqual(product.maxX, size.width, accuracy: 0.5)
        XCTAssertEqual(product.maxY, size.height, accuracy: 0.5)
    }

    func testWordmarkSizeFollowsACENTCapHeight() {
        let size = ACENTProjectWordmark.size(capHeight: 10)
        XCTAssertEqual(size.height, WordmarkGlyphs.size.height * 10 / WordmarkGlyphs.acentHeight, accuracy: 0.01)
        XCTAssertEqual(size.width / size.height, WordmarkGlyphs.size.width / WordmarkGlyphs.size.height, accuracy: 0.01)
        // 사이드바(본문 16pt): 로고 너비가 이전 197pt에서 크게 줄어든다.
        XCTAssertLessThan(size.width, 120)
        let rect = CGRect(origin: .zero, size: size)
        let acent = WordmarkShape(base: WordmarkShape.acent).path(in: rect).cgPath.boundingBoxOfPath
        XCTAssertEqual(acent.height, 10, accuracy: 0.05)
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
