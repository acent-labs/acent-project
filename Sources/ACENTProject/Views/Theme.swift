import ACENTProjectCore
import SwiftUI
import AppKit

enum Theme {
    static let acentGray = Color(hex: 0x292C2F)
    static let acentBlue = Color(hex: 0x9DADC0)
    static let acentLight = Color(hex: 0xF9FAFB)
    static let acentDark = Color(hex: 0x111314)
    static let acentAzure = Color(hex: 0x1A66E0)
    static let acentAzureHover = Color(hex: 0x1557C4)

    static let fg = dynamic(light: 0x292C2F, dark: 0xF9FAFB)
    static let fgMuted = dynamic(light: 0x5A6070, dark: 0xC8CDD5)
    static let fgSubtle = dynamic(light: 0xA0A6B0, dark: 0x8A93A0)
    static let fgOnAccent = Color.white

    static let bg = dynamic(light: 0xFFFFFF, dark: 0x111314)
    static let bgBrandTint = dynamic(light: 0xF9FAFB, dark: 0x111314)
    static let bgBlueTint = dynamic(light: 0xF0F3F7, dark: 0x2A2E33)
    static let bgGrayTint = dynamic(light: 0xF6F7F7, dark: 0x23272B)
    static let bgElevated = dynamic(light: 0xFFFFFF, dark: 0x1A1D20)
    static let border = dynamic(light: 0xC8CDD5, dark: 0x2B2F34)
    static let divider = dynamic(light: 0xECEFF3, dark: 0x2B2F34)
    static let navActive = dynamic(light: 0xFFFFFF, dark: 0x2B2F34)
    static let hoverFill = dynamic(light: 0x111314, dark: 0xFFFFFF, lightAlpha: 0.05, darkAlpha: 0.06)

    static let accent = acentBlue
    static let interactive = dynamic(light: 0x1A66E0, dark: 0x5C8DF6)
    static let interactiveFill = acentAzure
    static let interactiveFillHover = acentAzureHover
    static let focusRing = dynamic(light: 0x1A66E0, dark: 0x5C8DF6, lightAlpha: 0.25, darkAlpha: 0.35)

    static let primaryFill = dynamic(light: 0x292C2F, dark: 0xF9FAFB)
    static let primaryFillHover = dynamic(light: 0x111314, dark: 0xC8CDD5)
    static let onPrimary = dynamic(light: 0xFFFFFF, dark: 0x111314)

    static let danger = dynamic(light: 0xC24A3F, dark: 0xE07A70)
    static let dangerFill = dynamic(light: 0xC24A3F, dark: 0xC24A3F, lightAlpha: 0.10, darkAlpha: 0.22)
    static let warning = dynamic(light: 0x8C5A1F, dark: 0xCA8E3C)
    static let warningFill = dynamic(light: 0xCA8E3C, dark: 0xCA8E3C, lightAlpha: 0.12, darkAlpha: 0.20)
    static let info = dynamic(light: 0x4F6585, dark: 0x9DADC0)
    static let infoFill = bgBlueTint
    static let aiFill = dynamic(light: 0x9DADC0, dark: 0x9DADC0, lightAlpha: 0.18, darkAlpha: 0.22)
    static let tagAccentFill = dynamic(light: 0x9DADC0, dark: 0x9DADC0, lightAlpha: 0.16, darkAlpha: 0.20)
    static let success = dynamic(light: 0x1F7A33, dark: 0x5DB872)
    static let successFill = dynamic(light: 0x1F7A33, dark: 0x5DB872, lightAlpha: 0.10, darkAlpha: 0.18)

    static let canvas = bg
    static let surface = bgElevated
    static let hairline = border
    static let rule = divider

    static let followUp = acentBlue
    static let followUpText = info
    static let followUpFill = bgBlueTint

    static let wordmarkInk = dynamic(light: 0x292C2F, dark: 0xFFFFFF)

    static func dynamic(light: UInt32, dark: UInt32, lightAlpha: CGFloat = 1, darkAlpha: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
                ? NSColor(hex: dark, alpha: darkAlpha)
                : NSColor(hex: light, alpha: lightAlpha)
        })
    }
}

enum Space {
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 24
    static let xxxl: CGFloat = 32
    static let x4: CGFloat = 40
    static let x5: CGFloat = 48
    static let x6: CGFloat = 64
}

enum Radius {
    static let sm: CGFloat = 6
    static let md: CGFloat = 8
    static let lg: CGFloat = 12
}

struct ShadowToken {
    let y: CGFloat
    let blur: CGFloat
    let alpha: Double

    static let xs = ShadowToken(y: 1, blur: 2, alpha: 0.04)
    static let sm = ShadowToken(y: 8, blur: 24, alpha: 0.06)
    static let md = ShadowToken(y: 14, blur: 36, alpha: 0.08)
    static let lg = ShadowToken(y: 20, blur: 48, alpha: 0.10)
    static let xl = ShadowToken(y: 28, blur: 56, alpha: 0.12)
    static let xxl = ShadowToken(y: 36, blur: 72, alpha: 0.16)

    var radius: CGFloat { blur / 2 }
}

extension View {
    func acentShadow(_ token: ShadowToken) -> some View {
        shadow(color: Theme.acentDark.opacity(token.alpha), radius: token.radius, x: 0, y: token.y)
    }
}

enum Motion {
    static let fast = Animation.timingCurve(0.4, 0, 0.2, 1, duration: 0.15)
    static let normal = Animation.timingCurve(0.4, 0, 0.2, 1, duration: 0.2)
    static let slow = Animation.timingCurve(0.4, 0, 0.2, 1, duration: 0.3)
    static let press = Animation.timingCurve(0.4, 0, 0.2, 1, duration: 0.1)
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

struct FollowUpMark: View {
    var height: CGFloat? = nil
    var body: some View {
        Rectangle()
            .fill(Theme.followUp)
            .frame(width: 3, height: height)
            .accessibilityHidden(true)
    }
}

struct RuleLine: View {
    var body: some View {
        Rectangle().fill(Theme.divider).frame(height: 1).accessibilityHidden(true)
    }
}

struct BorderLine: View {
    var body: some View {
        Rectangle().fill(Theme.border).frame(height: 1).accessibilityHidden(true)
    }
}

struct BorderLineVertical: View {
    var body: some View {
        Rectangle().fill(Theme.border).frame(width: 1).accessibilityHidden(true)
    }
}
