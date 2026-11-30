import Testing
@testable import DecktopCore

@Suite("FingerprintTrust")
struct FingerprintTrustTests {
    @Test("First-seen fingerprint normalizes case")
    func firstSeenNormalizes() {
        let result = FingerprintTrust.evaluate(saved: nil, presented: "  AABBCC1122  ")
        #expect(result == .firstSeen(normalized: "aabbcc1122"))
    }

    @Test("Matching fingerprint returns unchanged")
    func unchangedFingerprint() {
        let result = FingerprintTrust.evaluate(saved: "aabbcc1122", presented: "AABBCC1122")
        #expect(result == .unchanged)
    }

    @Test("Rotated fingerprint or explicit mismatch reports changed")
    func rotatedOrMismatchedFingerprint() {
        let rotated = FingerprintTrust.evaluate(saved: "aabbcc1122", presented: "ddeeff3344")
        #expect(rotated == .changed(previous: "aabbcc1122", normalized: "ddeeff3344"))

        let forcedMismatch = FingerprintTrust.evaluate(
            saved: "aabbcc1122",
            presented: "aabbcc1122",
            reportedMismatch: true
        )
        #expect(forcedMismatch == .changed(previous: "aabbcc1122", normalized: "aabbcc1122"))
    }
}
