import Foundation

/// Typed session disconnect/failure cause shared across RDP, RFB (VNC/ARD), and SSH engines.
public enum SessionError: Error, Hashable, Sendable {
    case authenticationFailed(String)
    case network(String)
    case protocolError(code: Int, message: String)
    case remoteClosed(String)

    public var message: String {
        switch self {
        case let .authenticationFailed(msg),
             let .network(msg),
             let .protocolError(_, msg),
             let .remoteClosed(msg):
            msg
        }
    }

    public var isAuthenticationFailure: Bool {
        if case .authenticationFailed = self { return true }
        return false
    }

    /// Maps FreeRDP 3 `freerdp_get_last_error` codes (`include/freerdp/error.h`) into `SessionError`.
    public static func fromFreeRDP(code: UInt32, message: String?) -> SessionError? {
        if (code == 0 || code == 0xFFFF_FFFF) && message == nil {
            return nil
        }
        let desc = message ?? "RDP 连接断开"

        switch code {
        // ERRINFO graceful / peer session termination (0x0001_xxxx)
        case 0, 0xFFFF_FFFF,
             0x0001_0001, // RPC_INITIATED_DISCONNECT
             0x0001_0002, // RPC_INITIATED_LOGOFF
             0x0001_0003, // IDLE_TIMEOUT
             0x0001_0005, // DISCONNECTED_BY_OTHER_CONNECTION
             0x0001_000B, // RPC_INITIATED_DISCONNECT_BY_USER
             0x0001_000C, // LOGOFF_BY_USER
             0x0001_1196: // PEER_DISCONNECTED
            return .remoteClosed(desc)

        // ERRINFO / ERRCONNECT authentication & account rejections
        case 0x0001_0007, // SERVER_DENIED_CONNECTION
             0x0001_0009, // SERVER_INSUFFICIENT_PRIVILEGES
             0x0001_000A, // SERVER_FRESH_CREDENTIALS_REQUIRED
             0x0002_0009, // AUTHENTICATION_FAILED
             0x0002_000A, // INSUFFICIENT_PRIVILEGES
             0x0002_000E, // PASSWORD_EXPIRED
             0x0002_000F, // PASSWORD_CERTAINLY_EXPIRED
             0x0002_0010, // CLIENT_REVOKED
             0x0002_0012, // ACCOUNT_DISABLED
             0x0002_0013, // PASSWORD_MUST_CHANGE
             0x0002_0014, // LOGON_FAILURE
             0x0002_0015, // WRONG_PASSWORD
             0x0002_0016, // ACCESS_DENIED
             0x0002_0017, // ACCOUNT_RESTRICTION
             0x0002_0018, // ACCOUNT_LOCKED_OUT
             0x0002_0019, // ACCOUNT_EXPIRED
             0x0002_001A, // LOGON_TYPE_NOT_GRANTED
             0x0002_001B, // NO_OR_MISSING_CREDENTIALS
             0x0002_001F: // NTLM_BLOCKED
            return .authenticationFailed(desc)

        // ERRCONNECT transport / DNS / TLS / reachability failures
        case 0x0002_0004, // DNS_ERROR
             0x0002_0005, // DNS_NAME_NOT_FOUND
             0x0002_0006, // CONNECT_FAILED
             0x0002_0008, // TLS_CONNECT_FAILED
             0x0002_000C, // SECURITY_NEGO_CONNECT_FAILED
             0x0002_000D, // CONNECT_TRANSPORT_FAILED
             0x0002_0011, // KDC_UNREACHABLE
             0x0002_001C, // ACTIVATION_TIMEOUT
             0x0002_001D: // TARGET_BOOTING
            return .network(desc)

        default:
            return .protocolError(code: Int(code), message: desc)
        }
    }
}
