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

    package static func sessionURL(for issue: DeskIssue, requestID: String, surface: Surface = currentSurface) -> URL? {
        sessionURL(
            repository: issue.repo,
            number: issue.number,
            title: issue.title,
            body: issue.body ?? "",
            issueURL: issue.url,
            requestID: requestID,
            surface: surface
        )
    }

    package static func sessionURL(
        repository: String,
        number: Int,
        title: String,
        body: String,
        issueURL: URL,
        requestID: String,
        surface: Surface
    ) -> URL? {
        let repo = repository.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !repo.isEmpty, number > 0 else { return nil }

        let full = prompt(repository: repo, number: number, title: title, body: body, issueURL: issueURL,
                          requestID: requestID, truncated: false)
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
                requestID: requestID,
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

        let fallback = prompt(repository: repo, number: number, title: title, body: "", issueURL: issueURL,
                              requestID: requestID, truncated: !body.isEmpty)
        return makeURL(prompt: fallback, repository: repo, surface: surface)
    }

    /// 본문보다 앞에 두어, 긴 본문을 줄여도 상태 추적 요청이 남는다.
    package static func trackingInstructions(repository: String, number: Int, requestID: String) -> [String] {
        let reference = "\(repository)#\(number)"
        let marker = ClaudeImplementation.marker(for: requestID)
        let branch = ClaudeImplementation.branchName(for: requestID)
        return [
            L10n.pick(
                "작업을 시작하자마자 \(branch) 브랜치를 만들고, 커밋 메시지에 \(marker) 를 넣은 뒤 바로 푸시하세요. 이 단계에서는 PR을 열지 마세요.",
                "As soon as you start, create branch \(branch), put \(marker) in the commit message, and push immediately. Do not open a pull request yet."
            ),
            L10n.pick(
                "구현을 마치면 gh pr 대신 gh api repos/\(repository)/pulls 로 초안이 아닌 일반 Pull Request를 여세요. head는 \(branch), PR 본문에는 Closes \(reference) 와 \(marker) 를 넣으세요. 병합하지 마세요.",
                "When implementation is finished, open a regular non-draft pull request with gh api repos/\(repository)/pulls, not gh pr. Use head \(branch) and put Closes \(reference) and \(marker) in the body. Do not merge."
            )
        ]
    }

    package static func prompt(
        repository: String,
        number: Int,
        title: String,
        body: String,
        issueURL: URL,
        requestID: String,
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
        lines.append(contentsOf: trackingInstructions(repository: repository, number: number, requestID: requestID))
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
