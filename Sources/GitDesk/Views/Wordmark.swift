import SwiftUI

/// "ACENT Project" 워드마크.
///
/// 규칙(2026-12-16): 브랜드는 대문자, 제품은 소문자, 시각적 비중은 브랜드에.
/// ACENT는 공식 워드마크 경로 그대로, 제품명은 Pretendard 400을 ACENT보다 낮은 높이로 Acent Blue #9DADC0에 둔다.
/// 크기는 ACENT 글자 높이(`capHeight`)로 정한다. 제품명 내림 획(j)은 그 아래로 내려간다.
struct ACENTProjectWordmark: View {
    /// ACENT 글자 높이(pt)
    var capHeight: CGFloat

    static func size(capHeight: CGFloat) -> CGSize {
        let scale = capHeight / WordmarkGlyphs.acentHeight
        return CGSize(width: WordmarkGlyphs.size.width * scale, height: WordmarkGlyphs.size.height * scale)
    }

    var body: some View {
        let size = Self.size(capHeight: capHeight)
        ZStack {
            WordmarkShape(base: WordmarkShape.acent).fill(Theme.wordmarkInk)
            WordmarkShape(base: WordmarkShape.product).fill(Theme.acentBlue)
        }
        .frame(width: size.width, height: size.height)
        .accessibilityElement()
        .accessibilityLabel(AppIdentity.name)
        .accessibilityAddTraits(.isImage)
    }
}

/// 워드마크 한 부분. 경로 좌표는 `WordmarkGlyphs.size` 기준이며 주어진 영역에 비율을 지켜 맞춘다.
struct WordmarkShape: Shape {
    static let acent = WordmarkShape.path(WordmarkGlyphs.acent)
    static let product = WordmarkShape.path(WordmarkGlyphs.product)

    let base: Path

    func path(in rect: CGRect) -> Path {
        let size = WordmarkGlyphs.size
        let scale = min(rect.width / size.width, rect.height / size.height)
        let x = rect.minX + (rect.width - size.width * scale) / 2
        let y = rect.minY + (rect.height - size.height * scale) / 2
        return base.applying(CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: x, ty: y))
    }

    /// 생성 스크립트가 쓰는 형식만 읽는다: 절대 좌표 `M x y`, `L x y`, `C x1 y1 x2 y2 x y`, `Z`
    static func path(_ data: String) -> Path {
        var path = Path()
        var command = ""
        var values: [CGFloat] = []

        func emit() {
            let points = stride(from: 0, to: values.count - 1, by: 2).map { CGPoint(x: values[$0], y: values[$0 + 1]) }
            switch (command, points.count) {
            case ("M", 1): path.move(to: points[0])
            case ("L", 1): path.addLine(to: points[0])
            case ("C", 3): path.addCurve(to: points[2], control1: points[0], control2: points[1])
            case ("Z", 0): path.closeSubpath()
            default: assertionFailure("워드마크 경로 형식 오류: \(command) \(values)")
            }
            values.removeAll(keepingCapacity: true)
        }

        for token in data.split(whereSeparator: \.isWhitespace) {
            if let value = Double(token) {
                values.append(CGFloat(value))
            } else {
                if !command.isEmpty { emit() }
                command = String(token)
            }
        }
        if !command.isEmpty { emit() }
        return path
    }
}
