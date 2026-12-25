import Foundation
#if canImport(Security)
import Security
#endif

/// Where keys live. Nothing else in Hive writes one down.
public protocol SecretStore: Sendable {
    /// Whether there is one, without reading it.
    func has(_ name: String) -> Bool
    func read(_ name: String) throws -> String?
    func write(_ value: String, for name: String) throws
    func delete(_ name: String) throws
}

#if canImport(Security)
/// The login Keychain. An item stays on this Mac, isn't synced and can be read only while the Mac is unlocked.
public struct Keychain: SecretStore {
    let service: String
    public init(service: String = "Hive Terminal provider keys") { self.service = service }
    private func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: name]
    }
    private func check(_ s: OSStatus) throws {
        guard s == errSecSuccess else { throw HiveError.unavailable("the Keychain (\(SecCopyErrorMessageString(s, nil) as String? ?? "error \(s)"))") }
    }
    public func has(_ name: String) -> Bool {
        var q = query(name); q[kSecReturnAttributes as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        return SecItemCopyMatching(q as CFDictionary, nil) == errSecSuccess
    }
    public func read(_ name: String) throws -> String? {
        var q = query(name); q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var found: CFTypeRef?
        let s = SecItemCopyMatching(q as CFDictionary, &found)
        if s == errSecItemNotFound { return nil }
        try check(s)
        return (found as? Data).flatMap { String(data: $0, encoding: .utf8) }
    }
    public func write(_ value: String, for name: String) throws {
        let new: [String: Any] = [kSecValueData as String: Data(value.utf8), kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let s = SecItemUpdate(query(name) as CFDictionary, new as CFDictionary)
        if s == errSecItemNotFound { try check(SecItemAdd(query(name).merging(new) { $1 } as CFDictionary, nil)) } else { try check(s) }
    }
    public func delete(_ name: String) throws {
        let s = SecItemDelete(query(name) as CFDictionary)
        if s != errSecItemNotFound { try check(s) }
    }
}
#endif

/// For computers without a Keychain. It keeps nothing and refuses to try.
public struct NoSecretStore: SecretStore {
    public init() {}
    public func has(_ name: String) -> Bool { false }
    public func read(_ name: String) -> String? { nil }
    public func write(_ value: String, for name: String) throws { throw HiveError.unavailable("a Keychain. Keys are saved only on a Mac") }
    public func delete(_ name: String) {}
}

public struct ProviderSettings: Codable, Equatable, Sendable {
    public var model: String?
    /// Tokens you have allowed and that aren't used yet. Zero until you approve some, and then nothing is sent.
    public var allowance = 0
    public init() {}
}

/// One provider's settings, key and allowance, shared by the app and the `hive` command. The key is never in the settings file.
public struct ProviderAccount: Sendable {
    public enum KeySource: Equatable, Sendable { case keychain, environment(String), missing }
    public let id: String
    let folder: URL, variables: [String], environment: [String: String], secrets: any SecretStore

    /// `variables` are the environment variables that the provider documents for its key. A saved key comes first.
    public init(id: String, home: URL, variables: [String], environment: [String: String], secrets: any SecretStore) {
        self.id = id; folder = home.appendingPathComponent("providers", isDirectory: true); self.variables = variables; self.environment = environment; self.secrets = secrets
    }
    public static var standardSecrets: any SecretStore {
        #if canImport(Security)
        Keychain()
        #else
        NoSecretStore()
        #endif
    }

    private var variable: String? { variables.first { !(environment[$0] ?? "").isEmpty } }
    public var source: KeySource { secrets.has(id) ? .keychain : variable.map(KeySource.environment) ?? .missing }
    func key() throws -> String? { try secrets.read(id) ?? variable.flatMap { environment[$0] } }
    public func save(key: String) throws {
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        // It goes into a header, so a line break or a stray word must not get through.
        guard k.count >= 20, k.count <= 400, k.unicodeScalars.allSatisfy({ $0.value > 0x20 && $0.value < 0x7F }) else { throw HiveError.invalidInput("API key") }
        try secrets.write(k, for: id)
    }
    /// Forgets the key and the allowance. The key stays valid at the provider until you revoke it there.
    public func disconnect() throws { try secrets.delete(id); try update { $0.allowance = 0 } }

    // MARK: Settings and allowance

    private var file: URL { folder.appendingPathComponent(id + ".json") }
    public var settings: ProviderSettings { (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(ProviderSettings.self, from: $0) } ?? ProviderSettings() }

    /// Read, changed and written under a lock, because the app and the command can both be running.
    @discardableResult
    public func update<T>(_ change: (inout ProviderSettings) throws -> T) throws -> T {
        try PrivateFile.ensureDirectory(folder)
        let lock = open(folder.appendingPathComponent(id + ".lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard lock >= 0 else { throw HiveError.unavailable("the settings folder") }
        // Unlocked by name, not only closed: a program that is starting right now can still hold a copy.
        defer { flock(lock, LOCK_UN); close(lock) }
        guard flock(lock, LOCK_EX) == 0 else { throw HiveError.unavailable("the settings file") }
        // A damaged file must stop here. Read as empty, it would lose the model, and written back, the evidence.
        var s = ProviderSettings()
        if let data = try? Data(contentsOf: file) { s = try JSONDecoder().decode(ProviderSettings.self, from: data) }
        let result = try change(&s)
        try PrivateFile.write(JSONEncoder().encode(s), to: file)
        return result
    }
    /// Your approval for that many more tokens.
    public func approve(tokens: Int) throws {
        guard (1...1_000_000_000).contains(tokens) else { throw HiveError.invalidInput("number of tokens") }
        try update { $0.allowance = max(0, $0.allowance) + tokens }
    }
    public func revokeApproval() throws { try update { $0.allowance = 0 } }

    /// Takes the most a request may use before it's sent. If Hive stops in the middle, the tokens stay taken.
    func reserve(_ tokens: Int) throws {
        let left: Int? = try update { s in
            guard s.allowance >= tokens else { return s.allowance }
            s.allowance -= tokens; return nil
        }
        if let left {
            throw AgentFailure(.needsApproval, "This request may use up to \(tokens) tokens and \(max(0, left)) are approved. It may be billed to your API key, so nothing was sent.")
        }
    }
    /// Puts back what wasn't used. More than was reserved is taken off too, so the next request sees it.
    func settle(reserved: Int, used: Int) { try? update { $0.allowance += reserved - used } }
}
