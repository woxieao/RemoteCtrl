import Foundation

public enum FingerprintDisposition: Hashable, Sendable {
    case firstSeen(normalized: String)
    case unchanged
    case changed(previous: String, normalized: String)
}

/// Shared Trust-On-First-Use (TOFU) host key / certificate fingerprint evaluator used by both RDP and SSH.
/// Auto-trusts on first sight and auto-updates on rotation while distinguishing outcomes for diagnostic logging.
public enum FingerprintTrust {
    public static func evaluate(
        saved: String?,
        presented: String,
        reportedMismatch: Bool = false
    ) -> FingerprintDisposition {
        let normalized = presented.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard let savedRaw = saved?.trimmingCharacters(in: .whitespacesAndNewlines),
              !savedRaw.isEmpty else {
            return .firstSeen(normalized: normalized)
        }
        let normalizedSaved = savedRaw.lowercased()
        if normalizedSaved == normalized && !reportedMismatch {
            return .unchanged
        }
        return .changed(previous: normalizedSaved, normalized: normalized)
    }
}
