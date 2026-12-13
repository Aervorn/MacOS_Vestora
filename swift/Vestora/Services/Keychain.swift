import Foundation
import Security

/// Stockage des clés d'API dans le trousseau macOS.
///
/// Avec la signature locale (« Sign to Run Locally »), macOS peut redemander l'autorisation
/// d'accès au trousseau après une recompilation : il suffit de cliquer sur « Toujours autoriser ».
enum Keychain {
    private static let service = "io.github.aervorn.vestora"

    enum Account {
        static let twelveData = "twelvedata-api-key"
        static let backupPassword = "backup-password"
    }

    static func read(_ account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        let value = String(data: data, encoding: .utf8)
        return value?.isEmpty == true ? nil : value
    }

    /// Enregistre la valeur, ou l'efface si elle est vide.
    /// `trimming: false` pour un mot de passe, où les espaces comptent.
    @discardableResult
    static func save(_ value: String, account: String, trimming: Bool = true) -> Bool {
        delete(account)
        let trimmed = trimming ? value.trimmingCharacters(in: .whitespacesAndNewlines) : value
        guard !trimmed.isEmpty else { return true }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: Data(trimmed.utf8),
        ]
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    @discardableResult
    static func delete(_ account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
