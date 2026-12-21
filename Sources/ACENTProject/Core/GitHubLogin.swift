import Foundation
import Security

struct GitHubLoginStorage: Sendable {
    let read: @Sendable () throws -> GitHubCredential?
    let write: @Sendable (GitHubCredential) throws -> Void
    let delete: @Sendable () -> Void

    init(read: @escaping @Sendable () throws -> GitHubCredential?,
         write: @escaping @Sendable (GitHubCredential) throws -> Void,
         delete: @escaping @Sendable () -> Void = {}) {
        self.read = read
        self.write = write
        self.delete = delete
    }

    static func keychain(clientID: String) -> Self {
        @Sendable func query() -> [String: Any] {
            [kSecClass as String: kSecClassGenericPassword,
             kSecAttrService as String: "app.git-desk.mac.github-app",
             kSecAttrAccount as String: clientID]
        }
        return Self(read: {
            var request = query()
            request[kSecReturnData as String] = true
            request[kSecMatchLimit as String] = kSecMatchLimitOne
            var item: CFTypeRef?
            let status = SecItemCopyMatching(request as CFDictionary, &item)
            if status == errSecItemNotFound { return nil }
            guard status == errSecSuccess, let data = item as? Data,
                  let value = try? JSONDecoder().decode(GitHubCredential.self, from: data) else {
                throw GitHubLoginError.keychain
            }
            return value
        }, write: { credential in
            let changes: [String: Any] = [kSecValueData as String: try JSONEncoder().encode(credential)]
            let status = SecItemUpdate(query() as CFDictionary, changes as CFDictionary)
            if status == errSecItemNotFound {
                var item = query().merging(changes) { _, new in new }
                item[kSecAttrLabel as String] = "\(AppIdentity.name) · GitHub 로그인"
                item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw GitHubLoginError.keychain }
            } else if status != errSecSuccess {
                throw GitHubLoginError.keychain
            }
        }, delete: {
            SecItemDelete(query() as CFDictionary)
        })
    }
}

actor GitHubLogin {
    let flow: GitHubDeviceFlow
    private let storage: GitHubLoginStorage
    private var credential: GitHubCredential?
    private var generation = UUID()
    private var refreshTask: Task<GitHubCredential, Error>?

    init(flow: GitHubDeviceFlow, storage: GitHubLoginStorage) {
        self.flow = flow
        self.storage = storage
    }

    static func configured() -> GitHubLogin? {
        let id = Bundle.main.object(forInfoDictionaryKey: "GitDeskGitHubClientID") as? String
        guard let flow = GitHubDeviceFlow.configured(id) else { return nil }
        return GitHubLogin(flow: flow, storage: .keychain(clientID: flow.clientID))
    }

    /// 이 Mac에 저장한 토큰을 지우고, 이미 만든 클라이언트가 토큰을 쓰지 못하게 세대를 바꾼다.
    func clear() {
        generation = UUID()
        credential = nil
        refreshTask = nil
        storage.delete()
    }

    func restore() throws -> GitHubClient? {
        if credential == nil { credential = try storage.read() }
        guard credential != nil else { return nil }
        return client()
    }

    func verifyAndSave(_ candidate: GitHubCredential) async throws -> (GitHubClient, WhoAmI) {
        let user: WhoAmI
        do {
            user = try await GitHubClient(token: candidate.access, transport: flow.transport).whoami()
        } catch GitHubError.http(401, _) {
            throw GitHubLoginError.signInAgain
        } catch {
            throw GitHubLoginError.unavailable
        }
        try Task.checkCancellation()
        guard !user.login.isEmpty else { throw GitHubLoginError.invalidResponse }
        try storage.write(candidate)
        generation = UUID()
        credential = candidate
        return (client(), user)
    }

    private func client() -> GitHubClient {
        let current = generation
        return GitHubClient(
            webToken: { try await self.bearer(for: current) },
            refresh: { try await self.forceRefresh(for: current) },
            transport: flow.transport)
    }

    private func bearer(for current: UUID) async throws -> String {
        guard generation == current, let credential else { throw GitHubLoginError.signInAgain }
        // 만료 1분 전부터는 요청 전에 갱신한다. 갱신해도 generation은 바꾸지 않아
        // 이미 만든 클라이언트가 새 토큰으로 계속 동작한다.
        if let expiresAt = credential.accessExpiresAt,
           let refresh = credential.refresh, !refresh.isEmpty,
           flow.now() >= expiresAt.addingTimeInterval(-60) {
            self.credential = try await refreshShared(using: refresh)
            try? storage.write(self.credential!)
        }
        guard generation == current, let currentCredential = self.credential else { throw GitHubLoginError.signInAgain }
        return currentCredential.access
    }

    /// 서버가 401을 줄 때 한 번 갱신하고 호출자가 같은 요청을 다시 보낸다.
    private func forceRefresh(for current: UUID) async throws {
        guard generation == current, let credential,
              let refresh = credential.refresh, !refresh.isEmpty else {
            throw GitHubLoginError.signInAgain
        }
        self.credential = try await refreshShared(using: refresh)
        try? storage.write(self.credential!)
    }

    /// 동시 요청이 여러 개 와도 갱신은 한 번만 한다. refresh_token은 갱신할 때마다 회전하므로
    /// 옛 값으로 두 번 보내면 두 번째가 bad_refresh_token이 된다.
    private func refreshShared(using refreshToken: String) async throws -> GitHubCredential {
        if let task = refreshTask { return try await task.value }
        let task = Task { try await flow.refresh(refreshToken: refreshToken) }
        refreshTask = task
        defer { if refreshTask == task { refreshTask = nil } }
        return try await task.value
    }
}
