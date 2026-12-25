import Foundation
import os

/// 인증 과정에서 앱이 알아야 하는 사건. 토큰 값은 담지 않는다.
package enum AuthEvent: Sendable, Hashable {
    /// 갱신·재확인 뒤에도 401이라 다시 로그인해야 한다.
    case sessionRejected
    /// 갱신한 로그인 정보를 키체인에 저장하지 못했다. 메모리의 토큰으로는 계속 동작한다.
    case keychainWriteFailed
}

/// 인증 실패 원인을 통합 로그에 남긴다 (#91). 시각은 통합 로그가 붙인다.
///
/// 확인 명령:
/// `log show --predicate 'subsystem == "app.git-desk.mac" AND category == "auth"' --last 3d --info`
///
/// 토큰·refresh_token·인증 코드 같은 비밀 값은 절대 넣지 않는다. 메시지는 종류·상태 코드·
/// 만료 시각처럼 비밀이 아닌 값만 담고, 그래서 `.public`으로 남긴다.
package enum AuthLog {
    package static let subsystem = "app.git-desk.mac"
    private static let logger = Logger(subsystem: subsystem, category: "auth")

    package static func info(_ message: String) {
        logger.info("\(message, privacy: .public)")
    }

    package static func notice(_ message: String) {
        logger.notice("\(message, privacy: .public)")
    }

    package static func error(_ message: String) {
        logger.error("\(message, privacy: .public)")
    }

    /// 오류를 토큰 없이 설명한다. 상태 코드와 오류 종류만 남긴다.
    package static func describe(_ error: Error) -> String {
        switch error {
        case let login as GitHubLoginError:
            return "login.\(String(describing: login))"
        case let github as GitHubError:
            switch github {
            case let .http(code, message): return "http \(code): \(message)"
            case let .graphQL(message): return "graphQL: \(message)"
            case let .decoding(message): return "decoding: \(message.prefix(200))"
            case let .rateLimited(reset): return "rateLimited until \(reset.map(stamp) ?? "unknown")"
            }
        case let url as URLError:
            return "URLError \(url.code.rawValue): \(url.localizedDescription)"
        case is CancellationError:
            return "cancelled"
        default:
            return "\(type(of: error)): \(error.localizedDescription)"
        }
    }

    /// 날짜를 ISO 8601로 적는다. 토큰 만료 시각처럼 비밀이 아닌 시각에만 쓴다.
    package static func stamp(_ date: Date?) -> String {
        guard let date else { return "none" }
        return ISO8601DateFormatter().string(from: date)
    }

    /// 요청 설명. URL에는 토큰이 없다(토큰은 헤더로만 보낸다).
    package static func describe(_ request: URLRequest) -> String {
        "\(request.httpMethod ?? "GET") \(request.url?.path ?? "?")"
    }
}
