import CoreGraphics
import Foundation

/// 간트 막대 드래그 종류. 가운데는 기간 유지 이동, 양 끝은 시작·종료만 바꾼다.
package enum GanttDragKind: Equatable {
    case move
    case resizeStart
    case resizeEnd
}

/// 날짜 필드에 쓸 값. 같은 필드면 한 번만 쓴다.
package struct GanttDateWrite: Equatable {
    package init(fieldID: String, value: String) {
        self.fieldID = fieldID
        self.value = value
    }

    package let fieldID: String
    package let value: String
}

/// 드래그를 막는 이유. 도움말에 그대로 보여 준다.
package enum GanttDragBlock: Equatable {
    case iteration
    case noPermission
    case partial
    case hidden
    case saving

    package var help: String {
        switch self {
        case .iteration: return L10n.t("반복 주기 기준에서는 막대를 끌어 날짜를 바꿀 수 없습니다.")
        case .noPermission: return L10n.t("프로젝트 쓰기 권한이 없어 날짜를 바꿀 수 없습니다.")
        case .partial: return L10n.t("부분 조회 중에는 날짜를 바꿀 수 없습니다.")
        case .hidden: return L10n.t("숨김 항목의 날짜는 바꿀 수 없습니다.")
        case .saving: return L10n.t("날짜를 저장하는 중입니다.")
        }
    }
}

/// 간트 드래그의 날짜 계산, 하루 맞춤, 시작·종료 순서 제한.
package enum GanttDrag {
    /// 시작과 종료가 서로 다른 날짜 필드일 때만 양 끝 끌기를 허용한다.
    package static func canResize(_ cfg: SpanConfig) -> Bool {
        if case let .dates(start, end) = cfg, let start, let end, start.id != end.id { return true }
        return false
    }

    package static func usesDates(_ cfg: SpanConfig) -> Bool {
        if case .dates = cfg { return true }
        return false
    }

    /// 끄는 픽셀 거리를 하루 단위 날짜 수로 바꾼다.
    package static func dayDelta(translation: CGFloat, width: CGFloat, totalDays: Double) -> Int {
        guard width > 0, totalDays > 0 else { return 0 }
        return Int((Double(translation) * totalDays / Double(width)).rounded())
    }

    /// 타임라인 위 x 좌표가 가리키는 날짜 칸. 차트 범위 안으로 자른다.
    package static func dayIndex(at x: CGFloat, width: CGFloat, totalDays: Double) -> Int {
        let days = max(Int(totalDays.rounded(.towardZero)), 1)
        guard width > 0 else { return 0 }
        let raw = Int(floor(Double(x) / Double(width) * Double(days)))
        return min(max(raw, 0), days - 1)
    }

    package static func date(at x: CGFloat, lo: Date, width: CGFloat, totalDays: Double) -> Date {
        Day.add(lo, dayIndex(at: x, width: width, totalDays: totalDays))
    }

    /// 막대 가운데 이동. 기간(일수)을 유지한 채 시작·종료를 같은 날 수만큼 옮긴다.
    package static func moved(_ span: Span, by days: Int) -> Span {
        Span(start: Day.add(span.start, days), end: Day.add(span.end, days))
    }

    /// 왼쪽 끝: 시작일만 바꾸고, 시작이 종료보다 뒤로 가지 않게 막는다.
    package static func resizedStart(_ span: Span, by days: Int) -> Span {
        let start = Day.add(span.start, days)
        return Span(start: min(start, span.end), end: span.end)
    }

    /// 오른쪽 끝: 종료일만 바꾸고, 종료가 시작보다 앞으로 가지 않게 막는다.
    package static func resizedEnd(_ span: Span, by days: Int) -> Span {
        let end = Day.add(span.end, days)
        return Span(start: span.start, end: max(end, span.start))
    }

    package static func preview(_ span: Span, kind: GanttDragKind, days: Int, canResize: Bool) -> Span {
        switch kind {
        case .move: return moved(span, by: days)
        case .resizeStart: return canResize ? resizedStart(span, by: days) : span
        case .resizeEnd: return canResize ? resizedEnd(span, by: days) : span
        }
    }

    /// 날짜 없는 항목을 놓은 날. 시작·종료가 따로 있으면 둘 다 그 날로 둔다.
    package static func dropped(on date: Date) -> Span {
        let day = Calendar.current.startOfDay(for: date)
        return Span(start: day, end: day)
    }

    /// 바뀐 기간을 날짜 필드 쓰기로 바꾼다. 값이 그대로면 빈 배열.
    package static func writes(config: SpanConfig, item: PItem, span: Span) -> [GanttDateWrite] {
        guard case let .dates(startField, endField) = config else { return [] }
        let startValue = Fmt.dayString(span.start)
        let endValue = Fmt.dayString(span.end)
        var out: [GanttDateWrite] = []
        if let startField, item.dates[startField.id] != startValue {
            out.append(GanttDateWrite(fieldID: startField.id, value: startValue))
        }
        if let endField, endField.id != startField?.id, item.dates[endField.id] != endValue {
            out.append(GanttDateWrite(fieldID: endField.id, value: endValue))
        } else if startField == nil, let endField, item.dates[endField.id] != endValue {
            out.append(GanttDateWrite(fieldID: endField.id, value: endValue))
        }
        return out
    }

    /// 막대에서 누른 x가 왼쪽 끝·오른쪽 끝·가운데 중 어디인지.
    package static func kind(at x: CGFloat, barStart: CGFloat, barEnd: CGFloat, handle: CGFloat, canResize: Bool) -> GanttDragKind {
        guard canResize else { return .move }
        let width = max(barEnd - barStart, 0)
        let grip = min(handle, max(width / 3, 4))
        if x <= barStart + grip { return .resizeStart }
        if x >= barEnd - grip { return .resizeEnd }
        return .move
    }

    package static func block(config: SpanConfig, item: PItem, canEdit: Bool, partial: Bool, saving: Bool) -> GanttDragBlock? {
        if case .iteration = config { return .iteration }
        if item.work.kind == .hidden { return .hidden }
        if partial { return .partial }
        if !canEdit { return .noPermission }
        if saving { return .saving }
        return nil
    }
}
