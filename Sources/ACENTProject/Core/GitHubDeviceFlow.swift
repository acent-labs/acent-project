import Foundation

package enum GitHubLoginError: LocalizedError, Equatable {
    case notConfigured, disabled, expired, denied, invalidResponse, unavailable, signInAgain, keychain

    package var errorDescription: String? {
        switch self {
        case .notConfigured: return L10n.t("이 빌드에는 GitHub 로그인이 연결되지 않았습니다. 다른 로그인 방법을 이용해 주세요.")
        case .disabled: return L10n.t("GitHub 앱 등록에서 기기 로그인을 사용할 수 없습니다. 앱 등록 설정을 확인해 주세요.")
        case .expired: return L10n.t("인증 코드가 만료됐습니다. 다시 로그인해 주세요.")
        case .denied: return L10n.t("GitHub에서 로그인을 승인하지 않았습니다.")
        case .invalidResponse: return L10n.t("GitHub 인증 응답을 확인할 수 없습니다. 다시 시도해 주세요.")
        case .unavailable: return L10n.t("GitHub에 연결할 수 없습니다. 네트워크를 확인하고 다시 시도해 주세요.")
        case .signInAgain: return L10n.t("GitHub 로그인이 만료되었거나 취소됐습니다. GitHub로 다시 로그인해 주세요.")
        case .keychain: return L10n.t("이 Mac의 키체인에 접근할 수 없습니다. 키체인 상태를 확인해 주세요.")
        }
    }
}

package struct GitHubCredential: Codable, Sendable {

    package init(access: String, refresh: String? = nil, accessExpiresAt: Date? = nil, refreshExpiresAt: Date? = nil) {
        self.access = access

        self.refresh = refresh

        self.accessExpiresAt = accessExpiresAt

        self.refreshExpiresAt = refreshExpiresAt

    }

    package let access: String
    package var refresh: String? = nil
    package var accessExpiresAt: Date? = nil
    package var refreshExpiresAt: Date? = nil
}

private final class NoLoginRedirect: NSObject, URLSessionTaskDelegate {
    package func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

package struct GitHubDeviceFlow: Sendable {

    package init(
        clientID: String,
        transport: @escaping Transport = live,
        now: @escaping @Sendable () -> Date = { Date() },
        sleep: @escaping @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }
    ) {
        self.clientID = clientID
        self.transport = transport
        self.now = now
        self.sleep = sleep
    }

    package typealias Transport = @Sendable (URLRequest) async throws -> (Data, URLResponse)
    package static let verificationURL = URL(string: "https://github.com/login/device")!
    package static let scopes = "repo read:org project"
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpShouldSetCookies = false
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.urlCache = nil
        return URLSession(configuration: config, delegate: NoLoginRedirect(), delegateQueue: nil)
    }()

    package static let live: Transport = { try await session.data(for: $0) }

    package struct Prompt: Equatable, Sendable {

        package init(code: String, expires: Date) {
            self.code = code

            self.expires = expires

        }

        package let code: String
        package let expires: Date
    }

    private struct Response: Decodable {
        package let deviceCode: String?
        package let userCode: String?
        package let verificationUri: String?
        package let interval: Int?
        package let expiresIn: Int?
        package let accessToken: String?
        package let tokenType: String?
        package let refreshToken: String?
        package let refreshTokenExpiresIn: Int?
        package let error: String?
    }

    package let clientID: String
    package var transport: Transport = live
    package var now: @Sendable () -> Date = { Date() }
    package var sleep: @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }

    package static func configured(_ id: String?) -> GitHubDeviceFlow? {
        guard let id, id.range(of: #"^[A-Za-z0-9._-]{1,80}$"#, options: .regularExpression) != nil,
              !id.contains(where: \.isWhitespace) else { return nil }
        return GitHubDeviceFlow(clientID: id)
    }

    private func post(_ path: String, _ fields: [String: String]) async throws -> Response {
        try Task.checkCancellation()
        var request = URLRequest(url: URL(string: "https://github.com/login/" + path)!)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        let form = fields.merging(["client_id": clientID]) { _, id in id }.map { key, value in
            key + "=" + (value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")
        }.joined(separator: "&")
        request.httpBody = Data(form.utf8)
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await transport(request)
        } catch {
            try Task.checkCancellation()
            throw GitHubLoginError.unavailable
        }
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.url == request.url else {
            throw GitHubLoginError.invalidResponse
        }
        if http.statusCode >= 500 { throw GitHubLoginError.unavailable }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        guard let reply = try? decoder.decode(Response.self, from: data) else { throw GitHubLoginError.invalidResponse }
        guard http.statusCode == 200 || ([400, 401, 403].contains(http.statusCode) && reply.error != nil) else {
            throw GitHubLoginError.invalidResponse
        }
        switch reply.error {
        case "device_flow_disabled", "incorrect_client_credentials": throw GitHubLoginError.disabled
        case "access_denied": throw GitHubLoginError.denied
        case "expired_token", "incorrect_device_code": throw GitHubLoginError.expired
        case "bad_verification_code", "bad_refresh_token": throw GitHubLoginError.signInAgain
        case "authorization_pending", "slow_down", nil: return reply
        default: throw GitHubLoginError.invalidResponse
        }
    }

    private func credential(_ reply: Response, previousRefresh: String? = nil) throws -> GitHubCredential {
        guard reply.error == nil, reply.tokenType?.lowercased() == "bearer",
              let access = reply.accessToken, !access.isEmpty,
              !access.contains(where: \.isWhitespace) else { throw GitHubLoginError.invalidResponse }
        if let expiresIn = reply.expiresIn, expiresIn <= 0 { throw GitHubLoginError.invalidResponse }
        if let refreshExpiresIn = reply.refreshTokenExpiresIn, refreshExpiresIn <= 0 { throw GitHubLoginError.invalidResponse }
        // 만료되는 액세스 토큰을 주는 등록에서는 refresh_token과 만료를 함께 받는다.
        // 만료되지 않는 토큰이면 둘 다 없어도 기존처럼 동작한다.
        return GitHubCredential(
            access: access,
            refresh: reply.refreshToken ?? previousRefresh,
            accessExpiresAt: reply.expiresIn.map { now().addingTimeInterval(TimeInterval($0)) },
            refreshExpiresAt: reply.refreshTokenExpiresIn.map { now().addingTimeInterval(TimeInterval($0)) })
    }

    /// 만료된 액세스 토큰을 refresh_token으로 갱신한다. 갱신하면 새 토큰 쌍이 오고
    /// 옛 액세스 토큰과 refresh_token은 모두 무효가 된다. Device Flow로 받은 토큰은 client_secret이 필요 없다.
    package func refresh(refreshToken: String) async throws -> GitHubCredential {
        let reply = try await post("oauth/access_token", [
            "grant_type": "refresh_token", "refresh_token": refreshToken
        ])
        return try credential(reply, previousRefresh: refreshToken)
    }

    package func authorize(show: @MainActor (Prompt) -> Void) async throws -> GitHubCredential {
        let start = now()
        let reply = try await post("device/code", ["scope": Self.scopes])
        guard reply.error == nil, reply.verificationUri == Self.verificationURL.absoluteString,
              let device = reply.deviceCode, !device.isEmpty,
              let code = reply.userCode, code.range(of: #"^[A-Z0-9]{4}-[A-Z0-9]{4}$"#, options: .regularExpression) != nil,
              code.utf8.count == 9, let seconds = reply.expiresIn, (1...3600).contains(seconds) else {
            throw GitHubLoginError.invalidResponse
        }
        let deadline = start.addingTimeInterval(Double(seconds))
        var interval = reply.interval ?? 5
        guard (1...3600).contains(interval) else { throw GitHubLoginError.invalidResponse }
        guard now() < deadline else { throw GitHubLoginError.expired }
        await show(Prompt(code: code, expires: deadline))
        while now() < deadline {
            try Task.checkCancellation()
            let remaining = max(1, Int(deadline.timeIntervalSince(now()).rounded(.up)))
            try await sleep(min(interval, remaining))
            guard now() < deadline else { throw GitHubLoginError.expired }
            let poll = try await post("oauth/access_token", [
                "device_code": device, "grant_type": "urn:ietf:params:oauth:grant-type:device_code"
            ])
            guard now() < deadline else { throw GitHubLoginError.expired }
            switch poll.error {
            case "authorization_pending": continue
            case "slow_down":
                interval = max(interval + 5, poll.interval ?? 0)
            default: return try credential(poll)
            }
        }
        throw GitHubLoginError.expired
    }
}
