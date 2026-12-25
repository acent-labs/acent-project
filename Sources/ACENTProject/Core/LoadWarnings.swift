import Foundation

/// GitHub 조회에서 나온 경고 중, 지금 보는 숫자가 틀릴 수 있는 경고와
/// 참고용 경고(조직의 OAuth 앱 접근 제한 등)를 나눈다.
/// 참고용 경고는 화면 모서리의 표시에서만 보여 주고, 같은 조직의 오류는 한 줄로 묶는다.
/// '조직 무시'는 경고를 숨기는 것뿐이며 조회 자체는 계속한다.
package struct LoadWarning: Identifiable, Equatable, Sendable {
    package init(id: String, kind: Kind, organization: String?, title: String, detail: String) {
        self.id = id
        self.kind = kind
        self.organization = organization
        self.title = title
        self.detail = detail
    }

    package enum Kind: Equatable, Sendable { case accessRestriction }

    package let id: String
    package let kind: Kind
    package let organization: String?
    package let title: String
    package let detail: String

    package var copyText: String { detail.isEmpty ? title : "\(title)\n\n\(detail)" }

    package func approvalURL(clientID: String?) -> URL? {
        guard let clientID, !clientID.isEmpty else { return nil }
        return URL(string: "https://github.com/settings/connections/applications/\(clientID)")
    }

    package static func isAccessRestriction(_ message: String) -> Bool {
        message.contains("OAuth App access restrictions")
    }

    package static func make(from messages: [String], ignoredOrganizations: Set<String>) -> [LoadWarning] {
        let ignored = Set(ignoredOrganizations.map { $0.lowercased() })
        var seen = Set<String>()
        var result: [LoadWarning] = []
        for message in messages where isAccessRestriction(message) {
            let organization = organization(in: message)
            if let organization, ignored.contains(organization.lowercased()) { continue }
            let key = organization?.lowercased() ?? message
            guard seen.insert(key).inserted else { continue }
            let title = organization.map { L10n.orgBlocked($0) }
                ?? L10n.t("일부 조직이 ACENT Project 앱 접근을 막아 두었습니다")
            result.append(LoadWarning(id: key, kind: .accessRestriction, organization: organization, title: title, detail: message))
        }
        return result
    }

    package static func organization(in message: String) -> String? {
        let parts = message.components(separatedBy: "`")
        if parts.count >= 3, parts.count % 2 == 1 {
            for candidate in parts.dropFirst().enumerated().filter({ $0.offset % 2 == 0 }) {
                let name = candidate.element.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty, message.contains("organization") { return name }
            }
        }
        for separator in [" · ", " 조직 "] {
            if let head = message.split(separator: separator, maxSplits: 1).first {
                let name = String(head).trimmingCharacters(in: .whitespaces)
                if !name.isEmpty, !name.contains(" ") { return name }
            }
        }
        if let range = message.range(of: "the ") {
            let tail = String(message[range.upperBound...])
            if let end = tail.range(of: " organization") {
                let name = String(tail[..<end.lowerBound]).trimmingCharacters(in: .whitespaces)
                if !name.isEmpty, !name.contains(" ") { return name }
            }
        }
        return nil
    }
}