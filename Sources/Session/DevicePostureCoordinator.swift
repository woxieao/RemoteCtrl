import CoreGraphics
import Foundation
import Observation
import SwiftUI

public struct PostureSplitMetrics: Equatable, Sendable {
    public let isDocked: Bool
    public let topHeight: CGFloat
    public let hingeGap: CGFloat
    public let bottomHeight: CGFloat

    public init(isDocked: Bool, topHeight: CGFloat, hingeGap: CGFloat, bottomHeight: CGFloat) {
        self.isDocked = isDocked
        self.topHeight = topHeight
        self.hingeGap = hingeGap
        self.bottomHeight = bottomHeight
    }
}

@MainActor
@Observable
public final class DevicePostureCoordinator {
    private var hingeStatus: DuoHingeStatus? = nil
    public private(set) var hingeAngleDegrees: Double? = nil
    private var divisionRegions: [CGRect] = []
    /// Cached physical hinge gap height once observed from `reservedRegions(.division)` so subsequent
    /// folds compute the exact final viewport height on the first frame without a double resize.
    private var cachedHorizontalHingeGap: CGFloat = 0

    /// User-toggled bottom input deck on flat displays, outer screen, or standard iPhones.
    public private(set) var consoleDrawerExpanded: Bool = false

    public private(set) var layoutProfile: AdaptiveLayoutProfile = AdaptiveLayoutProfile(
        formFactor: .phoneStandardPortrait,
        consolePlacement: .floatingCompactPill,
        containerSize: CGSize(width: 393, height: 852),
        safeAreaInsets: EdgeInsets(),
        bottomConsoleHeightRatio: 0.44
    )

    private var lastContainerSize: CGSize = CGSize(width: 393, height: 852)
    private var lastSafeInsets: EdgeInsets = EdgeInsets()
    private var lastHClass: UserInterfaceSizeClass? = .compact
    private var lastVClass: UserInterfaceSizeClass? = .regular

    public init() {}

    public func updateGeometry(
        containerSize: CGSize,
        safeAreaInsets: EdgeInsets,
        horizontalSizeClass: UserInterfaceSizeClass?,
        verticalSizeClass: UserInterfaceSizeClass?,
        divisions: [CGRect]
    ) {
        lastContainerSize = containerSize
        lastSafeInsets = safeAreaInsets
        lastHClass = horizontalSizeClass
        lastVClass = verticalSizeClass
        divisionRegions = divisions
        if let horizontalHinge = Self.horizontalHinge(in: divisions, containerHeight: containerSize.height),
           horizontalHinge.height > 2 {
            cachedHorizontalHingeGap = horizontalHinge.height
        }
        recomputeLayout()
    }

    public func splitMetrics(for containerSize: CGSize, divisions: [CGRect]) -> PostureSplitMetrics {
        let layout = layoutProfile
        guard layout.isConsoleDocked else {
            return PostureSplitMetrics(isDocked: false, topHeight: containerSize.height, hingeGap: 0, bottomHeight: 0)
        }

        let totalH = max(1, containerSize.height)
        if let hinge = Self.horizontalHinge(in: divisions, containerHeight: totalH) {
            let topH = max(120, hinge.minY)
            let gap = max(0, hinge.height)
            let bottomH = max(180, totalH - topH - gap)
            return PostureSplitMetrics(isDocked: true, topHeight: topH, hingeGap: gap, bottomHeight: bottomH)
        }

        if layout.consolePlacement == .nativeFoldSplit {
            let gap = cachedHorizontalHingeGap
            let half = max(120, (totalH - gap) * 0.5)
            return PostureSplitMetrics(
                isDocked: true,
                topHeight: half,
                hingeGap: gap,
                bottomHeight: max(180, totalH - half - gap)
            )
        }

        let bottomH = max(240, totalH * layout.bottomConsoleHeightRatio)
        let topH = max(120, totalH - bottomH)
        return PostureSplitMetrics(isDocked: true, topHeight: topH, hingeGap: 0, bottomHeight: bottomH)
    }

    @available(iOS 27.1, *)
    public func updateHinge(_ hinge: DeviceHinge?) {
        guard let hinge else {
            hingeStatus = nil
            hingeAngleDegrees = nil
            recomputeLayout()
            return
        }

        hingeAngleDegrees = hinge.angle.degrees

        let mapped: DuoHingeStatus = switch hinge.status {
        case .closed: .closed
        case .partiallyOpen: .partiallyOpen
        case .fullyOpen: .fullyOpen
        default: .fullyOpen
        }

        if mapped != hingeStatus {
            hingeStatus = mapped
            DiagnosticLog.shared.log(
                .info,
                category: "Layout",
                "铰链状态 -> \(mapped.rawValue) (\(String(format: "%.1f", hinge.angle.degrees))°)"
            )
        }
        recomputeLayout()
    }

    public func toggleConsoleDrawer() {
        consoleDrawerExpanded.toggle()
        recomputeLayout()
    }

    public func setConsoleDrawerExpanded(_ expanded: Bool) {
        guard consoleDrawerExpanded != expanded else { return }
        consoleDrawerExpanded = expanded
        recomputeLayout()
    }

    private static func horizontalHinge(in divisions: [CGRect], containerHeight: CGFloat) -> CGRect? {
        let totalH = max(1, containerHeight)
        return divisions.first {
            $0.width > $0.height && $0.minY > 60 && $0.maxY < totalH - 60
        }
    }

    private func recomputeLayout() {
        let next = AdaptiveLayoutProfile.resolve(
            containerSize: lastContainerSize,
            safeAreaInsets: lastSafeInsets,
            horizontalSizeClass: lastHClass,
            verticalSizeClass: lastVClass,
            hingeStatus: hingeStatus,
            activeDivisionRegions: divisionRegions,
            consoleDrawerExpanded: consoleDrawerExpanded
        )
        if next != layoutProfile {
            if next.formFactor != layoutProfile.formFactor || next.consolePlacement != layoutProfile.consolePlacement {
                DiagnosticLog.shared.log(
                    .info,
                    category: "Layout",
                    "形态适配 -> \(next.formFactor.rawValue) / \(next.consolePlacement.rawValue) (\(Int(next.containerSize.width))x\(Int(next.containerSize.height)))"
                )
            }
            layoutProfile = next
        }
    }
}
