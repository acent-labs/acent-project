import Foundation
import os

package enum AppIdentity {
    package static let name = "ACENT Project"
    package static let executable = "ACENTProject"
    package static let legacyGitHubAppName = "ACENT Git Desk"

    package static func registrationName(_ configured: String?) -> String {
        configured == name ? name : legacyGitHubAppName
    }

    package static let githubAppName = registrationName(Bundle.main.object(forInfoDictionaryKey: "ACENTProjectGitHubAppName") as? String)
}

package enum AppVersion {
    package static let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.5.1"
    package static let commit = shortCommit(Bundle.main.object(forInfoDictionaryKey: "GitDeskSourceCommit") as? String)

    package static func shortCommit(_ value: String?) -> String? {
        guard let value, value.count >= 7, value.allSatisfy(\.isHexDigit) else { return nil }
        return String(value.prefix(7))
    }
}

package enum GitHubError: LocalizedError {
    case http(Int, String)
    case graphQL(String)
    case decoding(String)
    case rateLimited(Date?)

    package var errorDescription: String? {
        switch self {
        case .http(401, _):
            return L10n.t("GitHub가 토큰을 거부했습니다. 터미널에서 gh auth login 을 다시 하거나 설정에서 새 토큰을 넣어 주세요.")
        case let .http(code, msg):
            return L10n.requestFailed(code: code, message: msg)
        case let .graphQL(msg):
            return msg
        case let .decoding(msg):
            return L10n.decodeFailed(msg)
        case let .rateLimited(reset):
            if let reset { return L10n.rateLimited(Fmt.rel(reset)) }
            return L10n.t("GitHub 요청 한도를 다 썼습니다. 잠시 뒤 다시 시도하세요.")
        }
    }

    package var isScopeProblem: Bool {
        let m = (errorDescription ?? "").lowercased()
        return m.contains("scope") || m.contains("read:project") || m.contains("insufficient")
    }
}

package struct WhoAmI {

    package init(login: String, name: String?, avatarURL: URL?, scopes: [String]?) {
        self.login = login

        self.name = name

        self.avatarURL = avatarURL

        self.scopes = scopes

    }

    package let login: String
    package let name: String?
    package let avatarURL: URL?
    /// classic 토큰과 gh 토큰은 X-OAuth-Scopes 헤더로 스코프를 알려 준다. fine-grained 토큰은 nil.
    package let scopes: [String]?
}

package struct GitHubClient: Sendable {
    private let active: OSAllocatedUnfairLock<Bool>
    private let bearer: @Sendable () async throws -> String
    /// 401을 받은 토큰을 넘긴다. 다른 요청이 이미 갱신했으면 다시 갱신하지 않고 새 토큰으로 재시도한다.
    private let refresh: @Sendable (String) async throws -> Void
    private let webSession: Bool
    private let transport: @Sendable (URLRequest) async throws -> (Data, URLResponse)
    /// 토큰 거부가 확정될 때 앱에 알린다 (#91). 기본값은 아무것도 하지 않는다.
    private let report: @Sendable (AuthEvent) -> Void

    package init(token: String, transport: @escaping @Sendable (URLRequest) async throws -> (Data, URLResponse) = {
        try await URLSession.shared.data(for: $0)
    }) {
        self.active = OSAllocatedUnfairLock(initialState: true)
        self.bearer = { token }
        self.refresh = { _ in throw GitHubLoginError.signInAgain }
        self.webSession = false
        self.transport = transport
        self.report = { _ in }
    }

    package init(webToken: @escaping @Sendable () async throws -> String,
         refresh: @escaping @Sendable (String) async throws -> Void = { _ in throw GitHubLoginError.signInAgain },
         transport: @escaping GitHubDeviceFlow.Transport) {
        self.active = OSAllocatedUnfairLock(initialState: true)
        self.bearer = webToken
        self.refresh = refresh
        self.webSession = true
        self.transport = transport
        self.report = { _ in }
    }

    private init(_ other: GitHubClient, report: @escaping @Sendable (AuthEvent) -> Void) {
        // 잠금은 복사본끼리 공유하므로 어느 복사본에서 invalidate 해도 함께 멈춘다.
        self.active = other.active
        self.bearer = other.bearer
        self.refresh = other.refresh
        self.webSession = other.webSession
        self.transport = other.transport
        let previous = other.report
        self.report = { previous($0); report($0) }
    }

    /// 인증 사건을 받는 복사본을 만든다. 원본과 연결 상태를 공유한다.
    package func reporting(to handler: @escaping @Sendable (AuthEvent) -> Void) -> GitHubClient {
        GitHubClient(self, report: handler)
    }

    package static let api = URL(string: "https://api.github.com/")!

    package func invalidate() {
        active.withLock { $0 = false }
    }

    /// 저장소 클론처럼 GitHub API 밖에서 쓰는 현재 토큰. 호출한 쪽은 로그에 남기지 않는다.
    package func accessToken() async throws -> String {
        try checkConnection()
        return try await bearer()
    }

    private func checkConnection() throws {
        try Task.checkCancellation()
        guard active.withLock({ $0 }) else { throw CancellationError() }
    }

    private func request(_ path: String, method: String = "GET", body: Data? = nil) -> URLRequest {
        var req = URLRequest(url: URL(string: path, relativeTo: Self.api)?.absoluteURL ?? Self.api)
        req.httpMethod = method
        req.httpBody = body
        req.timeoutInterval = 60
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        req.setValue("\(AppIdentity.executable)/\(AppVersion.current)", forHTTPHeaderField: "User-Agent")
        if body != nil { req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        return req
    }

    /// 401 한 번으로 바로 만료로 보지 않고, 현재 토큰으로 GET /user를 한 번 더 확인한다.
    /// 401이면 false, 2xx이면 true, 그 외 상태나 전송 오류는 그대로 던진다.
    private func recheck() async throws -> Bool {
        try checkConnection()
        var req = request("user")
        let token = try await bearer()
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        try checkConnection()
        let (_, resp) = try await transport(req)
        try checkConnection()
        guard let http = resp as? HTTPURLResponse else { throw GitHubError.http(0, L10n.t("응답 없음")) }
        if http.statusCode == 401 { return false }
        guard (200..<300).contains(http.statusCode) else {
            throw GitHubError.http(http.statusCode, HTTPURLResponse.localizedString(forStatusCode: http.statusCode))
        }
        return true
    }

    private func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var req = request
        guard let url = req.url, url.scheme == "https", url.host == Self.api.host,
              url.user == nil, url.password == nil, url.port == nil else { throw URLError(.badURL) }
        var retried = false
        let described = AuthLog.describe(req)
        while true {
            try checkConnection()
            let token: String
            do { token = try await bearer() } catch GitHubLoginError.signInAgain {
                // 선제 갱신에서 refresh_token이 거부됐거나 로그인이 바뀌었다. 이유는 GitHubLogin이 기록한다.
                report(.sessionRejected)
                throw GitHubLoginError.signInAgain
            }
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            try checkConnection()
            let (data, resp) = try await transport(req)
            try checkConnection()
            guard let http = resp as? HTTPURLResponse else { throw GitHubError.http(0, L10n.t("응답 없음")) }
            // 웹 로그인에서 401을 받으면 바로 만료로 보지 않는다.
            // 먼저 refresh_token으로 갱신하고, 갱신이 안 되면 GET /user로 한 번 더 확인한다.
            // 두 번째 확인에서도 401일 때만 만료로 처리한다(#80).
            if webSession, http.statusCode == 401 {
                if retried {
                    AuthLog.error("session rejected: \(described) returned 401 again after refresh")
                    report(.sessionRejected)
                    throw GitHubLoginError.signInAgain
                }
                retried = true
                AuthLog.notice("401 on \(described); trying refresh_token")
                do {
                    try await refresh(token)
                    AuthLog.info("refresh ok after 401 on \(described); retrying")
                    continue
                } catch {
                    // 갱신 불가: 아래에서 다시 확인한다
                    AuthLog.notice("refresh failed after 401 on \(described): \(AuthLog.describe(error)); rechecking GET /user")
                }
                if try await recheck() {
                    AuthLog.info("recheck ok after 401 on \(described); retrying")
                    continue
                }
                AuthLog.error("session rejected: recheck GET /user returned 401 after \(described)")
                report(.sessionRejected)
                throw GitHubLoginError.signInAgain
            }
            if http.statusCode == 403 || http.statusCode == 429,
               http.value(forHTTPHeaderField: "x-ratelimit-remaining") == "0" {
                let reset = http.value(forHTTPHeaderField: "x-ratelimit-reset").flatMap(Double.init).map { Date(timeIntervalSince1970: $0) }
                throw GitHubError.rateLimited(reset)
            }
            guard (200..<300).contains(http.statusCode) else {
                let msg = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String
                if http.statusCode == 401 {
                    // gh CLI·PAT 토큰: 갱신 수단이 없으므로 바로 거부로 본다.
                    AuthLog.error("token rejected: \(described) returned 401 (static token): \(msg ?? "")")
                    report(.sessionRejected)
                }
                throw GitHubError.http(http.statusCode, msg ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode))
            }
            return (data, http)
        }
    }

    package func whoami() async throws -> WhoAmI {
        let (data, http) = try await send(request("user"))
        struct U: Decodable {
            let login: String
            let name: String?
            let avatarURL: URL?
            enum CodingKeys: String, CodingKey { case login, name, avatarURL = "avatar_url" }
        }
        let u = try JSONDecoder().decode(U.self, from: data)
        let scopes = http.value(forHTTPHeaderField: "X-OAuth-Scopes").map {
            $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        return WhoAmI(login: u.login, name: u.name, avatarURL: u.avatarURL, scopes: scopes)
    }

    package func get<T: Decodable>(_ path: String, as: T.Type = T.self) async throws -> T {
        var req = request(path)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, _) = try await send(req)
        do { return try JSONDecoder().decode(T.self, from: data) }
        catch { throw GitHubError.decoding(String(describing: error)) }
    }

    /// Actions 로그처럼 JSON이 아닌 본문. 리다이렉트는 URLSession이 따라간다.
    package func getText(_ path: String) async throws -> String {
        var req = request(path)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("text/plain", forHTTPHeaderField: "Accept")
        let (data, _) = try await send(req)
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }

    package func post(_ path: String, body: Data) async throws {
        _ = try await send(request(path, method: "POST", body: body))
    }

    package func rerunFailedJobs(repo: String, runID: Int) async throws {
        let path = "repos/\(repo)/actions/runs/\(runID)/rerun-failed-jobs"
        let (_, response) = try await send(request(path, method: "POST"))
        guard response.statusCode == 201 else {
            throw GitHubError.http(response.statusCode, L10n.t("재실행 접수 여부를 확인하지 못했습니다."))
        }
    }

    package func getPage<T: Decodable>(_ path: String) async throws -> ([T], Bool) {
        var req = request(path)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        let (data, response) = try await send(req)
        let more = response.value(forHTTPHeaderField: "Link")?.contains("rel=\"next\"") == true
        do { return (try JSONDecoder().decode([T].self, from: data), more) }
        catch { throw GitHubError.decoding(String(describing: error)) }
    }

    package func updateField(_ card: StatusCard, value: String, date: Bool) async throws {
        try await updateField(card, write: date ? .date(value) : .singleSelect(value))
    }

    package func updateField(_ card: StatusCard, write: ProjectFieldWrite) async throws {
        struct Result: Decodable {
            struct Payload: Decodable {
                struct Item: Decodable {
                    let id: String
                }
                let projectV2Item: Item?
            }
            let updateProjectV2ItemFieldValue: Payload?
        }
        let input: [String: Any] = [
            "projectId": card.projectID, "itemId": card.itemID, "fieldId": card.fieldID,
            "value": write.graphQLValue
        ]
        let (result, errors): (Result, [String]) = try await graphQL(Q.updateStatus, ["input": input])
        if let error = errors.first { throw GitHubError.graphQL(error) }
        guard result.updateProjectV2ItemFieldValue?.projectV2Item?.id == card.itemID else {
            throw GitHubError.graphQL(L10n.t("변경된 항목을 확인할 수 없습니다."))
        }
    }

    package func clearField(_ card: StatusCard) async throws {
        struct Result: Decodable {
            struct Payload: Decodable {
                struct Item: Decodable {
                    let id: String
                }
                let projectV2Item: Item?
            }
            let clearProjectV2ItemFieldValue: Payload?
        }
        let input: [String: Any] = [
            "projectId": card.projectID, "itemId": card.itemID, "fieldId": card.fieldID
        ]
        let (result, errors): (Result, [String]) = try await graphQL(Q.clearField, ["input": input])
        if let error = errors.first { throw GitHubError.graphQL(error) }
        guard result.clearProjectV2ItemFieldValue?.projectV2Item?.id == card.itemID else {
            throw GitHubError.graphQL(L10n.t("변경된 항목을 확인할 수 없습니다."))
        }
    }

    /// GraphQL query. 일부 오류(예: 접근 제한된 조직)는 데이터와 함께 경고로 돌려준다.
    package func graphQL<T: Decodable>(_ query: String, _ variables: [String: Any] = [:], as: T.Type = T.self) async throws -> (T, [String]) {
        let (result, errors) = try await graphQLResult(query, variables, as: T.self)
        return (result, errors.map(\.message))
    }

    package func graphQLResult<T: Decodable>(_ query: String, _ variables: [String: Any], as: T.Type = T.self) async throws -> (T, [GQLErrorItem]) {
        let env = try await graphQLEnvelope(query, variables, as: T.self)
        guard let d = env.data else { throw GitHubError.graphQL(env.errors?.first?.message ?? L10n.t("GraphQL 응답에 데이터가 없습니다")) }
        return (d, env.errors ?? [])
    }

    package func graphQLEnvelope<T: Decodable>(_ query: String, _ variables: [String: Any], as: T.Type) async throws -> GQLEnvelope<T> {
        let payload: [String: Any] = ["query": query, "variables": variables]
        let body = try JSONSerialization.data(withJSONObject: payload)
        let (data, _) = try await send(request("graphql", method: "POST", body: body))
        do { return try JSONDecoder().decode(GQLEnvelope<T>.self, from: data) }
        catch { throw GitHubError.decoding(String(describing: error)) }
    }
}
