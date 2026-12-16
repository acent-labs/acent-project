import SwiftUI
import AppKit

/// ACENT Project 화면 색.
///
/// 근거는 ACENT 디자인 시스템 토큰(acent-labs/design-system `tokens.json`)이다.
/// 라이트는 `semantic.light`, 다크는 `semantic.inverse` 값을 쓰고 시스템 외형 설정을 따른다.
/// 원칙: 콘텐츠가 가장 밝고, 구분선은 낮은 대비로, 포인트 색(Acent Blue)은 follow up 대상에만 쓴다.
/// CI 통과·실패, 충돌 같은 상태 표시는 `Palette`의 상태색을 그대로 쓴다.
enum Theme {
    // MARK: 브랜드 (tokens.json color.acent)

    /// Acent Gray #292C2F
    static let acentGray = Color(hex: 0x292C2F)
    /// Acent Blue #9DADC0: 아이콘 뒤 카드, 워드마크 PROJECT, follow up 표시
    static let acentBlue = Color(hex: 0x9DADC0)

    // MARK: 바탕

    /// 콘텐츠 바탕. 라이트 #F9FAFB(brand tint), 다크 #111314(inverse page)
    static let canvas = dynamic(light: 0xF9FAFB, dark: 0x111314)
    /// 패널·카드. 라이트 #FFFFFF(elevated), 다크 #1A1D20(inverse elevated)
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x1A1D20)
    /// 패널 테두리. 라이트는 Acent Gray 9%(공식 #C8CDD5보다 낮은 대비), 다크는 #2B2F34(inverse border)
    static let hairline = dynamic(light: 0x292C2F, dark: 0x2B2F34, lightAlpha: 0.09)
    /// 목록 행 사이 선. 테두리보다 한 단계 옅게
    static let rule = dynamic(light: 0x292C2F, dark: 0xFFFFFF, lightAlpha: 0.06, darkAlpha: 0.06)

    // MARK: follow up 포인트 색 (하나만)

    /// 표시선·윤곽. 두 외형 모두 Acent Blue
    static let followUp = acentBlue
    /// 숫자·글자. 라이트 바탕에서 Acent Blue는 대비가 2.3:1이라 같은 색조를 어둡게 쓴다(7:1).
    static let followUpText = dynamic(light: 0x465A72, dark: 0x9DADC0)
    /// 면. 라이트 #F0F3F7(blue tint), 다크는 Acent Blue 12%를 #1A1D20 위에 얹은 값
    static let followUpFill = dynamic(light: 0xF0F3F7, dark: 0x2A2E33)

    // MARK: 워드마크

    /// ACENT 글자. 공식 변형만 쓴다: 밝은 바탕 Dark #292C2F, 어두운 바탕 White #FFFFFF
    static let wordmarkInk = dynamic(light: 0x292C2F, dark: 0xFFFFFF)

    static func dynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(hex: dark, alpha: darkAlpha)
                : NSColor(hex: light, alpha: lightAlpha)
        })
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(nsColor: NSColor(hex: hex))
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: alpha)
    }
}

/// follow up 대상 표시: 왼쪽 2pt 세로선 (배지처럼 보이는 점은 쓰지 않는다)
struct FollowUpMark: View {
    var height: CGFloat? = nil
    var body: some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(Theme.followUp)
            .frame(width: 2, height: height)
            .accessibilityHidden(true)
    }
}

/// 목록 행 구분선 (Divider보다 낮은 대비)
struct RuleLine: View {
    var body: some View {
        Rectangle().fill(Theme.rule).frame(height: 1).accessibilityHidden(true)
    }
}
