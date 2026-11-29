import Foundation
import Security

public enum KeychainStore {
    private static let passwordService = "com.remotectrl.duordp.password"
    private static let sshKeyService = "com.remotectrl.duordp.sshkey"
    private static let certService = "com.remotectrl.duordp.cert-tofu"

    public static func savePassword(_ password: String, for hostID: UUID) {
        saveString(password, service: passwordService, account: hostID.uuidString)
    }

    public static func loadPassword(for hostID: UUID) -> String {
        loadString(service: passwordService, account: hostID.uuidString) ?? ""
    }

    public static func deletePassword(for hostID: UUID) {
        deleteItem(service: passwordService, account: hostID.uuidString)
    }

    public static func saveSSHPrivateKey(_ pem: String, for hostID: UUID) {
        if pem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            deleteItem(service: sshKeyService, account: hostID.uuidString)
        } else {
            saveString(pem, service: sshKeyService, account: hostID.uuidString)
        }
    }

    public static func loadSSHPrivateKey(for hostID: UUID) -> String {
        loadString(service: sshKeyService, account: hostID.uuidString) ?? ""
    }

    public static func deleteSSHPrivateKey(for hostID: UUID) {
        deleteItem(service: sshKeyService, account: hostID.uuidString)
    }

    public static func trustedFingerprint(for endpointKey: String) -> String? {
        loadString(service: certService, account: endpointKey.lowercased())
    }

    public static func trustFingerprint(_ sha256: String, for endpointKey: String) {
        saveString(sha256.lowercased(), service: certService, account: endpointKey.lowercased())
    }

    public static func revokeFingerprint(for endpointKey: String) {
        deleteItem(service: certService, account: endpointKey.lowercased())
    }

    private static func saveString(_ value: String, service: String, account: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]

        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var newItem = query
            newItem[kSecValueData as String] = data
            newItem[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(newItem as CFDictionary, nil)
        }
    }

    private static func loadString(service: String, account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]

        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private static func deleteItem(service: String, account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}
