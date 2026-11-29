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
    case nativeFoldSplit      // iOS 27.1 ArrangementView(.overlay) hardware fold split
    case dockedBottomSplit    // Standard iPhone portrait or manual laptop split
    case floatingCompactPill  // Full-screen flat / landscape / iPad with minimal floating pill
}

/// Resolution-independent layout profile computed dynamically from container size, safe areas,
/// keyboard occlusion, and optional iPhone Duo hinge/division state.
public struct AdaptiveLayoutProfile: Equatable, Sendable {
    public let formFactor: DeviceFormFactor
    public let consolePlacement: ConsolePlacement
    public let containerSize: CGSize
    public let safeAreaInsets: EdgeInsets
    public let keyboardHeight: CGFloat
    public let recommendedFocusZoom: CGFloat
    public let bottomConsoleHeightRatio: CGFloat
    public let usesCompactToolbar: Bool

    public var isConsoleDocked: Bool {
        consolePlacement == .nativeFoldSplit || consolePlacement == .dockedBottomSplit
    }

    public var preferredRemoteResolution: CGSize {
        let longEdge = max(containerSize.width, containerSize.height)
        let shortEdge = min(containerSize.width, containerSize.height)
        guard longEdge > 0, shortEdge > 0 else { return CGSize(width: 1920, height: 1200) }
        let aspect = longEdge / shortEdge

        // Choose crisp desktop logical size tuned to screen category
        let baseLong: CGFloat
        switch formFactor {
        case .phoneCompactPortrait: baseLong = 1440
        case .phoneStandardPortrait, .phoneLandscape, .foldableOuter: baseLong = 1720
        case .tabletFlat, .foldableLaptop: baseLong = 2048
        }
        let w = (Int(baseLong) / 2) * 2
        let h = (Int(baseLong / max(aspect, 1.2)) / 2) * 2
        return CGSize(width: max(800, w), height: max(600, h))
    }

    public static func resolve(
        containerSize: CGSize,
        safeAreaInsets: EdgeInsets,
        horizontalSizeClass: UserInterfaceSizeClass?,
        verticalSizeClass: UserInterfaceSizeClass?,
        hingeStatus: DuoHingeStatus?,
        activeDivisionRegions: [CGRect],
        keyboardHeight: CGFloat,
        consoleDrawerExpanded: Bool,
        manualLaptopSplit: Bool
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
                    keyboardHeight: keyboardHeight,
                    recommendedFocusZoom: 2.1,
                    bottomConsoleHeightRatio: 0.50,
                    usesCompactToolbar: false
                )
            case .closed:
                let placement: ConsolePlacement = (consoleDrawerExpanded || manualLaptopSplit)
                    ? .dockedBottomSplit : .floatingCompactPill
                return AdaptiveLayoutProfile(
                    formFactor: .foldableOuter,
                    consolePlacement: placement,
                    containerSize: containerSize,
                    safeAreaInsets: safeAreaInsets,
                    keyboardHeight: keyboardHeight,
                    recommendedFocusZoom: 2.4,
                    bottomConsoleHeightRatio: isLandscape ? 0.44 : 0.42,
                    usesCompactToolbar: true
                )
            case .fullyOpen:
                if !activeDivisionRegions.isEmpty {
                    return AdaptiveLayoutProfile(
                        formFactor: .foldableLaptop,
                        consolePlacement: .nativeFoldSplit,
                        containerSize: containerSize,
                        safeAreaInsets: safeAreaInsets,
                        keyboardHeight: keyboardHeight,
                        recommendedFocusZoom: 2.1,
                        bottomConsoleHeightRatio: 0.50,
                        usesCompactToolbar: false
                    )
                }
                let placement: ConsolePlacement = manualLaptopSplit ? .dockedBottomSplit : .floatingCompactPill
                return AdaptiveLayoutProfile(
                    formFactor: .tabletFlat,
                    consolePlacement: placement,
                    containerSize: containerSize,
                    safeAreaInsets: safeAreaInsets,
                    keyboardHeight: keyboardHeight,
                    recommendedFocusZoom: 1.8,
                    bottomConsoleHeightRatio: 0.45,
                    usesCompactToolbar: false
                )
            }
        }

        // 2. Large flat display (iPad / unfolded screen without hinge sensor)
        if horizontalSizeClass == .regular && verticalSizeClass == .regular && minSide >= 680 {
            let placement: ConsolePlacement = manualLaptopSplit ? .dockedBottomSplit : .floatingCompactPill
            return AdaptiveLayoutProfile(
                formFactor: .tabletFlat,
                consolePlacement: placement,
                containerSize: containerSize,
                safeAreaInsets: safeAreaInsets,
                keyboardHeight: keyboardHeight,
                recommendedFocusZoom: 1.75,
                bottomConsoleHeightRatio: 0.42,
                usesCompactToolbar: false
            )
        }

        // 3. Standard iPhone landscape (all sizes: SE, mini, 6.1", 6.3", Pro Max 6.9")
        if isLandscape {
            let placement: ConsolePlacement = (consoleDrawerExpanded || manualLaptopSplit)
                ? .dockedBottomSplit : .floatingCompactPill
            return AdaptiveLayoutProfile(
                formFactor: .phoneLandscape,
                consolePlacement: placement,
                containerSize: containerSize,
                safeAreaInsets: safeAreaInsets,
                keyboardHeight: keyboardHeight,
                recommendedFocusZoom: 2.0,
                bottomConsoleHeightRatio: 0.46,
                usesCompactToolbar: minSide < 390
            )
        }

        // 4. Standard iPhone portrait (compact <= 380pt width e.g. SE/mini, standard > 380pt e.g. Pro/Pro Max)
        let isCompactPhone = minSide <= 380
        let placement: ConsolePlacement = (consoleDrawerExpanded || manualLaptopSplit)
            ? .dockedBottomSplit : .floatingCompactPill
        return AdaptiveLayoutProfile(
            formFactor: isCompactPhone ? .phoneCompactPortrait : .phoneStandardPortrait,
            consolePlacement: placement,
            containerSize: containerSize,
            safeAreaInsets: safeAreaInsets,
            keyboardHeight: keyboardHeight,
            recommendedFocusZoom: isCompactPhone ? 2.6 : 2.3,
            bottomConsoleHeightRatio: isCompactPhone ? 0.45 : 0.42,
            usesCompactToolbar: isCompactPhone
        )
    }
}

public enum DuoHingeStatus: String, Equatable, Sendable {
    case closed
    case partiallyOpen
    case fullyOpen
}
