import Testing
@testable import DecktopCore

@Suite("ResolutionPolicy")
struct ResolutionPolicyTests {
    @Test("Desired dimensions align to 4-pixel boundaries and lock DPI by device size")
    func fourPixelAlignmentAndDPILock() {
        let phone = ResolutionPolicy.desiredResolution(
            viewportWidth: 393,
            viewportHeight: 653,
            displayScale: 3.0
        )
        #expect(phone.scaleFactor == 150)
        #expect(phone.width % 4 == 0)
        #expect(phone.height % 4 == 0)

        let ipad = ResolutionPolicy.desiredResolution(
            viewportWidth: 1024,
            viewportHeight: 1366,
            displayScale: 2.0
        )
        #expect(ipad.scaleFactor == 125)
        #expect(ipad.width % 4 == 0)
        #expect(ipad.height % 4 == 0)
    }

    @Test("Ultra-wide landscape split boosts short edge to >= 900px at 150% DPI")
    func ultraWideShortEdgeBoost() {
        let target = ResolutionPolicy.desiredResolution(
            viewportWidth: 844,
            viewportHeight: 340,
            displayScale: 2.0,
            lockedScaleFactor: 150
        )
        #expect(min(target.width, target.height) >= 900)
        #expect(target.width % 4 == 0)
        #expect(target.height % 4 == 0)
    }

    @Test("Long edge clamps into 1280...3072 range")
    func longEdgeClamping() {
        let tiny = ResolutionPolicy.desiredResolution(
            viewportWidth: 480,
            viewportHeight: 360,
            displayScale: 1.0,
            lockedScaleFactor: 125
        )
        #expect(max(tiny.width, tiny.height) == 1280)

        let huge = ResolutionPolicy.desiredResolution(
            viewportWidth: 2200,
            viewportHeight: 1400,
            displayScale: 2.0,
            lockedScaleFactor: 125
        )
        #expect(max(huge.width, huge.height) == 3072)
    }
}
