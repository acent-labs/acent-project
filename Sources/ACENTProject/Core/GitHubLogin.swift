import Foundation
import Security
import os

package struct GitHubLoginStorage: Sendable {
    package let read: @Sendable () throws -> GitHubCredential?
    package let write: @Sendable (GitHubCredential) throws -> Void
    package let delete: @Sendable () -> Void

    package init(read: @escaping @Sendable () throws -> GitHubCredential?,
         write: @escaping @Sendable (GitHubCredential) throws -> Void,
         delete: @escaping @Sendable () -> Void = {}) {
        self.read = read
        self.write = write
        self.delete = delete
    }

    package static func keychain(clientID: String) -> Self {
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
            guard status == errSecSuccess else {
                AuthLog.error("keychain read: SecItemCopyMatching status \(status)")
                throw GitHubLoginError.keychain
            }
            guard let data = item as? Data,
                  let value = try? JSONDecoder().decode(GitHubCredential.self, from: data) else {
                AuthLog.error("keychain read: stored item could not be decoded")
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
                let added = SecItemAdd(item as CFDictionary, nil)
                guard added == errSecSuccess else {
                    AuthLog.error("keychain write: SecItemAdd status \(added)")
                    throw GitHubLoginError.keychain
                }
            } else if status != errSecSuccess {
                AuthLog.error("keychain write: SecItemUpdate status \(status)")
                throw GitHubLoginError.keychain
            }
        }, delete: {
            SecItemDelete(query() as CFDictionary)
        })
    }
}

package actor GitHubLogin {
    package let flow: GitHubDeviceFlow
    private let storage: GitHubLoginStorage
    private var credential: GitHubCredential?
    private var generation = UUID()
    private var refreshTask: Task<GitHubCredential, Error>?
    /// 앱이 등록한 사건 수신자. 화면 쪽에서 기다리지 않고 바꿀 수 있도록 actor 밖에 둔다.
    private nonisolated let observer = OSAllocatedUnfairLock<(@Sendable (AuthEvent) -> Void)?>(initialState: nil)
    /// 갱신한 로그인 정보를 키체인에 아직 쓰지 못했으면 다음 요청 때 다시 쓴다 (#91).
    /// 옛 refresh_token은 회전으로 무효가 됐으므로, 저장을 포기하면 다음 실행에서 로그아웃된다.
    private var unsaved = false
    private var nextStorageRetry = Date.distantPast
    private static let storageRetryInterval: TimeInterval = 60

    package init(flow: GitHubDeviceFlow, storage: GitHubLoginStorage) {
        self.flow = flow
        self.storage = storage
    }

    package static func configured() -> GitHubLogin? {
        let id = Bundle.main.object(forInfoDictionaryKey: "GitDeskGitHubClientID") as? String
        guard let flow = GitHubDeviceFlow.configured(id) else { return nil }
        return GitHubLogin(flow: flow, storage: .keychain(clientID: flow.clientID))
    }

    /// 이 Mac에 저장한 토큰을 지우고, 이미 만든 클라이언트가 토큰을 쓰지 못하게 세대를 바꾼다.
    package func clear() {
        generation = UUID()
        credential = nil
        refreshTask?.cancel()
        refreshTask = nil
        unsaved = false
        nextStorageRetry = .distantPast
        storage.delete()
        AuthLog.info("stored credential cleared")
    }

    /// 키체인 저장 실패처럼 요청 밖에서 생기는 사건을 받을 곳. 토큰 값은 전달하지 않는다.
    package nonisolated func observe(_ handler: (@Sendable (AuthEvent) -> Void)?) {
        observer.withLock { $0 = handler }
    }

    private func notify(_ event: AuthEvent) {
        observer.withLock { $0 }?(event)
    }

    package func restore() throws -> GitHubClient? {
        if credential == nil {
            do {
                credential = try storage.read()
            } catch {
                AuthLog.error("credential restore failed: \(AuthLog.describe(error))")
                throw error
            }
            if let credential {
                AuthLog.info("credential restored: refresh=\(credential.refresh?.isEmpty == false) "
                             + "accessExpiresAt=\(AuthLog.stamp(credential.accessExpiresAt)) "
                             + "refreshExpiresAt=\(AuthLog.stamp(credential.refreshExpiresAt))")
            } else {
                AuthLog.info("no stored credential")
            }
        }
        guard credential != nil else { return nil }
        return client()
    }

    package func verifyAndSave(_ candidate: GitHubCredential) async throws -> (GitHubClient, WhoAmI) {
        let user: WhoAmI
        do {
            user = try await GitHubClient(token: candidate.access, transport: flow.transport).whoami()
        } catch GitHubError.http(401, _) {
            AuthLog.error("sign-in verify: GitHub rejected the new token (401)")
            throw GitHubLoginError.signInAgain
        } catch {
            AuthLog.error("sign-in verify failed: \(AuthLog.describe(error))")
            throw GitHubLoginError.unavailable
        }
        try Task.checkCancellation()
        guard !user.login.isEmpty else { throw GitHubLoginError.invalidResponse }
        do {
            try storage.write(candidate)
        } catch {
            AuthLog.error("sign-in: keychain write failed: \(AuthLog.describe(error))")
            throw error
        }
        generation = UUID()
        credential = candidate
        unsaved = false
        AuthLog.info("sign-in saved: login=\(user.login) refresh=\(candidate.refresh?.isEmpty == false) "
                     + "accessExpiresAt=\(AuthLog.stamp(candidate.accessExpiresAt))")
        return (client(), user)
    }

    private func client() -> GitHubClient {
        let current = generation
        return GitHubClient(
            webToken: { try await self.bearer(for: current) },
            refresh: { try await self.forceRefresh(for: current, rejected: $0) },
            transport: flow.transport)
    }

    private func bearer(for current: UUID) async throws -> String {
        guard generation == current else {
            AuthLog.notice("request from a replaced session; asking to sign in again")
            throw GitHubLoginError.signInAgain
        }
        guard let credential else {
            AuthLog.error("no credential in memory; asking to sign in again")
            throw GitHubLoginError.signInAgain
        }
        // 만료 1분 전부터는 요청 전에 갱신한다. 갱신해도 generation은 바꾸지 않아
        // 이미 만든 클라이언트가 새 토큰으로 계속 동작한다.
        if let expiresAt = credential.accessExpiresAt,
           let refresh = credential.refresh, !refresh.isEmpty,
           flow.now() >= expiresAt.addingTimeInterval(-60) {
            try await renew(using: refresh, because: "access token expires at \(AuthLog.stamp(expiresAt))")
        } else if unsaved, flow.now() >= nextStorageRetry {
            persist(credential)
        }
        guard generation == current, let currentCredential = self.credential else { throw GitHubLoginError.signInAgain }
        return currentCredential.access
    }

    /// 서버가 401을 줄 때 한 번 갱신하고 호출자가 같은 요청을 다시 보낸다.
    /// 거부된 토큰이 이미 메모리의 토큰과 다르면 다른 요청이 갱신을 마친 것이므로 다시 갱신하지 않는다.
    private func forceRefresh(for current: UUID, rejected: String) async throws {
        guard generation == current else { throw GitHubLoginError.signInAgain }
        guard let credential else { throw GitHubLoginError.signInAgain }
        guard credential.access == rejected else {
            AuthLog.info("401 was for an already replaced token; retrying with the renewed one")
            return
        }
        guard let refresh = credential.refresh, !refresh.isEmpty else {
            AuthLog.notice("401 but the stored credential has no refresh_token")
            throw GitHubLoginError.signInAgain
        }
        try await renew(using: refresh, because: "server returned 401")
    }

    /// 동시 요청이 여러 개 와도 갱신은 한 번만 한다. refresh_token은 갱신할 때마다 회전하므로
    /// 옛 값으로 두 번 보내면 두 번째가 bad_refresh_token이 된다. 갱신 결과는 메모리에 먼저 반영하고
    /// 키체인에 쓴다. 키체인 쓰기 실패는 요청을 막지 않고 로그·알림으로 드러낸다 (#91).
    private func renew(using refreshToken: String, because reason: String) async throws {
        let current = generation
        let task: Task<GitHubCredential, Error>
        if let running = refreshTask {
            task = running
        } else {
            AuthLog.notice("refreshing access token: \(reason)")
            let flow = self.flow
            task = Task {
                do {
                    let renewed = try await flow.refresh(refreshToken: refreshToken)
                    AuthLog.info("refresh ok: accessExpiresAt=\(AuthLog.stamp(renewed.accessExpiresAt)) "
                                 + "refreshExpiresAt=\(AuthLog.stamp(renewed.refreshExpiresAt)) "
                                 + "rotated=\(renewed.refresh != refreshToken)")
                    return renewed
                } catch {
                    AuthLog.error("refresh failed: \(AuthLog.describe(error))")
                    throw error
                }
            }
            refreshTask = task
        }
        defer { if refreshTask == task { refreshTask = nil } }
        let renewed = try await task.value
        guard generation == current else { throw GitHubLoginError.signInAgain }
        // 같은 갱신을 기다린 호출자가 여럿이어도 반영과 저장은 한 번만 한다.
        guard credential?.access != renewed.access else { return }
        credential = renewed
        persist(renewed)
    }

    /// 키체인에 쓴다. 실패하면 바로 한 번 더 시도하고, 그래도 안 되면 1분 뒤 요청 때 다시 쓴다.
    private func persist(_ credential: GitHubCredential) {
        for attempt in 1...2 {
            do {
                try storage.write(credential)
                if unsaved { AuthLog.notice("keychain write recovered") }
                unsaved = false
                return
            } catch {
                AuthLog.error("keychain write failed (attempt \(attempt)): \(AuthLog.describe(error))")
            }
        }
        nextStorageRetry = flow.now().addingTimeInterval(Self.storageRetryInterval)
        guard !unsaved else { return }
        unsaved = true
        notify(.keychainWriteFailed)
    }
}
