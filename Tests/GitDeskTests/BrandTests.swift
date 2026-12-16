import AppKit
import SwiftUI
import XCTest
@testable import ACENTProject

final class BrandTests: XCTestCase {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    func testWordmarkKeepsACENTOSRule() {
        let acent = WordmarkShape.acent.cgPath.boundingBoxOfPath
        let product = WordmarkShape.product.cgPath.boundingBoxOfPath
        let size = WordmarkGlyphs.size
        XCTAssertFalse(acent.isEmpty)
        XCTAssertFalse(product.isEmpty)
        // 제품명 캡 높이는 ACENT 높이와 같다.
        XCTAssertEqual(acent.height, product.height, accuracy: 0.1)
        XCTAssertEqual(acent.minY, product.minY, accuracy: 0.1)
        // ACENT 뒤에 한 칸을 띄운다 (Conthrax 공백 폭, ACENT 높이의 약 75%).
        XCTAssertEqual((product.minX - acent.maxX) / acent.height, 0.75, accuracy: 0.1)
        // 생성 크기는 윤곽에 딱 맞는다 (여백 없음).
        XCTAssertEqual(acent.minX, 0, accuracy: 0.5)
        XCTAssertEqual(product.maxX, size.width, accuracy: 0.5)
        XCTAssertEqual(max(acent.maxY, product.maxY), size.height, accuracy: 0.5)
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
