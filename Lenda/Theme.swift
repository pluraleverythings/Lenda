import SwiftUI

/// Design tokens after Dieter Rams' work for Braun: a warm neutral casing, lighter keys on
/// it, plain grotesque lettering, and colour only where it says something.
enum DR {
    /// The casing: off-white, or charcoal in dark mode.
    static let surface = shade(light: 0xE9E7DF, dark: 0x1B1A18)
    /// What sits on the casing: badges, the dial, popovers.
    static let key = shade(light: 0xFBFAF6, dark: 0x35332F)

    /// A dial set into the casing, shaded along its top edge.
    static var windowFill: some ShapeStyle { key.shadow(.inner(color: .black.opacity(0.25), radius: 1.5, y: 1)) }

    static let ink = shade(light: 0x22211E, dark: 0xF1EFE8)
    static let inkSecondary = shade(light: 0x66635A, dark: 0xA5A196, highLight: 0x3D3B35, highDark: 0xD6D2C6)

    static let rule = shade(light: 0xCBC8BC, dark: 0x3B3934, highLight: 0x7D7A6F, highDark: 0x8A867B)
    static let hairline: CGFloat = 0.5
    /// A lamp that is off, and lines between keys. Shows on `key`, which `rule` does not in the dark.
    static let unlit = inkSecondary.opacity(0.45)

    static let error = shade(light: 0xA8201A, dark: 0xFF9B90)

    /// The single functional accent, a Braun-ish warm orange: where you are in time, and
    /// the one thing to press.
    /// For shapes; the two below are for lettering, which needs 4.5:1.
    static let accent = Color.accentColor
    static let accentInk = shade(light: 0xB83C15, dark: 0xFF7A45)
    /// Fill of a key with a number on it, and that number.
    static let accentKey = shade(light: 0xC8431A, dark: 0xFF7A45)
    static let onAccentKey = shade(light: 0xFFFFFF, dark: 0x1B1A18)

    /// The header stops growing here, or it would no longer fit on one line.
    static let largestLabel = DynamicTypeSize.accessibility2
    static let horizontalPadding: CGFloat = 16
    /// Pages lower than this are on a phone on its side.
    static let lowPage: CGFloat = 500

    /// Helvetica Neue, the closest system face to the Akzidenz-Grotesk on Braun products.
    /// Scales with the system text size, and steps up for Bold Text, which custom faces
    /// otherwise ignore.
    static func type(_ style: Font.TextStyle, _ weight: Font.Weight = .regular) -> Font {
        let size: CGFloat = switch style {
        case .largeTitle: 44
        case .title: 24
        case .title3: 20
        case .headline, .body: 17
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        default: 11
        }
        let bolder: Font.Weight = weight == .regular ? .medium : .bold
        return .custom("Helvetica Neue", size: size, relativeTo: style)
            .weight(UIAccessibility.isBoldTextEnabled ? bolder : weight)
    }

    /// The `high` values apply when Increase Contrast is on.
    private static func shade(light: UInt32, dark: UInt32,
                              highLight: UInt32? = nil, highDark: UInt32? = nil) -> Color {
        func color(_ hex: UInt32) -> UIColor {
            UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        }
        return Color(UIColor { traits in
            let isHigh = traits.accessibilityContrast == .high
            return traits.userInterfaceStyle == .dark
                ? color(isHigh ? highDark ?? dark : dark)
                : color(isHigh ? highLight ?? light : light)
        })
    }
}
