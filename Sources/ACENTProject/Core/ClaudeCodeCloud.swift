import Foundation

/// Claude Code 클라우드 새 세션을 여는 링크. 토큰이나 API 키는 쓰지 않는다.
package enum ClaudeCodeCloud {
    /// Safari·앱 전환에서도 열리도록 전체 URL 길이를 제한한다.
    package static let maxURLLength = 8000

    package enum Surface: Sendable {
        /// macOS 브라우저의 claude.ai/code
        case web
        /// iPhone·iPad. 앱이 있으면 Claude 앱, 없으면 브라우저.
        case mobile
    }

    package static var currentSurface: Surface {
        #if os(iOS)
        .mobile
        #else
        .web
        #endif
    }

    /// 공식 문서의 쿼리 값 인코딩. 공백은 `%20`이고 `+`를 쓰지 않는다.
    package static func encodeQueryValue(_ value: String) -> String {
        var allowed = CharacterSet()
        allowed.insert(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
    }

    package static func sessionURL(for issue: DeskIssue, surface: Surface = currentSurface) -> URL? {
        sessionURL(
            repository: issue.repo,
            number: issue.number,
            title: issue.title,
            body: issue.body ?? "",
            issueURL: issue.url,
            surface: surface
        )
    }

    package static func sessionURL(
        repository: String,
        number: Int,
        title: String,
        body: String,
        issueURL: URL,
        surface: Surface
    ) -> URL? {
        let repo = repository.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !repo.isEmpty, number > 0 else { return nil }

        let full = prompt(repository: repo, number: number, title: title, body: body, issueURL: issueURL, truncated: false)
        if let url = makeURL(prompt: full, repository: repo, surface: surface),
           url.absoluteString.count <= maxURLLength {
            return url
        }

        let characters = Array(body)
        var low = 0
        var high = characters.count
        var best: URL?
        while low <= high {
            let mid = (low + high) / 2
            let prefix = String(characters.prefix(mid))
            let text = prompt(
                repository: repo,
                number: number,
                title: title,
                body: prefix,
                issueURL: issueURL,
                truncated: mid < characters.count
            )
            guard let url = makeURL(prompt: text, repository: repo, surface: surface) else { return nil }
            if url.absoluteString.count <= maxURLLength {
                best = url
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        if let best { return best }

        let fallback = prompt(repository: repo, number: number, title: title, body: "", issueURL: issueURL, truncated: !body.isEmpty)
        return makeURL(prompt: fallback, repository: repo, surface: surface)
    }

    package static func prompt(
        repository: String,
        number: Int,
        title: String,
        body: String,
        issueURL: URL,
        truncated: Bool
    ) -> String {
        let reference = "\(repository)#\(number)"
        var lines = [
            L10n.pick(
                "GitHub 이슈 \(reference) 을 구현해 주세요.",
                "Implement GitHub issue \(reference)."
            ),
            L10n.pick("제목: \(title)", "Title: \(title)")
        ]
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            lines.append(L10n.pick("본문:", "Body:"))
            lines.append(trimmed)
        }
        if truncated {
            lines.append(L10n.pick(
                "본문이 길어 일부만 넣었습니다. 나머지는 이슈에서 확인하세요.",
                "The issue body was shortened. Read the rest on the issue."
            ))
        }
        lines.append(L10n.pick(
            "구현한 뒤 Pull Request를 열어 주세요. PR 본문에 Closes \(reference) 을 넣고 병합하지 마세요.",
            "Then open a pull request that references this issue with Closes \(reference). Do not merge."
        ))
        lines.append(L10n.pick("이슈: \(issueURL.absoluteString)", "Issue: \(issueURL.absoluteString)"))
        return lines.joined(separator: "\n")
    }

    package static func makeURL(prompt: String, repository: String, surface: Surface) -> URL? {
        let encodedPrompt = encodeQueryValue(prompt)
        let encodedRepo = encodeQueryValue(repository)
        let raw: String
        switch surface {
        case .web:
            raw = "https://claude.ai/code?prompt=\(encodedPrompt)&repositories=\(encodedRepo)"
        case .mobile:
            raw = "https://claude.ai/code/new?repo=\(encodedRepo)&q=\(encodedPrompt)"
        }
        return URL(string: raw)
    }
}
