import Foundation

/// 보드 카드 상단에 보여 줄 이슈·PR 식별 정보 (#128).
package struct BoardCardIdentity: Equatable {
    package var kind: WorkKind
    package var numberLabel: String
    package var repoName: String
    package var draftLabel: String?

    package init(_ work: Work) {
        kind = work.kind
        if work.kind == .hidden {
            numberLabel = ""
            repoName = ""
            draftLabel = nil
        } else {
            numberLabel = work.numberLabel
            repoName = work.repoShortName
            draftLabel = work.kind == .draft && work.numberLabel.isEmpty ? WorkKind.draft.label : nil
        }
    }

    package var showsNumber: Bool { !numberLabel.isEmpty }

    package var accessibilityLabel: String {
        var parts = [kind.label]
        if showsNumber { parts.append(numberLabel) }
        if !repoName.isEmpty { parts.append(repoName) }
        return parts.joined(separator: " ")
    }
}
