import Foundation
import Security

struct GitHubLoginStorage: Sendable {
    let read: @Sendable () throws -> GitHubCredential?
    let write: @Sendable (GitHubCredential) throws -> Void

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
                item[kSecAttrLabel as String] = "\(AppIdentity.name) · GitHub App"
                item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
                guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw GitHubLoginError.keychain }
            } else if status != errSecSuccess {
                throw GitHubLoginError.keychain
            }
        })
    }
}

actor GitHubLogin {
    let flow: GitHubDeviceFlow
    private let storage: GitHubLoginStorage
    private var credential: GitHubCredential?
    private var generation = UUID()
    private var renewal: Task<String, Error>?

    init(flow: GitHubDeviceFlow, storage: GitHubLoginStorage) {
        self.flow = flow
        self.storage = storage
    }

    static func configured() -> GitHubLogin? {
        let id = Bundle.main.object(forInfoDictionaryKey: "GitDeskGitHubClientID") as? String
        guard let flow = GitHubDeviceFlow.configured(id) else { return nil }
        return GitHubLogin(flow: flow, storage: .keychain(clientID: flow.clientID))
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
        guard !user.login.isEmpty, candidate.expiration > flow.now() else { throw GitHubLoginError.invalidResponse }
        try storage.write(candidate)
        generation = UUID()
        renewal?.cancel()
        renewal = nil
        credential = candidate
        return (client(), WhoAmI(login: user.login, scopes: nil))
    }

    private func client() -> GitHubClient {
        let current = generation
        return GitHubClient(webToken: { try await self.bearer(for: current) }, transport: flow.transport)
    }

    private func bearer(for current: UUID) async throws -> String {
        guard generation == current, let credential else { throw GitHubLoginError.signInAgain }
        if credential.expiration.timeIntervalSince(flow.now()) > 60 { return credential.access }
        if let renewal { return try await renewal.value }
        let task = Task {
            defer { if generation == current { renewal = nil } }
            let updated = try await flow.renew(credential)
            try Task.checkCancellation()
            guard generation == current else { throw GitHubLoginError.signInAgain }
            do {
                try storage.write(updated)
            } catch {
                self.credential = nil
                throw GitHubLoginError.keychain
            }
            self.credential = updated
            return updated.access
        }
        renewal = task
        return try await task.value
    }
}
