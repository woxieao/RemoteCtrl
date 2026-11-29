import CoreGraphics
import Foundation
import SwiftUI

/// Hardware & viewport form factor classification across all iPhone resolutions, iPad, and iPhone Duo.
public enum DeviceFormFactor: String, Sendable {
    case phoneCompactPortrait = "iPhone 竖屏(紧凑)"
    case phoneStandardPortrait = "iPhone 竖屏"
    case phoneLandscape = "iPhone 横屏"
    case tabletFlat = "大屏/展平态"
    case foldableLaptop = "折叠屏半折态"
    case foldableOuter = "折叠屏外屏"
}

/// Strategy describing how viewport and control console share screen real estate.
public enum ConsolePlacement: String, Sendable {
    case nativeFoldSplit      // iOS 27.1 hardware fold split
    case dockedBottomSplit    // Standard iPhone portrait or manual bottom deck split
    case floatingCompactPill  // Full-screen flat / landscape / iPad with minimal floating pill
}

/// Resolution-independent layout profile computed dynamically from container size, safe areas,
/// and optional iPhone Duo hinge/division state.
public struct AdaptiveLayoutProfile: Equatable, Sendable {
    public let formFactor: DeviceFormFactor
    public let consolePlacement: ConsolePlacement
    public let containerSize: CGSize
    public let safeAreaInsets: EdgeInsets
    public let bottomConsoleHeightRatio: CGFloat

    public var isConsoleDocked: Bool {
        consolePlacement == .nativeFoldSplit || consolePlacement == .dockedBottomSplit
    }

    public static func resolve(
        containerSize: CGSize,
        safeAreaInsets: EdgeInsets,
        horizontalSizeClass: UserInterfaceSizeClass?,
        verticalSizeClass: UserInterfaceSizeClass?,
        hingeStatus: DuoHingeStatus?,
        activeDivisionRegions: [CGRect],
        consoleDrawerExpanded: Bool
    ) -> AdaptiveLayoutProfile {
        let w = max(containerSize.width, 1)
        let h = max(containerSize.height, 1)
        let isLandscape = w > h
        let minSide = min(w, h)

        // 1. Hardware foldable states (iPhone Duo)
        if let hingeStatus {
            switch hingeStatus {
            case .partiallyOpen:
                return AdaptiveLayoutProfile(
                    formFactor: .foldableLaptop,
                    consolePlacement: .nativeFoldSplit,
                    containerSize: containerSize,
                    safeAreaInsets: safeAreaInsets,
                    bottomConsoleHeightRatio: 0.50
                )
            case .closed:
                let placement: ConsolePlacement = consoleDrawerExpanded ? .dockedBottomSplit : .floatingCompactPill
                return AdaptiveLayoutProfile(
                    formFactor: .foldableOuter,
                    consolePlacement: placement,
                    containerSize: containerSize,
                    safeAreaInsets: safeAreaInsets,
                    bottomConsoleHeightRatio: isLandscape ? 0.44 : 0.42
                )
            case .fullyOpen:
                if !activeDivisionRegions.isEmpty {
                    return AdaptiveLayoutProfile(
                        formFactor: .foldableLaptop,
                        consolePlacement: .nativeFoldSplit,
                        containerSize: containerSize,
                        safeAreaInsets: safeAreaInsets,
                        bottomConsoleHeightRatio: 0.50
                    )
                }
                let placement: ConsolePlacement = consoleDrawerExpanded ? .dockedBottomSplit : .floatingCompactPill
                return AdaptiveLayoutProfile(
                    formFactor: .tabletFlat,
                    consolePlacement: placement,
                    containerSize: containerSize,
                    safeAreaInsets: safeAreaInsets,
                    bottomConsoleHeightRatio: isLandscape ? 0.46 : 0.42
                )
            }
        }

        // 2. Large flat display (iPad / unfolded screen without hinge sensor)
        if horizontalSizeClass == .regular && verticalSizeClass == .regular && minSide >= 680 {
            let placement: ConsolePlacement = consoleDrawerExpanded ? .dockedBottomSplit : .floatingCompactPill
            return AdaptiveLayoutProfile(
                formFactor: .tabletFlat,
                consolePlacement: placement,
                containerSize: containerSize,
                safeAreaInsets: safeAreaInsets,
                bottomConsoleHeightRatio: isLandscape ? 0.46 : 0.42
            )
        }

        // 3. Standard iPhone landscape
        if isLandscape {
            let placement: ConsolePlacement = consoleDrawerExpanded ? .dockedBottomSplit : .floatingCompactPill
            return AdaptiveLayoutProfile(
                formFactor: .phoneLandscape,
                consolePlacement: placement,
                containerSize: containerSize,
                safeAreaInsets: safeAreaInsets,
                bottomConsoleHeightRatio: 0.46
            )
        }

        // 4. Standard iPhone portrait
        let isCompactPhone = minSide <= 380
        let placement: ConsolePlacement = consoleDrawerExpanded ? .dockedBottomSplit : .floatingCompactPill
        return AdaptiveLayoutProfile(
            formFactor: isCompactPhone ? .phoneCompactPortrait : .phoneStandardPortrait,
            consolePlacement: placement,
            containerSize: containerSize,
            safeAreaInsets: safeAreaInsets,
            bottomConsoleHeightRatio: isCompactPhone ? 0.45 : 0.42
        )
    }
}

public enum DuoHingeStatus: String, Equatable, Sendable {
    case closed
    case partiallyOpen
    case fullyOpen
}
