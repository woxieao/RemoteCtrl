import Foundation
import Testing
@testable import DecktopCore

@Suite("OpenSSHEd25519KeyParser")
struct OpenSSHEd25519KeyParserTests {
    private static let validUnencryptedEd25519 = """
    -----BEGIN OPENSSH PRIVATE KEY-----
    b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAMwAAAAtzc2gtZW
    QyNTUxOQAAACD98hKYW7kJLCfcGqdtE0wGxyeC2uB9DVT/KOZ6AEwF1wAAAJDpmKrK6Ziq
    ygAAAAtzc2gtZWQyNTUxOQAAACD98hKYW7kJLCfcGqdtE0wGxyeC2uB9DVT/KOZ6AEwF1w
    AAAEBdFz9S/6zIwthc5imEUBq8kk6sZ2MNYYpcRR/qhZqG2P3yEphbuQksJ9wap20TTAbH
    J4La4H0NVP8o5noATAXXAAAADHRlc3RAZGVja3RvcAE=
    -----END OPENSSH PRIVATE KEY-----
    """

    private static let encryptedEd25519 = """
    -----BEGIN OPENSSH PRIVATE KEY-----
    b3BlbnNzaC1rZXktdjEAAAAACmFlczI1Ni1jdHIAAAAGYmNyeXB0AAAAGAAAABB+PzlQWs
    hgbVkjwsTEiD8vAAAAGAAAAAEAAAAzAAAAC3NzaC1lZDI1NTE5AAAAIKy0EhVMZm20ZbiY
    6Ku1z16NvxL2+p4vX0thi9eFKNhQAAAAkDAM3Nx6lgiLu01H4OqPXjheWJzO3nooKIVu3T
    OKdwljgx6TSXB8tjwS7KcKONOgnHeMacRrB5R0momS2V6kujZnrCt6NUAUN+7CIPJAP1ES
    dlP8cgTNFhwWV5oIeXFLUuFHzVzS0AjBxaY2H0LwhZV28hORaSs5WHDX8IkvAwwl7gihVn
    LfttzVY+m4zZZfKg==
    -----END OPENSSH PRIVATE KEY-----
    """

    private static let ecdsaP256Key = """
    -----BEGIN OPENSSH PRIVATE KEY-----
    b3BlbnNzaC1rZXktdjEAAAAABG5vbmUAAAAEbm9uZQAAAAAAAAABAAAAaAAAABNlY2RzYS
    1zaGEyLW5pc3RwMjU2AAAACG5pc3RwMjU2AAAAQQSFlj+r2i7pCKvmBr3KEUtcwRG8RY8k
    UrkaGEaa1q9FR1Wxl2gwQZrCoLrt7OCrC9jqywejfSaYUV2aX5UU76DyAAAAqAXbZ8UF22
    fFAAAAE2VjZHNhLXNoYTItbmlzdHAyNTYAAAAIbmlzdHAyNTYAAABBBIWWP6vaLukIq+YG
    vcoRS1zBEbxFjyRSuRoYRprWr0VHVbGXaDBBmsKguu3s4KsL2OrLB6N9JphRXZpflRTvoP
    IAAAAhAOuoq9bdQvh5D/dtEpPlqdAWgUo4feF9PQHQGuH6kjlsAAAADWVjZHNhQGRlY2t0
    b3ABAg==
    -----END OPENSSH PRIVATE KEY-----
    """

    @Test("Extracts exact 32-byte seed from ssh-keygen unencrypted Ed25519 private key")
    func parsesValidEd25519Seed() throws {
        let seed = try OpenSSHEd25519KeyParser.parseSeed(from: Self.validUnencryptedEd25519)
        #expect(seed.count == 32)
        let hex = seed.map { String(format: "%02x", $0) }.joined()
        #expect(hex == "5d173f52ffacc8c2d85ce62984501abc924eac67630d618a5c451fea859a86d8")
    }

    @Test("Passphrase-encrypted OpenSSH private key fails with encryptedKeyUnsupported")
    func rejectsPassphraseEncryptedKey() {
        #expect(throws: OpenSSHKeyError.encryptedKeyUnsupported) {
            _ = try OpenSSHEd25519KeyParser.parseSeed(from: Self.encryptedEd25519)
        }
    }

    @Test("Non-Ed25519 OpenSSH private key fails with unsupportedAlgorithm")
    func rejectsNonEd25519Algorithm() {
        #expect(throws: OpenSSHKeyError.unsupportedAlgorithm("ecdsa-sha2-nistp256")) {
            _ = try OpenSSHEd25519KeyParser.parseSeed(from: Self.ecdsaP256Key)
        }
    }

    @Test("Truncated or non-OpenSSH PEM inputs fail with explicit errors")
    func rejectsTruncatedAndLegacyPEM() {
        let truncated = """
        -----BEGIN OPENSSH PRIVATE KEY-----
        b3BlbnNzaC1rZXktdjEAAAAABG5vbmU=
        -----END OPENSSH PRIVATE KEY-----
        """
        #expect(throws: OpenSSHKeyError.corruptedKeyData) {
            _ = try OpenSSHEd25519KeyParser.parseSeed(from: truncated)
        }

        let rsaHeader = """
        -----BEGIN RSA PRIVATE KEY-----
        MIIEowIBAAKCAQEA
        -----END RSA PRIVATE KEY-----
        """
        #expect(throws: OpenSSHKeyError.unsupportedKeyFormat) {
            _ = try OpenSSHEd25519KeyParser.parseSeed(from: rsaHeader)
        }
    }
}
