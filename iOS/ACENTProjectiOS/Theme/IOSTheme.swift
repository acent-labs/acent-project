import ACENTProjectCore
import SwiftUI
import UIKit

enum IOSTheme {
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
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(hex: dark, alpha: darkAlpha)
                : UIColor(hex: light, alpha: lightAlpha)
        })
    }
}

enum IOSFont {
    static func ui(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .custom("Apple SD Gothic Neo", size: size).weight(weight)
    }

    static let body = ui(16)
    static let callout = ui(15)
    static let caption = ui(13)
    static let headline = ui(17, weight: .semibold)
    static let title = ui(22, weight: .semibold)
    static let largeTitle = ui(28, weight: .bold)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}

extension View {
    func iosCanvasBackground(_ color: Color = IOSTheme.bgBrandTint) -> some View {
        background(color.ignoresSafeArea())
    }

    func iosThemedScrollBackground(_ color: Color = IOSTheme.bgBrandTint) -> some View {
        scrollContentBackground(.hidden)
            .background(color)
            .listRowBackground(IOSTheme.bgElevated)
    }

    func iosThemedNavigationBar() -> some View {
        toolbarBackground(IOSTheme.bg, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }
}

func iosCIColor(_ state: String?) -> Color {
    switch state?.uppercased() {
    case "SUCCESS": return IOSTheme.success
    case "FAILURE", "ERROR", "TIMED_OUT", "STARTUP_FAILURE", "ACTION_REQUIRED": return IOSTheme.danger
    case "CANCELLED", "SKIPPED", "NEUTRAL", "STALE": return IOSTheme.fgMuted
    case nil, "": return .clear
    default: return IOSTheme.warning
    }
}

func iosCILabel(_ state: String?) -> String {
    switch state?.uppercased() {
    case "SUCCESS": return L10n.t("CI 통과")
    case "FAILURE", "TIMED_OUT", "STARTUP_FAILURE": return L10n.t("CI 실패")
    case "ERROR": return L10n.t("CI 오류")
    case "CANCELLED": return L10n.t("취소됨")
    case "SKIPPED": return L10n.t("건너뜀")
    case "PENDING", "EXPECTED", "IN_PROGRESS", "QUEUED", "WAITING", "REQUESTED": return L10n.t("CI 진행 중")
    case nil, "": return ""
    default: return state ?? ""
    }
}
