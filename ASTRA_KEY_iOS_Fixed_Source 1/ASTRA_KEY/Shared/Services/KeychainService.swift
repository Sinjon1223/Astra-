import Foundation
import Security

public enum KeychainError: Error, LocalizedError, Equatable {
    case invalidData
    case unhandledError(status: OSStatus)

    public var errorDescription: String? {
        switch self {
        case .invalidData:
            return "The API key is empty. Paste the full key and try again."
        case .unhandledError(let status):
            if status == errSecMissingEntitlement {
                return "This install has no Keychain access (OSStatus \(status)) and no writable fallback storage. Reinstall ASTRA KEY with a signing method that keeps its entitlements."
            }
            return "Could not save the API key (OSStatus \(status))."
        }
    }
}

/// Where an API key ended up after `saveAPIKey`.
public enum APIKeyStorageLocation: Equatable, Sendable {
    /// Keychain access group shared by the app and the keyboard extension (best case).
    case sharedKeychain
    /// Keychain item only this process can read, plus an App Group mirror so the keyboard can read it.
    case privateKeychainWithAppGroupMirror
    /// Keychain item only this process can read, and no App Group available to mirror it.
    case privateKeychainOnly
    /// Keychain unavailable (e.g. unsigned / re-signed install); stored in protected App Group storage.
    case appGroupFile
    /// Keychain and App Group unavailable; stored in this app's own protected container only.
    case localFileOnly

    /// True when the keyboard extension can read the key.
    public var isVisibleToKeyboard: Bool {
        switch self {
        case .sharedKeychain, .privateKeychainWithAppGroupMirror, .appGroupFile: return true
        case .privateKeychainOnly, .localFileOnly: return false
        }
    }
}

/// Secure API key storage shared between the ASTRA KEY app and keyboard extension.
///
/// Strategy (each step only runs if the previous one is impossible on this install):
/// 1. iOS Keychain in the shared access group `<TeamID>.com.astrakey.shared`.
/// 2. iOS Keychain in this process's default group. Re-signed / sideloaded installs often lose the
///    shared group, so the key is then mirrored into the App Group container for the keyboard.
/// 3. Protected file in the App Group container when the Keychain itself is unavailable
///    (unsigned or fake-signed installs return errSecMissingEntitlement, -34018).
///
/// Never logs or prints stored credentials.
public final class KeychainService: KeychainStoring, @unchecked Sendable {
    public static let shared = KeychainService()

    private let service: String
    private let accessGroup: String?
    private let fileStore: ProtectedSecretFileStore
    private let lock = NSLock()
    private var cachedTeamPrefix: String??

    public init(
        service: String = AstraConstants.keychainService,
        accessGroup: String? = nil,
        fileStore: ProtectedSecretFileStore = ProtectedSecretFileStore()
    ) {
        self.service = service
        self.accessGroup = accessGroup
        self.fileStore = fileStore
    }

    // MARK: - KeychainStoring

    public func saveAPIKey(_ key: String, for provider: AIProviderType) throws {
        _ = try saveAPIKeyReportingLocation(key, for: provider)
    }

    /// Saves the key and reports where it was stored, so the app can tell the user whether the
    /// keyboard extension will be able to read it.
    @discardableResult
    public func saveAPIKeyReportingLocation(_ key: String, for provider: AIProviderType) throws -> APIKeyStorageLocation {
        let sanitized = APIKeySanitizer.sanitize(key)
        guard !sanitized.isEmpty, let data = sanitized.data(using: .utf8) else {
            throw KeychainError.invalidData
        }

        lock.lock()
        defer { lock.unlock() }

        // Remove every older copy (any access group + file mirror) so a stale key never wins.
        deleteKeychainItems(for: provider)
        fileStore.delete(account: accountName(for: provider))

        var lastStatus: OSStatus = errSecSuccess
        for group in candidateAccessGroups() {
            let status = addKeychainItem(data: data, provider: provider, accessGroup: group)
            if status == errSecSuccess {
                let storedGroup = storedAccessGroup(for: provider)
                if let storedGroup, storedGroup.hasSuffix(AstraConstants.keychainAccessGroup) {
                    return .sharedKeychain
                }
                // Stored in a group the keyboard extension may not share: mirror for the extension.
                if fileStore.write(data, account: accountName(for: provider), requireAppGroup: true) {
                    return .privateKeychainWithAppGroupMirror
                }
                return .privateKeychainOnly
            }
            lastStatus = status
        }

        // Keychain is not usable on this install: fall back to protected file storage.
        if fileStore.write(data, account: accountName(for: provider), requireAppGroup: true) {
            return .appGroupFile
        }
        if fileStore.write(data, account: accountName(for: provider), requireAppGroup: false) {
            return .localFileOnly
        }
        throw KeychainError.unhandledError(status: lastStatus)
    }

    public func loadAPIKey(for provider: AIProviderType) -> String? {
        lock.lock()
        defer { lock.unlock() }

        // A query without kSecAttrAccessGroup searches every group this process may read,
        // which covers both the shared group and the private default group.
        if let key = queryKeychain(for: provider), !key.isEmpty {
            return key
        }
        if let data = fileStore.read(account: accountName(for: provider)),
           let key = String(data: data, encoding: .utf8) {
            let sanitized = APIKeySanitizer.sanitize(key)
            return sanitized.isEmpty ? nil : sanitized
        }
        return nil
    }

    public func deleteAPIKey(for provider: AIProviderType) throws {
        lock.lock()
        defer { lock.unlock() }

        let status = deleteKeychainItems(for: provider)
        fileStore.delete(account: accountName(for: provider))

        // Missing entitlement just means nothing could have been stored in the Keychain.
        guard status == errSecSuccess || status == errSecItemNotFound || status == errSecMissingEntitlement else {
            throw KeychainError.unhandledError(status: status)
        }
    }

    public func hasAPIKey(for provider: AIProviderType) -> Bool {
        guard let key = loadAPIKey(for: provider) else { return false }
        return !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Keychain primitives

    private func accountName(for provider: AIProviderType) -> String {
        "api_key_\(provider.rawValue)"
    }

    private func baseQuery(for provider: AIProviderType) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: accountName(for: provider)
        ]
    }

    /// Access groups to try, most-shared first. `nil` means "this process's default group".
    private func candidateAccessGroups() -> [String?] {
        var groups: [String?] = []
        if let accessGroup, !accessGroup.isEmpty {
            groups.append(accessGroup)
        }
        if let prefix = teamPrefix() {
            let shared = "\(prefix).\(AstraConstants.keychainAccessGroup)"
            if !groups.contains(shared) { groups.append(shared) }
        }
        groups.append(nil)
        return groups
    }

    private func addKeychainItem(data: Data, provider: AIProviderType, accessGroup: String?) -> OSStatus {
        var query = baseQuery(for: provider)
        query[kSecValueData as String] = data
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        if let accessGroup {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        var status = SecItemAdd(query as CFDictionary, nil)
        if status == errSecDuplicateItem {
            var match = baseQuery(for: provider)
            if let accessGroup {
                match[kSecAttrAccessGroup as String] = accessGroup
            }
            let update: [String: Any] = [
                kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            ]
            status = SecItemUpdate(match as CFDictionary, update as CFDictionary)
        }
        return status
    }

    @discardableResult
    private func deleteKeychainItems(for provider: AIProviderType) -> OSStatus {
        // Without an access group, SecItemDelete removes matching items from every readable group.
        SecItemDelete(baseQuery(for: provider) as CFDictionary)
    }

    private func queryKeychain(for provider: AIProviderType) -> String? {
        var query = baseQuery(for: provider)
        query[kSecReturnData as String] = kCFBooleanTrue
        query[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess,
              let data = result as? Data,
              let value = String(data: data, encoding: .utf8) else {
            return nil
        }
        let sanitized = APIKeySanitizer.sanitize(value)
        return sanitized.isEmpty ? nil : sanitized
    }

    private func storedAccessGroup(for provider: AIProviderType) -> String? {
        var query = baseQuery(for: provider)
        query[kSecReturnAttributes as String] = kCFBooleanTrue
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let attributes = result as? [String: Any] else {
            return nil
        }
        return attributes[kSecAttrAccessGroup as String] as? String
    }

    /// Resolves the signing Team ID prefix at runtime (it changes when the IPA is re-signed),
    /// by reading the access group the system assigns to a probe item.
    private func teamPrefix() -> String? {
        if let cachedTeamPrefix { return cachedTeamPrefix }

        let probe: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "\(service).probe",
            kSecAttrAccount as String: "team_prefix_probe"
        ]
        var lookup = probe
        lookup[kSecReturnAttributes as String] = kCFBooleanTrue
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne

        var result: AnyObject?
        var status = SecItemCopyMatching(lookup as CFDictionary, &result)
        if status == errSecItemNotFound {
            var add = probe
            add[kSecValueData as String] = Data("1".utf8)
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            add[kSecReturnAttributes as String] = kCFBooleanTrue
            status = SecItemAdd(add as CFDictionary, &result)
        }

        var prefix: String?
        if status == errSecSuccess,
           let attributes = result as? [String: Any],
           let group = attributes[kSecAttrAccessGroup as String] as? String,
           let dot = group.firstIndex(of: ".") {
            let candidate = String(group[..<dot])
            // Apple Team IDs / App ID prefixes are 10 uppercase alphanumerics.
            if candidate.count == 10, candidate.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }) {
                prefix = candidate
            }
        }
        cachedTeamPrefix = .some(prefix)
        return prefix
    }
}

/// Small protected-file store used only when the Keychain cannot be shared or used.
/// Files live in the App Group container (readable by the app and keyboard extension only),
/// are excluded from backups, and use `completeUntilFirstUserAuthentication` data protection,
/// matching the Keychain's `AfterFirstUnlockThisDeviceOnly` policy.
public struct ProtectedSecretFileStore: Sendable {
    private let appGroupID: String
    private let folderName = "AstraKeySecure"

    public init(appGroupID: String = AstraConstants.appGroupID) {
        self.appGroupID = appGroupID
    }

    private func appGroupDirectory() -> URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: appGroupID)?
            .appendingPathComponent("Library/Application Support/\(folderName)", isDirectory: true)
    }

    private func localDirectory() -> URL? {
        FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)
            .first?
            .appendingPathComponent(folderName, isDirectory: true)
    }

    private func fileName(for account: String) -> String {
        "\(account).secret"
    }

    @discardableResult
    public func write(_ data: Data, account: String, requireAppGroup: Bool) -> Bool {
        guard var directory = requireAppGroup ? appGroupDirectory() : localDirectory() else { return false }
        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication]
            )
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? directory.setResourceValues(values)

            var url = directory.appendingPathComponent(fileName(for: account))
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            try? url.setResourceValues(values)
            return true
        } catch {
            return false
        }
    }

    public func read(account: String) -> Data? {
        for directory in [appGroupDirectory(), localDirectory()].compactMap({ $0 }) {
            let url = directory.appendingPathComponent(fileName(for: account))
            if let data = try? Data(contentsOf: url), !data.isEmpty {
                return data
            }
        }
        return nil
    }

    public func delete(account: String) {
        for directory in [appGroupDirectory(), localDirectory()].compactMap({ $0 }) {
            let url = directory.appendingPathComponent(fileName(for: account))
            try? FileManager.default.removeItem(at: url)
        }
    }
}
