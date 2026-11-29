import Foundation
import Observation

@MainActor
@Observable
public final class HostStore {
    public private(set) var hosts: [HostProfile] = []
    private static let storageKey = "duordp.hosts.v2"

    public init() {
        load()
    }

    public func upsert(_ profile: HostProfile, password: String?, sshPrivateKey: String? = nil) {
        if let idx = hosts.firstIndex(where: { $0.id == profile.id }) {
            hosts[idx] = profile
        } else {
            hosts.append(profile)
        }
        if let password {
            KeychainStore.savePassword(password, for: profile.id)
        }
        if let sshPrivateKey {
            KeychainStore.saveSSHPrivateKey(sshPrivateKey, for: profile.id)
        }
        persist()
    }

    public func delete(_ profile: HostProfile) {
        hosts.removeAll { $0.id == profile.id }
        KeychainStore.deletePassword(for: profile.id)
        KeychainStore.deleteSSHPrivateKey(for: profile.id)
        persist()
    }

    public func credentials(for profile: HostProfile) -> ConnectionCredentials {
        let pwd = KeychainStore.loadPassword(for: profile.id)
        let key = profile.protocolKind == .ssh ? KeychainStore.loadSSHPrivateKey(for: profile.id) : nil
        return ConnectionCredentials(
            username: profile.username,
            password: pwd,
            domain: profile.domain,
            sshPrivateKeyPEM: (key?.isEmpty == false) ? key : nil
        )
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Self.storageKey) else { return }
        if let decoded = try? JSONDecoder().decode([HostProfile].self, from: data) {
            hosts = decoded
        }
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(hosts) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
