// 사용: swift scripts/make-icon.swift <출력.iconset 폴더>
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let k = s / 256
    NSColor(calibratedRed: 0.08, green: 0.08, blue: 0.075, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 12 * k, y: 12 * k, width: 232 * k, height: 232 * k), xRadius: 52 * k, yRadius: 52 * k).fill()
    // 세 개의 보드 열 (위에서 아래로; AppKit 좌표는 아래가 0)
    let cols: [(CGFloat, [CGFloat])] = [(46, [50, 38, 30]), (104, [58, 32]), (162, [38, 50, 26])]
    NSColor.white.setFill()
    for (x, hs) in cols {
        var top: CGFloat = 204
        for h in hs {
            NSBezierPath(roundedRect: NSRect(x: x * k, y: (top - h) * k, width: 48 * k, height: h * k), xRadius: 8 * k, yRadius: 8 * k).fill()
            top -= h + 10
        }
    }
    NSColor(calibratedRed: 1, green: 0.9, blue: 0, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 104 * k, y: 52 * k, width: 48 * k, height: 50 * k), xRadius: 8 * k, yRadius: 8 * k).fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for base in [16, 32, 128, 256, 512] {
    try! draw(base).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base).png"))
    try! draw(base * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base)@2x.png"))
}
print(out)
