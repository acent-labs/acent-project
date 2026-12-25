import Foundation

package enum Fmt {
    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    private static let isoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    private static func mdFormatter() -> DateFormatter {
        let f = DateFormatter()
        f.locale = L10n.language.locale
        f.dateFormat = "M/d"
        return f
    }

    private static func relFormatter() -> RelativeDateTimeFormatter {
        let f = RelativeDateTimeFormatter()
        f.locale = L10n.language.locale
        f.unitsStyle = .short
        return f
    }

    /// GitHub 타임스탬프 (2024-01-01T00:00:00Z)
    package static func date(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        return iso.date(from: s) ?? isoFrac.date(from: s)
    }

    /// 프로젝트 날짜 필드 (2024-01-01) → 그날 0시 (현지)
    package static func day(_ s: String?) -> Date? {
        guard let s else { return nil }
        return dayFormatter.date(from: String(s.prefix(10)))
    }

    package static func dayString(_ d: Date) -> String { dayFormatter.string(from: d) }
    package static func md(_ d: Date) -> String { mdFormatter().string(from: d) }

    package static func rel(_ d: Date?) -> String {
        guard let d else { return "" }
        if abs(d.timeIntervalSinceNow) < 60 { return L10n.t("방금") }
        return relFormatter().localizedString(for: d, relativeTo: Date())
    }
}

package enum Day {
    package static var today: Date { Calendar.current.startOfDay(for: Date()) }

    package static func add(_ d: Date, _ n: Int) -> Date {
        Calendar.current.date(byAdding: .day, value: n, to: d) ?? d
    }

    package static func between(_ a: Date, _ b: Date) -> Int {
        Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: a), to: Calendar.current.startOfDay(for: b)).day ?? 0
    }
}
