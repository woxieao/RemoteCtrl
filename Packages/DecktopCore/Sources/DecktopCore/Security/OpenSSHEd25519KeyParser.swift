import Foundation

public enum OpenSSHKeyError: Error, Hashable, Sendable {
    case emptyInput
    case encryptedKeyUnsupported
    case unsupportedKeyFormat
    case unsupportedAlgorithm(String)
    case corruptedKeyData

    public var localizedSummary: String {
        switch self {
        case .emptyInput:
            "未提供 SSH 私钥内容"
        case .encryptedKeyUnsupported:
            "暂不支持带口令加密的 SSH 私钥，请使用无口令 Ed25519 私钥"
        case .unsupportedKeyFormat:
            "私钥格式不受支持，请粘贴 -----BEGIN OPENSSH PRIVATE KEY----- 格式的 Ed25519 私钥"
        case let .unsupportedAlgorithm(alg):
            "不支持的 SSH 私钥算法 (\(alg))，仅支持 ssh-ed25519"
        case .corruptedKeyData:
            "SSH 私钥内容已损坏或不完整"
        }
    }
}

/// Parses unencrypted OpenSSH (`openssh-key-v1`) Ed25519 private keys into their raw 32-byte seed.
public enum OpenSSHEd25519KeyParser {
    private static let beginMarker = "-----BEGIN OPENSSH PRIVATE KEY-----"
    private static let endMarker = "-----END OPENSSH PRIVATE KEY-----"
    private static let magicBytes = Array("openssh-key-v1\0".utf8)

    public static func parseSeed(from pemText: String) throws -> Data {
        let trimmed = pemText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw OpenSSHKeyError.emptyInput
        }
        if trimmed.contains("-----BEGIN ENCRYPTED PRIVATE KEY-----") || trimmed.contains("Proc-Type: 4,ENCRYPTED") {
            throw OpenSSHKeyError.encryptedKeyUnsupported
        }
        guard let beginRange = trimmed.range(of: beginMarker),
              let endRange = trimmed.range(of: endMarker),
              beginRange.upperBound <= endRange.lowerBound else {
            throw OpenSSHKeyError.unsupportedKeyFormat
        }

        let bodySlice = trimmed[beginRange.upperBound..<endRange.lowerBound]
        let compactBase64 = String(bodySlice.unicodeScalars.filter { scalar in
            scalar != " " && scalar != "\n" && scalar != "\r" && scalar != "\t"
        })
        guard !compactBase64.isEmpty, let decoded = Data(base64Encoded: compactBase64) else {
            throw OpenSSHKeyError.corruptedKeyData
        }

        var cursor = ByteCursor(data: decoded)
        let magic = try cursor.readBytes(count: magicBytes.count)
        guard Array(magic) == magicBytes else {
            throw OpenSSHKeyError.corruptedKeyData
        }

        let cipherName = try cursor.readSSHStringUTF8()
        let kdfName = try cursor.readSSHStringUTF8()
        if cipherName != "none" || kdfName != "none" {
            throw OpenSSHKeyError.encryptedKeyUnsupported
        }

        _ = try cursor.readSSHString() // kdf options
        let keyCount = try cursor.readUInt32BE()
        guard keyCount == 1 else {
            throw OpenSSHKeyError.corruptedKeyData
        }

        _ = try cursor.readSSHString() // outer public key 1
        let privateSection = try cursor.readSSHString()

        var privCursor = ByteCursor(data: privateSection)
        let check1 = try privCursor.readUInt32BE()
        let check2 = try privCursor.readUInt32BE()
        guard check1 == check2 else {
            throw OpenSSHKeyError.corruptedKeyData
        }

        let keyType = try privCursor.readSSHStringUTF8()
        guard keyType == "ssh-ed25519" else {
            throw OpenSSHKeyError.unsupportedAlgorithm(keyType)
        }

        let publicKey = try privCursor.readSSHString()
        let privateKey = try privCursor.readSSHString()
        guard publicKey.count == 32,
              privateKey.count == 64,
              Data(privateKey.suffix(32)) == publicKey else {
            throw OpenSSHKeyError.corruptedKeyData
        }

        return Data(privateKey.prefix(32))
    }

    private struct ByteCursor {
        let bytes: [UInt8]
        var offset: Int = 0

        init(data: Data) {
            self.bytes = Array(data)
        }

        mutating func readBytes(count: Int) throws -> Data {
            guard count >= 0, offset + count <= bytes.count else {
                throw OpenSSHKeyError.corruptedKeyData
            }
            let slice = bytes[offset..<(offset + count)]
            offset += count
            return Data(slice)
        }

        mutating func readUInt32BE() throws -> UInt32 {
            let raw = try readBytes(count: 4)
            let b = Array(raw)
            return (UInt32(b[0]) << 24)
                | (UInt32(b[1]) << 16)
                | (UInt32(b[2]) << 8)
                | UInt32(b[3])
        }

        mutating func readSSHString() throws -> Data {
            let length = Int(try readUInt32BE())
            return try readBytes(count: length)
        }

        mutating func readSSHStringUTF8() throws -> String {
            let data = try readSSHString()
            guard let string = String(data: data, encoding: .utf8) else {
                throw OpenSSHKeyError.corruptedKeyData
            }
            return string
        }
    }
}
