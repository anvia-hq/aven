import Foundation
import Security

/// The server this iPhone signed in to and its session token.
struct AvenCredentials: Sendable, Hashable {
    var server: URL
    var token: String
}

/// Where the session lives between launches. The token goes in the Keychain only; the server
/// address (not secret) in `UserDefaults`.
protocol CredentialStore: Sendable {
    func load() -> AvenCredentials?
    func save(_ credentials: AvenCredentials) throws
    func clear()
}

/// Keychain-backed store. Adapted from Aven's `clients/macos/AvenKit/TokenStore` (Apache-2.0, © Anvia).
struct KeychainCredentialStore: CredentialStore {
    enum Failure: Error, LocalizedError {
        case keychain(OSStatus)

        var errorDescription: String? {
            switch self {
            case .keychain(let status):
                let reason = (SecCopyErrorMessageString(status, nil) as String?) ?? "error \(status)"
                return "Could not save the session to the Keychain: \(reason)"
            }
        }
    }

    private static let serverKey = "aven.server"
    private let service: String

    init(service: String = "id.perfect10.aven-ios.session") {
        self.service = service
    }

    func load() -> AvenCredentials? {
        guard let server = UserDefaults.standard.string(forKey: Self.serverKey).flatMap(URL.init(string:)),
            let token = token(for: server.absoluteString)
        else { return nil }
        return AvenCredentials(server: server, token: token)
    }

    /// Writes the new token first and only then drops other servers' tokens, so a failed write
    /// leaves the previous session intact.
    func save(_ credentials: AvenCredentials) throws {
        let account = credentials.server.absoluteString
        let value: [String: Any] = [
            kSecValueData as String: Data(credentials.token.utf8),
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemAdd(query(account: account).merging(value) { _, new in new } as CFDictionary, nil)
        if status == errSecDuplicateItem {
            status = SecItemUpdate(query(account: account) as CFDictionary, value as CFDictionary)
        }
        guard status == errSecSuccess else { throw Failure.keychain(status) }
        removeAccounts(except: account)
        UserDefaults.standard.set(account, forKey: Self.serverKey)
    }

    private func removeAccounts(except kept: String) {
        var search = query(account: nil)
        search[kSecReturnAttributes as String] = true
        search[kSecMatchLimit as String] = kSecMatchLimitAll
        var result: AnyObject?
        guard SecItemCopyMatching(search as CFDictionary, &result) == errSecSuccess,
            let items = result as? [[String: Any]]
        else { return }
        for account in items.compactMap({ $0[kSecAttrAccount as String] as? String }) where account != kept {
            SecItemDelete(query(account: account) as CFDictionary)
        }
    }

    func clear() {
        SecItemDelete(query(account: nil) as CFDictionary)
        UserDefaults.standard.removeObject(forKey: Self.serverKey)
    }

    private func query(account: String?) -> [String: Any] {
        var item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        if let account { item[kSecAttrAccount as String] = account }
        return item
    }

    private func token(for account: String) -> String? {
        var item = query(account: account)
        item[kSecReturnData as String] = true
        item[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess,
            let data = result as? Data
        else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// In-memory store for tests and previews.
final class InMemoryCredentialStore: CredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var credentials: AvenCredentials?

    init(_ credentials: AvenCredentials? = nil) {
        self.credentials = credentials
    }

    func load() -> AvenCredentials? {
        lock.withLock { credentials }
    }

    func save(_ credentials: AvenCredentials) throws {
        lock.withLock { self.credentials = credentials }
    }

    func clear() {
        lock.withLock { credentials = nil }
    }
}
