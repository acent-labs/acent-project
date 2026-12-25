import ACENTProjectCore
import SwiftUI
import UIKit

enum IOSTheme {
    static let acentGray = Color(hex: 0x292C2F)
    static let acentBlue = Color(hex: 0x9DADC0)
    static let acentAzure = Color(hex: 0x1A66E0)

    static let fg = dynamic(light: 0x292C2F, dark: 0xF9FAFB)
    static let fgMuted = dynamic(light: 0x5A6070, dark: 0xC8CDD5)
    static let fgSubtle = dynamic(light: 0xA0A6B0, dark: 0x8A93A0)
    static let bg = dynamic(light: 0xFFFFFF, dark: 0x111314)
    static let bgBlueTint = dynamic(light: 0xF0F3F7, dark: 0x2A2E33)
    static let bgGrayTint = dynamic(light: 0xF6F7F7, dark: 0x23272B)
    static let bgElevated = dynamic(light: 0xFFFFFF, dark: 0x1A1D20)
    static let border = dynamic(light: 0xC8CDD5, dark: 0x2B2F34)
    static let divider = dynamic(light: 0xECEFF3, dark: 0x2B2F34)
    static let interactive = dynamic(light: 0x1A66E0, dark: 0x5C8DF6)
    static let danger = dynamic(light: 0xC24A3F, dark: 0xE07A70)
    static let warning = dynamic(light: 0x8C5A1F, dark: 0xCA8E3C)
    static let success = dynamic(light: 0x1F7A33, dark: 0x5DB872)

    static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light)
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
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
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
