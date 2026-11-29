import CoreGraphics
import Foundation
import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
public final class DevicePostureCoordinator {
    public private(set) var hingeStatus: DuoHingeStatus? = nil
    public private(set) var hingeAngleDegrees: Double? = nil
    public private(set) var hasHardwareHinge: Bool = false
    public private(set) var divisionRegions: [CGRect] = []
    public private(set) var occlusionRegions: [CGRect] = []
    /// Cached physical hinge gap height once observed from `reservedRegions(.division)` so subsequent
    /// folds compute the exact final viewport height on the first frame without a double resize.
    public private(set) var cachedHorizontalHingeGap: CGFloat = 0
    public private(set) var keyboardHeight: CGFloat = 0

    /// User-toggled bottom drawer on standard non-foldable iPhones or flat displays.
    public var consoleDrawerExpanded: Bool = false
    public var manualLaptopModeOverride: Bool = false

    public private(set) var layoutProfile: AdaptiveLayoutProfile = AdaptiveLayoutProfile(
        formFactor: .phoneStandardPortrait,
        consolePlacement: .floatingCompactPill,
        containerSize: CGSize(width: 393, height: 852),
        safeAreaInsets: EdgeInsets(),
        keyboardHeight: 0,
        recommendedFocusZoom: 2.2,
        bottomConsoleHeightRatio: 0.44,
        usesCompactToolbar: false
    )

    private var lastContainerSize: CGSize = CGSize(width: 393, height: 852)
    private var lastSafeInsets: EdgeInsets = EdgeInsets()
    private var lastHClass: UserInterfaceSizeClass? = .compact
    private var lastVClass: UserInterfaceSizeClass? = .regular

    private var keyboardObserverTokens: [NSObjectProtocol] = []

    public init() {
        startKeyboardObservers()
    }

    public func stopObservers() {
        for token in keyboardObserverTokens {
            NotificationCenter.default.removeObserver(token)
        }
        keyboardObserverTokens.removeAll()
    }

    public func updateGeometry(
        containerSize: CGSize,
        safeAreaInsets: EdgeInsets,
        horizontalSizeClass: UserInterfaceSizeClass?,
        verticalSizeClass: UserInterfaceSizeClass?,
        divisions: [CGRect],
        occlusions: [CGRect]
    ) {
        lastContainerSize = containerSize
        lastSafeInsets = safeAreaInsets
        lastHClass = horizontalSizeClass
        lastVClass = verticalSizeClass
        divisionRegions = divisions
        occlusionRegions = occlusions
        if let horizontalHinge = divisions.first(where: {
            $0.width > $0.height && $0.minY > 60 && $0.maxY < containerSize.height - 60 && $0.height > 2
        }) {
            cachedHorizontalHingeGap = horizontalHinge.height
        }
        recomputeLayout()
    }

    @available(iOS 27.1, *)
    public func updateHinge(_ hinge: DeviceHinge?) {
        guard let hinge else {
            hasHardwareHinge = false
            hingeStatus = nil
            hingeAngleDegrees = nil
            recomputeLayout()
            return
        }

        hasHardwareHinge = true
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

    public func setManualLaptopOverride(_ enabled: Bool) {
        manualLaptopModeOverride = enabled
        recomputeLayout()
    }

    private func recomputeLayout() {
        let next = AdaptiveLayoutProfile.resolve(
            containerSize: lastContainerSize,
            safeAreaInsets: lastSafeInsets,
            horizontalSizeClass: lastHClass,
            verticalSizeClass: lastVClass,
            hingeStatus: hingeStatus,
            activeDivisionRegions: divisionRegions,
            keyboardHeight: keyboardHeight,
            consoleDrawerExpanded: consoleDrawerExpanded,
            manualLaptopSplit: manualLaptopModeOverride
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

    private func startKeyboardObservers() {
        let willChange = NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillChangeFrameNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            guard let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return }
            MainActor.assumeIsolated {
                guard let self else { return }
                let screenH = max(self.lastContainerSize.height, UIScreen.main.bounds.height)
                let overlap = max(0, screenH - frame.origin.y)
                self.keyboardHeight = overlap > 20 ? overlap : 0
                self.recomputeLayout()
            }
        }

        let willHide = NotificationCenter.default.addObserver(
            forName: UIResponder.keyboardWillHideNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.keyboardHeight = 0
                self.recomputeLayout()
            }
        }

        keyboardObserverTokens = [willChange, willHide]
    }
}
