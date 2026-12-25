import Foundation

/// GitHub Project 필드에 쓰는 값. 기존 Status·날짜 mutation과 같은 입력을 만든다.
package enum ProjectFieldWrite: Equatable {
    case singleSelect(String)
    case date(String)
    case text(String)
    case number(Double)
    case iteration(String)

    package var graphQLValue: [String: Any] {
        switch self {
        case .singleSelect(let id): return ["singleSelectOptionId": id]
        case .date(let value): return ["date": value]
        case .text(let value): return ["text": value]
        case .number(let value): return ["number": value]
        case .iteration(let id): return ["iterationId": id]
        }
    }

    package var stored: String {
        switch self {
        case .singleSelect(let value), .date(let value), .text(let value), .iteration(let value):
            return value
        case .number(let value):
            return Self.numberString(value)
        }
    }

    package static func numberString(_ value: Double) -> String {
        if value.rounded() == value, value >= Double(Int.min), value <= Double(Int.max) {
            return String(Int(value))
        }
        return String(value)
    }

    package static func parse(field: PField, raw: String?) -> ProjectFieldWrite? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        switch field.dataType {
        case "SINGLE_SELECT":
            return field.options.contains(where: { $0.id == trimmed }) ? .singleSelect(trimmed) : nil
        case "DATE":
            guard let parsed = Fmt.day(trimmed), Fmt.dayString(parsed) == trimmed else { return nil }
            return .date(trimmed)
        case "TEXT":
            return trimmed.isEmpty ? nil : .text(raw)
        case "NUMBER":
            guard let number = Double(trimmed) else { return nil }
            return .number(number)
        case "ITERATION":
            return field.iterations.contains(where: { $0.id == trimmed }) ? .iteration(trimmed) : nil
        default:
            return nil
        }
    }
}

package enum ProjectFieldKind: String {
    case singleSelect = "SINGLE_SELECT"
    case date = "DATE"
    case text = "TEXT"
    case number = "NUMBER"
    case iteration = "ITERATION"

    package init?(field: PField) {
        self.init(rawValue: field.dataType)
    }

    package static let issueEditable: Set<String> = [
        "SINGLE_SELECT", "DATE", "TEXT", "NUMBER", "ITERATION"
    ]
}

package extension PItem {
    func storedValue(for field: PField) -> String? {
        switch field.dataType {
        case "DATE": return dates[field.id]
        case "SINGLE_SELECT": return single[field.id]
        case "TEXT": return texts[field.id]
        case "NUMBER": return numbers[field.id].map(ProjectFieldWrite.numberString)
        case "ITERATION": return iterationIDs[field.id]
        default: return nil
        }
    }

    func displayValue(for field: PField) -> String? {
        switch field.dataType {
        case "SINGLE_SELECT":
            guard let id = single[field.id] else { return nil }
            return field.options.first { $0.id == id }?.name ?? id
        case "ITERATION":
            if let id = iterationIDs[field.id] {
                return field.iterations.first { $0.id == id }?.name ?? id
            }
            return iters[field.id]?.start
        case "DATE":
            return dates[field.id]
        case "TEXT":
            return texts[field.id]
        case "NUMBER":
            return numbers[field.id].map(ProjectFieldWrite.numberString)
        default:
            return nil
        }
    }

    mutating func applyPending(field: PField, value: String?) {
        switch field.dataType {
        case "DATE":
            if let value { dates[field.id] = value } else { dates[field.id] = nil }
        case "SINGLE_SELECT":
            if let value { single[field.id] = value } else { single[field.id] = nil }
        case "TEXT":
            if let value { texts[field.id] = value } else { texts[field.id] = nil }
        case "NUMBER":
            if let value, let number = Double(value) { numbers[field.id] = number }
            else { numbers[field.id] = nil }
        case "ITERATION":
            if let value { iterationIDs[field.id] = value } else { iterationIDs[field.id] = nil }
        default:
            break
        }
    }
}
