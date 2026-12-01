import Observation
import SwiftUI
import UIKit

/// Built-in iconic 3D hardware deck skins — each with distinct keycap geometry,
/// chassis ornaments, trackpad texture, and physical mouse-bar styling.
public enum DeckThemeID: String, CaseIterable, Identifiable, Sendable {
    case modernDark = "modernDark"
    case thinkPadClassic = "thinkPadClassic"
    case suborSB2000 = "suborSB2000"
    case windows95Mechanical = "windows95Mechanical"
    case macBookUnibody = "macBookUnibody"
    case macintosh1984 = "macintosh1984"

    public var id: String { rawValue }

    @MainActor
    public var displayName: String {
        switch self {
        case .modernDark:
            L10n.t(zh: "CNC 暗夜机械（默认）", en: "CNC Obsidian (Default)", ja: "CNC オブシディアン", ko: "CNC 옵시디언")
        case .thinkPadClassic:
            L10n.t(zh: "ThinkPad X220 经典", en: "Classic ThinkPad X220", ja: "ThinkPad X220 クラシック", ko: "클래식 ThinkPad X220")
        case .suborSB2000:
            L10n.t(zh: "小霸王 SB-486D 学习机", en: "Subor SB-486D Computer", ja: "小覇王 SB-486D 学習機", ko: "소패왕 SB-486D 학습기")
        case .windows95Mechanical:
            L10n.t(zh: "IBM Model M 机械", en: "IBM Model M Mechanical", ja: "IBM Model M メカニカル", ko: "IBM Model M 기계식")
        case .macBookUnibody:
            L10n.t(zh: "MacBook Pro 阳极铝壳", en: "Unibody MacBook Pro", ja: "アルミ MacBook Pro", ko: "유니바디 MacBook Pro")
        case .macintosh1984:
            L10n.t(zh: "Macintosh 1984 经典", en: "Macintosh 1984", ja: "Macintosh 1984", ko: "Macintosh 1984")
        }
    }

    @MainActor
    public var subtitle: String {
        switch self {
        case .modernDark:
            L10n.t(zh: "CNC 深空灰下沉键槽、微弧立体键帽与青蓝背光", en: "Recessed dark CNC keywell, sculpted dish caps & cyan Fn glow")
        case .thinkPadClassic:
            L10n.t(zh: "猫舌纹立体小红点、经典蓝 Enter、红蓝三键与 ThinkPad 铭牌", en: "Textured red TrackPoint, cobalt Enter, red/blue tri-buttons & badge")
        case .suborSB2000:
            L10n.t(zh: "灰白一体机身、顶部卡槽直插橙黄色黄卡（可点切换）、26 键五笔字根与手柄按键条", en: "90s beige PC body, protruding orange cartridge slot (tap to swap), Wubi radicals & gamepad bar")
        case .windows95Mechanical:
            L10n.t(zh: "厚重四面斜坡高球帽、NUM/CAPS/SCRL 实体绿灯面板与工业灰壳", en: "Deep 3D trapezoid caps, live NUM/CAPS/SCRL green LEDs & pebble gray")
        case .macBookUnibody:
            L10n.t(zh: "横向拉丝铝壳、左右扬声器微孔点阵、黑底孤岛键与钻切玻璃板", en: "Brushed silver aluminum, speaker grilles, recessed black island & glass pad")
        case .macintosh1984:
            L10n.t(zh: "1984 暖米白横纹机身、六色彩虹条徽章与复古斜体阶梯键帽", en: "1984 putty ridges, 6-color rainbow emblem & vintage italic stepped caps")
        }
    }
}

/// Physical 3D keycap sculpting algorithm used by `KeycapCanvasView`.
public enum KeycapGeometry: Sendable, Equatable {
    /// Sleek anodized recessed chiclet with concave top dish, bottom thickness lip, and 1.6pt travel.
    case sculptedChiclet
    /// ThinkPad X220 signature smile-curved bottom contour, concave finger dish, cobalt Enter & textured TrackPoint.
    case thinkPadSmile
    /// Deep 3D trapezoidal mechanical keycap with 4 perspective-shaded skirt slopes and 2.2pt press travel.
    case steppedTrapezoid
}

/// Iconic machine faceplate & chassis backdrop styling.
public enum ChassisOrnament: Sendable, Equatable {
    case cncAnodized
    case thinkPadBezel
    case suborFamicom
    case ibmModelM
    case macBookAluminum
    case macintosh1984
}

/// Tactile trackpad surface texture & bezel styling.
public enum TrackpadSurfaceStyle: Sendable, Equatable {
    case anodizedMatte
    case thinkPadDotted
    case suborCartridge
    case ibmIndustrial
    case macBookGlass
    case macintoshPutty
}

/// Physical 3-segment hardware mouse button bar geometry.
public enum MouseBarStyle: Sendable, Equatable {
    case sleekCNC
    case thinkPadTriBar
    case suborGamepad
    case mechanicalBevel
}

/// Typography style for keycap legends.
public enum KeycapFontStyle: Sendable, Equatable {
    case modernSans
    case industrialMono
    case retroItalicSerif
    case famicomBold
}

/// Single source of truth describing all 3D geometry, materials, colors, typography and hardware accents for the Deck.
public struct DeckTheme: Equatable, Sendable {
    public let id: DeckThemeID
    public let keycapGeometry: KeycapGeometry
    public let chassisOrnament: ChassisOrnament
    public let trackpadStyle: TrackpadSurfaceStyle
    public let mouseBarStyle: MouseBarStyle
    public let fontStyle: KeycapFontStyle
    public let keyCornerRadius: CGFloat
    public let keyPressTravel: CGFloat
    public let showsTrackPointNub: Bool
    public let showsWubiRadicals: Bool

    // Chassis, Keywell & Top Bar
    public let deckBackground: RGBAColor
    public let keywellFill: RGBAColor
    public let keywellBorder: RGBAColor
    public let topBarForeground: RGBAColor
    public let topBarPillFill: RGBAColor
    public let topBarDivider: RGBAColor

    // Keycaps
    public let charKeyFill: RGBAColor
    public let specialKeyFill: RGBAColor
    public let accentKeyFill: RGBAColor?
    public let accentKeyText: RGBAColor?
    public let pressedKeyFill: RGBAColor
    public let keyBorder: RGBAColor
    public let keyBevelHighlight: RGBAColor
    public let keySkirtShadow: RGBAColor
    public let keyPrimaryText: RGBAColor
    public let keySpecialText: RGBAColor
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
                keycapGeometry: .sculptedChiclet,
                chassisOrnament: .cncAnodized,
                trackpadStyle: .anodizedMatte,
                mouseBarStyle: .sleekCNC,
                fontStyle: .modernSans,
                keyCornerRadius: 6.5,
                keyPressTravel: 1.6,
                showsTrackPointNub: false,
                showsWubiRadicals: false,
                deckBackground: RGBAColor(0.068, 0.074, 0.090),
                keywellFill: RGBAColor(0.025, 0.028, 0.036),
                keywellBorder: RGBAColor(1, 1, 1, 0.09),
                topBarForeground: RGBAColor(1, 1, 1, 0.88),
                topBarPillFill: RGBAColor(1, 1, 1, 0.09),
                topBarDivider: RGBAColor(1, 1, 1, 0.14),
                charKeyFill: RGBAColor(0.165, 0.176, 0.204),
                specialKeyFill: RGBAColor(0.122, 0.132, 0.156),
                accentKeyFill: nil,
                accentKeyText: nil,
                pressedKeyFill: RGBAColor(0.245, 0.268, 0.320),
                keyBorder: RGBAColor(1, 1, 1, 0.09),
                keyBevelHighlight: RGBAColor(1, 1, 1, 0.18),
                keySkirtShadow: RGBAColor(0.015, 0.018, 0.024),
                keyPrimaryText: RGBAColor(1, 1, 1, 0.94),
                keySpecialText: RGBAColor(0.86, 0.90, 0.96, 0.88),
                keyShiftSubText: RGBAColor(1, 1, 1, 0.44),
                keyFnAccent: RGBAColor(0.20, 0.82, 0.98, 0.96),
                keyLatchedFill: RGBAColor(0.04, 0.52, 1.0, 0.88),
                keyHoldingFill: RGBAColor(0.06, 0.58, 1.0, 1.0),
                keyFnLatchedFill: RGBAColor(0.12, 0.66, 0.84, 0.90),
                keyFnHoldingFill: RGBAColor(0.14, 0.74, 0.92, 1.0),
                keyHoldingBorder: RGBAColor(1, 1, 1, 0.94),
                keyActiveText: RGBAColor(1, 1, 1, 1.0),
                trackpadPlateFill: RGBAColor(0.095, 0.104, 0.128),
                trackpadBorderIdle: RGBAColor(1, 1, 1, 0.14),
                trackpadBorderDrag: RGBAColor(0.12, 0.58, 1.0, 0.82),
                trackpadCenterDot: RGBAColor(1, 1, 1, 0.18),
                trackpadHintText: RGBAColor(1, 1, 1, 0.28),
                mouseBarBase: RGBAColor(0.045, 0.049, 0.060),
                mouseKeyIdleTop: RGBAColor(0.165, 0.175, 0.202),
                mouseKeyIdleBottom: RGBAColor(0.115, 0.122, 0.144),
                mouseKeyPressedTop: RGBAColor(0.088, 0.095, 0.115),
                mouseKeyPressedBottom: RGBAColor(0.132, 0.144, 0.175),
                mouseKeyBevelHighlight: RGBAColor(1, 1, 1, 0.18),
                mouseKeyAccentStrip: RGBAColor(0.20, 0.82, 0.98, 0.35),
                mouseSeam: RGBAColor(0, 0, 0, 0.65)
            )

        case .thinkPadClassic:
            return DeckTheme(
                id: .thinkPadClassic,
                keycapGeometry: .thinkPadSmile,
                chassisOrnament: .thinkPadBezel,
                trackpadStyle: .thinkPadDotted,
                mouseBarStyle: .thinkPadTriBar,
                fontStyle: .modernSans,
                keyCornerRadius: 5.0,
                keyPressTravel: 1.8,
                showsTrackPointNub: true,
                showsWubiRadicals: false,
                deckBackground: RGBAColor(0.075, 0.077, 0.082),
                keywellFill: RGBAColor(0.022, 0.023, 0.026),
                keywellBorder: RGBAColor(1, 1, 1, 0.08),
                topBarForeground: RGBAColor(0.96, 0.96, 0.97, 0.92),
                topBarPillFill: RGBAColor(1, 1, 1, 0.08),
                topBarDivider: RGBAColor(0.88, 0.13, 0.10, 0.55),
                charKeyFill: RGBAColor(0.135, 0.138, 0.146),
                specialKeyFill: RGBAColor(0.185, 0.192, 0.204),
                accentKeyFill: RGBAColor(0.11, 0.36, 0.76), // Iconic ThinkPad X220 Cobalt Blue Enter
                accentKeyText: RGBAColor(1, 1, 1, 0.98),
                pressedKeyFill: RGBAColor(0.23, 0.24, 0.26),
                keyBorder: RGBAColor(0, 0, 0, 0.55),
                keyBevelHighlight: RGBAColor(1, 1, 1, 0.15),
                keySkirtShadow: RGBAColor(0.015, 0.016, 0.018),
                keyPrimaryText: RGBAColor(0.97, 0.97, 0.98, 0.96),
                keySpecialText: RGBAColor(0.94, 0.95, 0.97, 0.92),
                keyShiftSubText: RGBAColor(0.76, 0.78, 0.82, 0.62),
                keyFnAccent: RGBAColor(0.26, 0.68, 0.98, 0.98),
                keyLatchedFill: RGBAColor(0.86, 0.13, 0.10, 0.92),
                keyHoldingFill: RGBAColor(0.92, 0.15, 0.11, 1.0),
                keyFnLatchedFill: RGBAColor(0.11, 0.44, 0.84, 0.92),
                keyFnHoldingFill: RGBAColor(0.14, 0.52, 0.94, 1.0),
                keyHoldingBorder: RGBAColor(1, 1, 1, 0.95),
                keyActiveText: RGBAColor(1, 1, 1, 1.0),
                trackpadPlateFill: RGBAColor(0.105, 0.108, 0.116),
                trackpadBorderIdle: RGBAColor(0.88, 0.13, 0.10, 0.32),
                trackpadBorderDrag: RGBAColor(0.92, 0.16, 0.12, 0.88),
                trackpadCenterDot: RGBAColor(0.90, 0.14, 0.10, 0.75),
                trackpadHintText: RGBAColor(0.92, 0.92, 0.94, 0.34),
                mouseBarBase: RGBAColor(0.035, 0.036, 0.040),
                mouseKeyIdleTop: RGBAColor(0.145, 0.148, 0.156),
                mouseKeyIdleBottom: RGBAColor(0.102, 0.105, 0.112),
                mouseKeyPressedTop: RGBAColor(0.080, 0.082, 0.088),
                mouseKeyPressedBottom: RGBAColor(0.120, 0.124, 0.132),
                mouseKeyBevelHighlight: RGBAColor(1, 1, 1, 0.14),
                mouseKeyAccentStrip: RGBAColor(0.90, 0.13, 0.10, 0.98),
                mouseSeam: RGBAColor(0, 0, 0, 0.80)
            )

        case .suborSB2000:
            return DeckTheme(
                id: .suborSB2000,
                keycapGeometry: .steppedTrapezoid,
                chassisOrnament: .suborFamicom,
                trackpadStyle: .suborCartridge,
                mouseBarStyle: .suborGamepad,
                fontStyle: .famicomBold,
                keyCornerRadius: 4.0,
                keyPressTravel: 2.2,
                showsTrackPointNub: false,
                showsWubiRadicals: true,
                deckBackground: RGBAColor(0.865, 0.855, 0.822), // Authentic 90s SB-486D beige-gray ABS chassis
                keywellFill: RGBAColor(0.30, 0.29, 0.27), // Dark charcoal recessed switch plate
                keywellBorder: RGBAColor(0.45, 0.43, 0.39, 0.65),
                topBarForeground: RGBAColor(0.16, 0.17, 0.20, 0.92),
                topBarPillFill: RGBAColor(0.08, 0.26, 0.60, 0.09),
                topBarDivider: RGBAColor(0.96, 0.56, 0.06, 0.48), // Orange cartridge accent divider
                charKeyFill: RGBAColor(0.955, 0.946, 0.912), // Classic off-white letter caps with Wubi radicals
                specialKeyFill: RGBAColor(0.755, 0.745, 0.715), // Classic SB-486D cool gray functional keys
                accentKeyFill: RGBAColor(0.96, 0.56, 0.06), // Signature orange-yellow Esc / Enter accent
                accentKeyText: RGBAColor(1.0, 0.98, 0.92, 0.98),
                pressedKeyFill: RGBAColor(0.82, 0.80, 0.75),
                keyBorder: RGBAColor(0.24, 0.23, 0.20, 0.36),
                keyBevelHighlight: RGBAColor(1.0, 0.99, 0.96, 0.86),
                keySkirtShadow: RGBAColor(0.54, 0.52, 0.48),
                keyPrimaryText: RGBAColor(0.12, 0.13, 0.16, 0.95),
                keySpecialText: RGBAColor(0.10, 0.22, 0.48, 0.94), // Classic SB-486D blue ink functional legends
                keyShiftSubText: RGBAColor(0.78, 0.16, 0.14, 0.80), // Vintage red shift sub-legends
                keyFnAccent: RGBAColor(0.86, 0.46, 0.02, 0.98), // Cartridge amber-orange accent
                keyLatchedFill: RGBAColor(0.96, 0.56, 0.06, 0.95),
                keyHoldingFill: RGBAColor(0.98, 0.62, 0.08, 1.0),
                keyFnLatchedFill: RGBAColor(0.08, 0.34, 0.72, 0.94),
                keyFnHoldingFill: RGBAColor(0.10, 0.42, 0.84, 1.0),
                keyHoldingBorder: RGBAColor(1.0, 0.98, 0.88, 0.98),
                keyActiveText: RGBAColor(1, 1, 1, 1.0),
                trackpadPlateFill: RGBAColor(0.79, 0.78, 0.74),
                trackpadBorderIdle: RGBAColor(0.94, 0.54, 0.06, 0.58),
                trackpadBorderDrag: RGBAColor(0.98, 0.58, 0.06, 0.95),
                trackpadCenterDot: RGBAColor(0.94, 0.52, 0.06, 0.68),
                trackpadHintText: RGBAColor(0.24, 0.24, 0.22, 0.58),
                mouseBarBase: RGBAColor(0.18, 0.18, 0.20), // Black Subor gamepad faceplate
                mouseKeyIdleTop: RGBAColor(0.88, 0.16, 0.14),
                mouseKeyIdleBottom: RGBAColor(0.66, 0.10, 0.09),
                mouseKeyPressedTop: RGBAColor(0.56, 0.08, 0.07),
                mouseKeyPressedBottom: RGBAColor(0.76, 0.13, 0.12),
                mouseKeyBevelHighlight: RGBAColor(1.0, 0.78, 0.72, 0.52),
                mouseKeyAccentStrip: RGBAColor(0.98, 0.64, 0.08, 0.95),
                mouseSeam: RGBAColor(0.08, 0.08, 0.09, 0.90)
            )

        case .windows95Mechanical:
            return DeckTheme(
                id: .windows95Mechanical,
                keycapGeometry: .steppedTrapezoid,
                chassisOrnament: .ibmModelM,
                trackpadStyle: .ibmIndustrial,
                mouseBarStyle: .mechanicalBevel,
                fontStyle: .industrialMono,
                keyCornerRadius: 3.5,
                keyPressTravel: 2.2,
                showsTrackPointNub: false,
                showsWubiRadicals: false,
                deckBackground: RGBAColor(0.775, 0.760, 0.728), // Classic IBM Pebble Gray
                keywellFill: RGBAColor(0.28, 0.27, 0.25),
                keywellBorder: RGBAColor(0.42, 0.40, 0.37, 0.65),
                topBarForeground: RGBAColor(0.12, 0.12, 0.14, 0.92),
                topBarPillFill: RGBAColor(0, 0, 0, 0.08),
                topBarDivider: RGBAColor(0, 0, 0, 0.24),
                charKeyFill: RGBAColor(0.920, 0.908, 0.878), // IBM Pearl White
                specialKeyFill: RGBAColor(0.705, 0.692, 0.662), // IBM Industrial Gray
                accentKeyFill: RGBAColor(0.660, 0.648, 0.618),
                accentKeyText: RGBAColor(0.10, 0.11, 0.14, 0.95),
                pressedKeyFill: RGBAColor(0.60, 0.59, 0.56),
                keyBorder: RGBAColor(0.20, 0.20, 0.20, 0.35),
                keyBevelHighlight: RGBAColor(1, 1, 1, 0.82),
                keySkirtShadow: RGBAColor(0.50, 0.49, 0.46),
                keyPrimaryText: RGBAColor(0.10, 0.11, 0.14, 0.95),
                keySpecialText: RGBAColor(0.10, 0.11, 0.14, 0.92),
                keyShiftSubText: RGBAColor(0.32, 0.33, 0.36, 0.72),
                keyFnAccent: RGBAColor(0.00, 0.32, 0.64, 0.95),
                keyLatchedFill: RGBAColor(0.00, 0.32, 0.64, 0.92),
                keyHoldingFill: RGBAColor(0.00, 0.40, 0.76, 1.0),
                keyFnLatchedFill: RGBAColor(0.08, 0.48, 0.34, 0.92),
                keyFnHoldingFill: RGBAColor(0.10, 0.56, 0.38, 1.0),
                keyHoldingBorder: RGBAColor(1, 1, 1, 0.95),
                keyActiveText: RGBAColor(1, 1, 1, 1.0),
                trackpadPlateFill: RGBAColor(0.695, 0.682, 0.654),
                trackpadBorderIdle: RGBAColor(0.24, 0.24, 0.24, 0.40),
                trackpadBorderDrag: RGBAColor(0.00, 0.36, 0.72, 0.85),
                trackpadCenterDot: RGBAColor(0.18, 0.18, 0.20, 0.38),
                trackpadHintText: RGBAColor(0.18, 0.18, 0.20, 0.52),
                mouseBarBase: RGBAColor(0.62, 0.61, 0.58),
                mouseKeyIdleTop: RGBAColor(0.86, 0.85, 0.82),
                mouseKeyIdleBottom: RGBAColor(0.70, 0.69, 0.66),
                mouseKeyPressedTop: RGBAColor(0.62, 0.61, 0.58),
                mouseKeyPressedBottom: RGBAColor(0.76, 0.75, 0.72),
                mouseKeyBevelHighlight: RGBAColor(1, 1, 1, 0.88),
                mouseKeyAccentStrip: RGBAColor(0.00, 0.34, 0.68, 0.55),
                mouseSeam: RGBAColor(0.25, 0.25, 0.25, 0.55)
            )

        case .macBookUnibody:
            return DeckTheme(
                id: .macBookUnibody,
                keycapGeometry: .sculptedChiclet,
                chassisOrnament: .macBookAluminum,
                trackpadStyle: .macBookGlass,
                mouseBarStyle: .sleekCNC,
                fontStyle: .modernSans,
                keyCornerRadius: 5.5,
                keyPressTravel: 1.4,
                showsTrackPointNub: false,
                showsWubiRadicals: false,
                deckBackground: RGBAColor(0.815, 0.828, 0.848), // CNC Anodized Silver Aluminum
                keywellFill: RGBAColor(0.042, 0.045, 0.052), // Signature recessed black island keywell
                keywellBorder: RGBAColor(1, 1, 1, 0.68),
                topBarForeground: RGBAColor(0.12, 0.13, 0.16, 0.90),
                topBarPillFill: RGBAColor(0, 0, 0, 0.075),
                topBarDivider: RGBAColor(0, 0, 0, 0.16),
                charKeyFill: RGBAColor(0.105, 0.108, 0.118),
                specialKeyFill: RGBAColor(0.095, 0.098, 0.108),
                accentKeyFill: nil,
                accentKeyText: nil,
                pressedKeyFill: RGBAColor(0.22, 0.23, 0.26),
                keyBorder: RGBAColor(0, 0, 0, 0.70),
                keyBevelHighlight: RGBAColor(1, 1, 1, 0.14),
                keySkirtShadow: RGBAColor(0.01, 0.01, 0.015),
                keyPrimaryText: RGBAColor(0.97, 0.98, 1.0, 0.96),
                keySpecialText: RGBAColor(0.92, 0.94, 0.98, 0.90),
                keyShiftSubText: RGBAColor(0.82, 0.85, 0.90, 0.58),
                keyFnAccent: RGBAColor(0.24, 0.72, 1.0, 0.96),
                keyLatchedFill: RGBAColor(0.04, 0.48, 1.0, 0.92),
                keyHoldingFill: RGBAColor(0.06, 0.54, 1.0, 1.0),
                keyFnLatchedFill: RGBAColor(0.12, 0.62, 0.90, 0.92),
                keyFnHoldingFill: RGBAColor(0.14, 0.70, 0.98, 1.0),
                keyHoldingBorder: RGBAColor(1, 1, 1, 0.95),
                keyActiveText: RGBAColor(1, 1, 1, 1.0),
                trackpadPlateFill: RGBAColor(0.745, 0.760, 0.784),
                trackpadBorderIdle: RGBAColor(0.32, 0.35, 0.40, 0.35),
                trackpadBorderDrag: RGBAColor(0.04, 0.48, 1.0, 0.80),
                trackpadCenterDot: RGBAColor(0.22, 0.24, 0.28, 0.28),
                trackpadHintText: RGBAColor(0.20, 0.22, 0.26, 0.50),
                mouseBarBase: RGBAColor(0.72, 0.735, 0.76),
                mouseKeyIdleTop: RGBAColor(0.85, 0.862, 0.882),
                mouseKeyIdleBottom: RGBAColor(0.76, 0.774, 0.798),
                mouseKeyPressedTop: RGBAColor(0.68, 0.695, 0.72),
                mouseKeyPressedBottom: RGBAColor(0.77, 0.785, 0.81),
                mouseKeyBevelHighlight: RGBAColor(1, 1, 1, 0.88),
                mouseKeyAccentStrip: RGBAColor(0.20, 0.22, 0.26, 0.25),
                mouseSeam: RGBAColor(0.38, 0.40, 0.44, 0.42)
            )

        case .macintosh1984:
            return DeckTheme(
                id: .macintosh1984,
                keycapGeometry: .steppedTrapezoid,
                chassisOrnament: .macintosh1984,
                trackpadStyle: .macintoshPutty,
                mouseBarStyle: .mechanicalBevel,
                fontStyle: .retroItalicSerif,
                keyCornerRadius: 4.5,
                keyPressTravel: 2.0,
                showsTrackPointNub: false,
                showsWubiRadicals: false,
                deckBackground: RGBAColor(0.845, 0.815, 0.745), // 1984 Pantone 453 Putty
                keywellFill: RGBAColor(0.46, 0.43, 0.37),
                keywellBorder: RGBAColor(0.35, 0.32, 0.27, 0.55),
                topBarForeground: RGBAColor(0.18, 0.16, 0.14, 0.90),
                topBarPillFill: RGBAColor(0.18, 0.16, 0.14, 0.08),
                topBarDivider: RGBAColor(0.18, 0.16, 0.14, 0.22),
                charKeyFill: RGBAColor(0.925, 0.902, 0.842),
                specialKeyFill: RGBAColor(0.755, 0.725, 0.658),
                accentKeyFill: nil,
                accentKeyText: nil,
                pressedKeyFill: RGBAColor(0.67, 0.64, 0.57),
                keyBorder: RGBAColor(0.32, 0.29, 0.24, 0.32),
                keyBevelHighlight: RGBAColor(1.0, 0.98, 0.93, 0.82),
                keySkirtShadow: RGBAColor(0.55, 0.51, 0.44),
                keyPrimaryText: RGBAColor(0.16, 0.14, 0.12, 0.92),
                keySpecialText: RGBAColor(0.16, 0.14, 0.12, 0.90),
                keyShiftSubText: RGBAColor(0.36, 0.33, 0.28, 0.70),
                keyFnAccent: RGBAColor(0.10, 0.48, 0.64, 0.95),
                keyLatchedFill: RGBAColor(0.16, 0.54, 0.30, 0.92),
                keyHoldingFill: RGBAColor(0.12, 0.62, 0.32, 1.0),
                keyFnLatchedFill: RGBAColor(0.10, 0.48, 0.68, 0.92),
                keyFnHoldingFill: RGBAColor(0.10, 0.56, 0.78, 1.0),
                keyHoldingBorder: RGBAColor(1, 1, 1, 0.95),
                keyActiveText: RGBAColor(1, 1, 1, 1.0),
                trackpadPlateFill: RGBAColor(0.790, 0.760, 0.692),
                trackpadBorderIdle: RGBAColor(0.28, 0.25, 0.20, 0.36),
                trackpadBorderDrag: RGBAColor(0.14, 0.52, 0.34, 0.85),
                trackpadCenterDot: RGBAColor(0.26, 0.23, 0.18, 0.35),
                trackpadHintText: RGBAColor(0.28, 0.25, 0.20, 0.54),
                mouseBarBase: RGBAColor(0.72, 0.69, 0.62),
                mouseKeyIdleTop: RGBAColor(0.89, 0.86, 0.79),
                mouseKeyIdleBottom: RGBAColor(0.76, 0.73, 0.66),
                mouseKeyPressedTop: RGBAColor(0.67, 0.64, 0.57),
                mouseKeyPressedBottom: RGBAColor(0.80, 0.77, 0.70),
                mouseKeyBevelHighlight: RGBAColor(1.0, 0.98, 0.92, 0.85),
                mouseKeyAccentStrip: RGBAColor(0.16, 0.54, 0.30, 0.60),
                mouseSeam: RGBAColor(0.32, 0.29, 0.24, 0.46)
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

/// Persisted global store for the active `DeckTheme`.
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
