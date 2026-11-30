import Observation
import SwiftUI
import UIKit

/// Built-in classic laptop & vintage computer deck themes.
public enum DeckThemeID: String, CaseIterable, Identifiable, Sendable {
    case modernDark = "modernDark"
    case thinkPadClassic = "thinkPadClassic"
    case macintosh1984 = "macintosh1984"
    case powerBookClassic = "powerBookClassic"
    case macBookUnibody = "macBookUnibody"
    case windows95Mechanical = "windows95Mechanical"

    public var id: String { rawValue }

    @MainActor
    public var displayName: String {
        switch self {
        case .modernDark:
            L10n.t(zh: "现代深灰（默认）", en: "Modern Slate (Default)", ja: "モダンスレート", ko: "모던 슬레이트")
        case .thinkPadClassic:
            L10n.t(zh: "ThinkPad 经典黑红", en: "Classic ThinkPad", ja: "ThinkPad クラシック", ko: "클래식 ThinkPad")
        case .macintosh1984:
            L10n.t(zh: "Macintosh 1984 米白", en: "Macintosh 1984", ja: "Macintosh 1984", ko: "Macintosh 1984")
        case .powerBookClassic:
            L10n.t(zh: "PowerBook 石墨灰", en: "PowerBook Graphite", ja: "PowerBook グラファイト", ko: "PowerBook 그래파이트")
        case .macBookUnibody:
            L10n.t(zh: "铝壳 MacBook 银黑", en: "Unibody MacBook", ja: "アルミ MacBook", ko: "유니바디 MacBook")
        case .windows95Mechanical:
            L10n.t(zh: "复古 Windows 机械", en: "Retro Win95 / Model M", ja: "レトロ Win95 機械式", ko: "레트로 Win95 기계식")
        }
    }

    @MainActor
    public var subtitle: String {
        switch self {
        case .modernDark:
            L10n.t(zh: "深炭阳极氧化质感与青蓝 Fn 色彩分组", en: "Dark anodized deck with cyan Fn legends")
        case .thinkPadClassic:
            L10n.t(zh: "哑光碳黑、小红点装饰与经典红条物理按键", en: "Matte black chassis, red TrackPoint & red-stripe mouse keys")
        case .macintosh1984:
            L10n.t(zh: "1984 暖米白机身与经典双灰复古键帽", en: "Warm 1984 putty chassis with classic warm-gray keys")
        case .powerBookClassic:
            L10n.t(zh: "暗石墨金属机身、烟灰键帽与经典银灰面板", en: "Graphite shell, smoked keycaps & silver-gray trackpad")
        case .macBookUnibody:
            L10n.t(zh: "阳极银白铝合金底板配黑色孤岛键盘", en: "Anodized silver aluminum body with black chiclet keys")
        case .windows95Mechanical:
            L10n.t(zh: "IBM Model M 灰白双色与硬朗 3D 斜边机械键帽", en: "Two-tone beige/gray keys with crisp 3D mechanical bevels")
        }
    }
}

/// Single source of truth describing all visual materials, colors, typography and hardware accents for the Deck.
public struct DeckTheme: Equatable, Sendable {
    public let id: DeckThemeID
    public let showsTrackPointNub: Bool
    public let usesMechanical3DBevel: Bool
    public let usesMonospacedRetroFont: Bool
    public let keyCornerRadius: CGFloat

    // Chassis & Top Bar
    public let deckBackground: RGBAColor
    public let topBarForeground: RGBAColor
    public let topBarPillFill: RGBAColor
    public let topBarDivider: RGBAColor

    // Keycaps
    public let charKeyFill: RGBAColor
    public let specialKeyFill: RGBAColor
    public let pressedKeyFill: RGBAColor
    public let keyBorder: RGBAColor
    public let keyBevelHighlight: RGBAColor
    public let keyPrimaryText: RGBAColor
    public let keyShiftSubText: RGBAColor
    public let keyFnAccent: RGBAColor
    public let keyLatchedFill: RGBAColor
    public let keyHoldingFill: RGBAColor
    public let keyFnLatchedFill: RGBAColor
    public let keyFnHoldingFill: RGBAColor
    public let keyHoldingBorder: RGBAColor
    public let keyActiveText: RGBAColor

    // Trackpad Plate
    public let trackpadPlateFill: RGBAColor
    public let trackpadBorderIdle: RGBAColor
    public let trackpadBorderDrag: RGBAColor
    public let trackpadCenterDot: RGBAColor
    public let trackpadHintText: RGBAColor

    // Hardware Mouse Bar
    public let mouseBarBase: RGBAColor
    public let mouseKeyIdleTop: RGBAColor
    public let mouseKeyIdleBottom: RGBAColor
    public let mouseKeyPressedTop: RGBAColor
    public let mouseKeyPressedBottom: RGBAColor
    public let mouseKeyBevelHighlight: RGBAColor
    public let mouseKeyAccentStrip: RGBAColor
    public let mouseSeam: RGBAColor

    public static func preset(for id: DeckThemeID) -> DeckTheme {
        switch id {
        case .modernDark:
            return DeckTheme(
                id: .modernDark,
                showsTrackPointNub: false,
                usesMechanical3DBevel: false,
                usesMonospacedRetroFont: false,
                keyCornerRadius: 7.0,
                deckBackground: RGBAColor(0.055, 0.060, 0.075),
                topBarForeground: RGBAColor(1, 1, 1, 0.84),
                topBarPillFill: RGBAColor(1, 1, 1, 0.08),
                topBarDivider: RGBAColor(1, 1, 1, 0.14),
                charKeyFill: RGBAColor(0.145, 0.153, 0.175),
                specialKeyFill: RGBAColor(0.110, 0.118, 0.138),
                pressedKeyFill: RGBAColor(0.255, 0.275, 0.330),
                keyBorder: RGBAColor(1, 1, 1, 0.07),
                keyBevelHighlight: RGBAColor(1, 1, 1, 0.11),
                keyPrimaryText: RGBAColor(1, 1, 1, 0.92),
                keyShiftSubText: RGBAColor(1, 1, 1, 0.42),
                keyFnAccent: RGBAColor(0.20, 0.78, 0.96, 0.92),
                keyLatchedFill: RGBAColor(0.04, 0.52, 1.0, 0.86),
                keyHoldingFill: RGBAColor(0.05, 0.56, 1.0, 1.0),
                keyFnLatchedFill: RGBAColor(0.12, 0.66, 0.84, 0.88),
                keyFnHoldingFill: RGBAColor(0.14, 0.72, 0.90, 1.0),
                keyHoldingBorder: RGBAColor(1, 1, 1, 0.92),
                keyActiveText: RGBAColor(1, 1, 1, 1.0),
                trackpadPlateFill: RGBAColor(0.090, 0.098, 0.120),
                trackpadBorderIdle: RGBAColor(1, 1, 1, 0.13),
                trackpadBorderDrag: RGBAColor(0.10, 0.54, 1.0, 0.78),
                trackpadCenterDot: RGBAColor(1, 1, 1, 0.16),
                trackpadHintText: RGBAColor(1, 1, 1, 0.24),
                mouseBarBase: RGBAColor(0.085, 0.090, 0.106),
                mouseKeyIdleTop: RGBAColor(0.140, 0.148, 0.172),
                mouseKeyIdleBottom: RGBAColor(0.108, 0.114, 0.134),
                mouseKeyPressedTop: RGBAColor(0.088, 0.095, 0.115),
                mouseKeyPressedBottom: RGBAColor(0.132, 0.144, 0.175),
                mouseKeyBevelHighlight: RGBAColor(1, 1, 1, 0.14),
                mouseKeyAccentStrip: RGBAColor(1, 1, 1, 0.16),
                mouseSeam: RGBAColor(0, 0, 0, 0.55)
            )

        case .thinkPadClassic:
            return DeckTheme(
                id: .thinkPadClassic,
                showsTrackPointNub: true,
                usesMechanical3DBevel: false,
                usesMonospacedRetroFont: false,
                keyCornerRadius: 5.5,
                deckBackground: RGBAColor(0.068, 0.070, 0.074),
                topBarForeground: RGBAColor(0.95, 0.95, 0.96, 0.90),
                topBarPillFill: RGBAColor(1, 1, 1, 0.08),
                topBarDivider: RGBAColor(0.89, 0.14, 0.10, 0.45),
                charKeyFill: RGBAColor(0.118, 0.122, 0.128),
                specialKeyFill: RGBAColor(0.095, 0.098, 0.104),
                pressedKeyFill: RGBAColor(0.220, 0.226, 0.236),
                keyBorder: RGBAColor(1, 1, 1, 0.08),
                keyBevelHighlight: RGBAColor(1, 1, 1, 0.09),
                keyPrimaryText: RGBAColor(0.96, 0.96, 0.97, 0.95),
                keyShiftSubText: RGBAColor(0.75, 0.77, 0.80, 0.55),
                keyFnAccent: RGBAColor(0.24, 0.68, 0.98, 0.95),
                keyLatchedFill: RGBAColor(0.84, 0.14, 0.12, 0.88),
                keyHoldingFill: RGBAColor(0.90, 0.16, 0.12, 1.0),
                keyFnLatchedFill: RGBAColor(0.12, 0.54, 0.88, 0.90),
                keyFnHoldingFill: RGBAColor(0.15, 0.62, 0.96, 1.0),
                keyHoldingBorder: RGBAColor(1, 1, 1, 0.92),
                keyActiveText: RGBAColor(1, 1, 1, 1.0),
                trackpadPlateFill: RGBAColor(0.100, 0.104, 0.110),
                trackpadBorderIdle: RGBAColor(1, 1, 1, 0.12),
                trackpadBorderDrag: RGBAColor(0.89, 0.14, 0.10, 0.82),
                trackpadCenterDot: RGBAColor(0.89, 0.14, 0.10, 0.65),
                trackpadHintText: RGBAColor(1, 1, 1, 0.24),
                mouseBarBase: RGBAColor(0.055, 0.057, 0.060),
                mouseKeyIdleTop: RGBAColor(0.130, 0.134, 0.140),
                mouseKeyIdleBottom: RGBAColor(0.096, 0.099, 0.105),
                mouseKeyPressedTop: RGBAColor(0.080, 0.082, 0.086),
                mouseKeyPressedBottom: RGBAColor(0.120, 0.124, 0.130),
                mouseKeyBevelHighlight: RGBAColor(1, 1, 1, 0.11),
                mouseKeyAccentStrip: RGBAColor(0.89, 0.14, 0.10, 0.95),
                mouseSeam: RGBAColor(0, 0, 0, 0.72)
            )

        case .macintosh1984:
            return DeckTheme(
                id: .macintosh1984,
                showsTrackPointNub: false,
                usesMechanical3DBevel: true,
                usesMonospacedRetroFont: true,
                keyCornerRadius: 5.0,
                deckBackground: RGBAColor(0.835, 0.812, 0.748),
                topBarForeground: RGBAColor(0.18, 0.16, 0.14, 0.92),
                topBarPillFill: RGBAColor(0.20, 0.18, 0.15, 0.11),
                topBarDivider: RGBAColor(0.20, 0.18, 0.15, 0.22),
                charKeyFill: RGBAColor(0.915, 0.898, 0.845),
                specialKeyFill: RGBAColor(0.768, 0.742, 0.678),
                pressedKeyFill: RGBAColor(0.680, 0.654, 0.592),
                keyBorder: RGBAColor(0.42, 0.39, 0.34, 0.45),
                keyBevelHighlight: RGBAColor(1, 1, 1, 0.75),
                keyPrimaryText: RGBAColor(0.16, 0.15, 0.13, 0.95),
                keyShiftSubText: RGBAColor(0.32, 0.30, 0.26, 0.68),
                keyFnAccent: RGBAColor(0.10, 0.45, 0.58, 0.95),
                keyLatchedFill: RGBAColor(0.14, 0.48, 0.78, 0.92),
                keyHoldingFill: RGBAColor(0.10, 0.42, 0.74, 1.0),
                keyFnLatchedFill: RGBAColor(0.12, 0.52, 0.56, 0.92),
                keyFnHoldingFill: RGBAColor(0.08, 0.48, 0.52, 1.0),
                keyHoldingBorder: RGBAColor(0.15, 0.13, 0.11, 0.90),
                keyActiveText: RGBAColor(1, 1, 1, 1.0),
                trackpadPlateFill: RGBAColor(0.775, 0.752, 0.692),
                trackpadBorderIdle: RGBAColor(0.40, 0.37, 0.32, 0.42),
                trackpadBorderDrag: RGBAColor(0.14, 0.48, 0.78, 0.85),
                trackpadCenterDot: RGBAColor(0.28, 0.25, 0.21, 0.30),
                trackpadHintText: RGBAColor(0.24, 0.22, 0.18, 0.52),
                mouseBarBase: RGBAColor(0.740, 0.715, 0.652),
                mouseKeyIdleTop: RGBAColor(0.890, 0.870, 0.815),
                mouseKeyIdleBottom: RGBAColor(0.805, 0.782, 0.722),
                mouseKeyPressedTop: RGBAColor(0.720, 0.696, 0.638),
                mouseKeyPressedBottom: RGBAColor(0.780, 0.756, 0.698),
                mouseKeyBevelHighlight: RGBAColor(1, 1, 1, 0.70),
                mouseKeyAccentStrip: RGBAColor(0.45, 0.42, 0.36, 0.35),
                mouseSeam: RGBAColor(0.38, 0.35, 0.30, 0.50)
            )

        case .powerBookClassic:
            return DeckTheme(
                id: .powerBookClassic,
                showsTrackPointNub: false,
                usesMechanical3DBevel: false,
                usesMonospacedRetroFont: false,
                keyCornerRadius: 6.0,
                deckBackground: RGBAColor(0.165, 0.176, 0.196),
                topBarForeground: RGBAColor(0.92, 0.94, 0.97, 0.90),
                topBarPillFill: RGBAColor(1, 1, 1, 0.10),
                topBarDivider: RGBAColor(1, 1, 1, 0.18),
                charKeyFill: RGBAColor(0.235, 0.250, 0.278),
                specialKeyFill: RGBAColor(0.195, 0.208, 0.234),
                pressedKeyFill: RGBAColor(0.340, 0.362, 0.402),
                keyBorder: RGBAColor(1, 1, 1, 0.14),
                keyBevelHighlight: RGBAColor(1, 1, 1, 0.18),
                keyPrimaryText: RGBAColor(0.96, 0.97, 0.99, 0.95),
                keyShiftSubText: RGBAColor(0.80, 0.84, 0.90, 0.56),
                keyFnAccent: RGBAColor(0.42, 0.82, 0.98, 0.95),
                keyLatchedFill: RGBAColor(0.20, 0.52, 0.88, 0.90),
                keyHoldingFill: RGBAColor(0.22, 0.58, 0.95, 1.0),
                keyFnLatchedFill: RGBAColor(0.24, 0.64, 0.82, 0.90),
                keyFnHoldingFill: RGBAColor(0.26, 0.70, 0.88, 1.0),
                keyHoldingBorder: RGBAColor(1, 1, 1, 0.92),
                keyActiveText: RGBAColor(1, 1, 1, 1.0),
                trackpadPlateFill: RGBAColor(0.225, 0.238, 0.262),
                trackpadBorderIdle: RGBAColor(1, 1, 1, 0.22),
                trackpadBorderDrag: RGBAColor(0.32, 0.70, 1.0, 0.85),
                trackpadCenterDot: RGBAColor(1, 1, 1, 0.22),
                trackpadHintText: RGBAColor(1, 1, 1, 0.34),
                mouseBarBase: RGBAColor(0.135, 0.145, 0.165),
                mouseKeyIdleTop: RGBAColor(0.260, 0.276, 0.305),
                mouseKeyIdleBottom: RGBAColor(0.205, 0.218, 0.242),
                mouseKeyPressedTop: RGBAColor(0.160, 0.170, 0.192),
                mouseKeyPressedBottom: RGBAColor(0.215, 0.228, 0.252),
                mouseKeyBevelHighlight: RGBAColor(1, 1, 1, 0.22),
                mouseKeyAccentStrip: RGBAColor(0.75, 0.82, 0.92, 0.32),
                mouseSeam: RGBAColor(0, 0, 0, 0.55)
            )

        case .macBookUnibody:
            return DeckTheme(
                id: .macBookUnibody,
                showsTrackPointNub: false,
                usesMechanical3DBevel: false,
                usesMonospacedRetroFont: false,
                keyCornerRadius: 6.5,
                deckBackground: RGBAColor(0.820, 0.832, 0.850),
                topBarForeground: RGBAColor(0.12, 0.13, 0.15, 0.90),
                topBarPillFill: RGBAColor(0.10, 0.11, 0.13, 0.10),
                topBarDivider: RGBAColor(0.10, 0.11, 0.13, 0.18),
                charKeyFill: RGBAColor(0.105, 0.110, 0.120),
                specialKeyFill: RGBAColor(0.088, 0.092, 0.100),
                pressedKeyFill: RGBAColor(0.240, 0.252, 0.275),
                keyBorder: RGBAColor(0, 0, 0, 0.45),
                keyBevelHighlight: RGBAColor(1, 1, 1, 0.10),
                keyPrimaryText: RGBAColor(1, 1, 1, 0.95),
                keyShiftSubText: RGBAColor(1, 1, 1, 0.48),
                keyFnAccent: RGBAColor(0.30, 0.82, 0.98, 0.95),
                keyLatchedFill: RGBAColor(0.05, 0.50, 0.98, 0.92),
                keyHoldingFill: RGBAColor(0.05, 0.56, 1.0, 1.0),
                keyFnLatchedFill: RGBAColor(0.12, 0.66, 0.86, 0.92),
                keyFnHoldingFill: RGBAColor(0.14, 0.72, 0.92, 1.0),
                keyHoldingBorder: RGBAColor(1, 1, 1, 0.95),
                keyActiveText: RGBAColor(1, 1, 1, 1.0),
                trackpadPlateFill: RGBAColor(0.755, 0.768, 0.788),
                trackpadBorderIdle: RGBAColor(0.42, 0.44, 0.48, 0.42),
                trackpadBorderDrag: RGBAColor(0.05, 0.50, 0.98, 0.85),
                trackpadCenterDot: RGBAColor(0.25, 0.27, 0.30, 0.28),
                trackpadHintText: RGBAColor(0.20, 0.22, 0.26, 0.50),
                mouseBarBase: RGBAColor(0.740, 0.752, 0.772),
                mouseKeyIdleTop: RGBAColor(0.865, 0.875, 0.892),
                mouseKeyIdleBottom: RGBAColor(0.785, 0.798, 0.818),
                mouseKeyPressedTop: RGBAColor(0.700, 0.715, 0.738),
                mouseKeyPressedBottom: RGBAColor(0.765, 0.778, 0.800),
                mouseKeyBevelHighlight: RGBAColor(1, 1, 1, 0.78),
                mouseKeyAccentStrip: RGBAColor(0.35, 0.38, 0.42, 0.28),
                mouseSeam: RGBAColor(0.45, 0.47, 0.50, 0.48)
            )

        case .windows95Mechanical:
            return DeckTheme(
                id: .windows95Mechanical,
                showsTrackPointNub: false,
                usesMechanical3DBevel: true,
                usesMonospacedRetroFont: true,
                keyCornerRadius: 3.5,
                deckBackground: RGBAColor(0.753, 0.753, 0.745),
                topBarForeground: RGBAColor(0.10, 0.10, 0.10, 0.94),
                topBarPillFill: RGBAColor(0.10, 0.10, 0.10, 0.10),
                topBarDivider: RGBAColor(0.25, 0.25, 0.25, 0.32),
                charKeyFill: RGBAColor(0.920, 0.915, 0.892),
                specialKeyFill: RGBAColor(0.725, 0.722, 0.700),
                pressedKeyFill: RGBAColor(0.625, 0.622, 0.605),
                keyBorder: RGBAColor(0.32, 0.32, 0.30, 0.55),
                keyBevelHighlight: RGBAColor(1, 1, 1, 0.85),
                keyPrimaryText: RGBAColor(0.10, 0.10, 0.10, 0.96),
                keyShiftSubText: RGBAColor(0.28, 0.28, 0.26, 0.72),
                keyFnAccent: RGBAColor(0.00, 0.35, 0.55, 0.96),
                keyLatchedFill: RGBAColor(0.00, 0.32, 0.65, 0.92),
                keyHoldingFill: RGBAColor(0.00, 0.24, 0.58, 1.0),
                keyFnLatchedFill: RGBAColor(0.00, 0.46, 0.52, 0.92),
                keyFnHoldingFill: RGBAColor(0.00, 0.40, 0.46, 1.0),
                keyHoldingBorder: RGBAColor(0.08, 0.08, 0.08, 0.95),
                keyActiveText: RGBAColor(1, 1, 1, 1.0),
                trackpadPlateFill: RGBAColor(0.680, 0.680, 0.672),
                trackpadBorderIdle: RGBAColor(0.30, 0.30, 0.30, 0.50),
                trackpadBorderDrag: RGBAColor(0.00, 0.32, 0.65, 0.88),
                trackpadCenterDot: RGBAColor(0.22, 0.22, 0.22, 0.35),
                trackpadHintText: RGBAColor(0.18, 0.18, 0.18, 0.58),
                mouseBarBase: RGBAColor(0.640, 0.640, 0.632),
                mouseKeyIdleTop: RGBAColor(0.865, 0.865, 0.855),
                mouseKeyIdleBottom: RGBAColor(0.760, 0.760, 0.750),
                mouseKeyPressedTop: RGBAColor(0.660, 0.660, 0.650),
                mouseKeyPressedBottom: RGBAColor(0.735, 0.735, 0.725),
                mouseKeyBevelHighlight: RGBAColor(1, 1, 1, 0.85),
                mouseKeyAccentStrip: RGBAColor(0.32, 0.32, 0.32, 0.38),
                mouseSeam: RGBAColor(0.28, 0.28, 0.28, 0.60)
            )
        }
    }
}

/// Sendable value-type RGBA color convertible cleanly to `UIColor` or SwiftUI `Color`.
public struct RGBAColor: Equatable, Sendable {
    public let r: Double
    public let g: Double
    public let b: Double
    public let a: Double

    public init(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1.0) {
        self.r = r
        self.g = g
        self.b = b
        self.a = a
    }

    public var uiColor: UIColor {
        UIColor(red: r, green: g, blue: b, alpha: a)
    }

    public var swiftUIColor: Color {
        Color(red: r, green: g, blue: b, opacity: a)
    }
}

/// Persistent single source of truth for the active laptop deck skin.
@MainActor
@Observable
public final class DeckThemeStore {
    public static let shared = DeckThemeStore()
    private static let storageKey = "decktop.deck.themeID"

    public var selectedID: DeckThemeID {
        didSet {
            UserDefaults.standard.set(selectedID.rawValue, forKey: Self.storageKey)
        }
    }

    public var current: DeckTheme {
        DeckTheme.preset(for: selectedID)
    }

    private init() {
        if let raw = UserDefaults.standard.string(forKey: Self.storageKey),
           let parsed = DeckThemeID(rawValue: raw) {
            self.selectedID = parsed
        } else {
            self.selectedID = .modernDark
        }
    }
}
