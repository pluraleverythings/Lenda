import SwiftUI

/// The colour schemes to choose from, each in light and dark.
enum Palette: String, CaseIterable, Identifiable {
    case paper, rose, sky, sage, mono

    /// Where the choice is kept.
    static let key = "palette"

    var id: Self { self }

    var name: LocalizedStringResource {
        switch self {
        case .paper: "Paper"
        case .rose: "Rose"
        case .sky: "Sky"
        case .sage: "Sage"
        case .mono: "Mono"
        }
    }

    /// What `DR` hands out by name; its comments say what each is for.
    struct Shades {
        let surface, key, ink, inkSecondary, rule, accent, accentInk, accentKey: Shade

        /// A wash of the accent, light enough for lettering and for keys to show on. In the dark
        /// mostly a lift towards the keys, because there the accent alone turns to mud.
        var today: Shade {
            func light(_ base: UInt32, _ tint: UInt32) -> UInt32 { mix(base, tint, 0.12) }
            func dark(_ base: UInt32, _ tint: UInt32) -> UInt32 { mix(base, tint, 0.04) }
            return Shade(light(key.light, accent.light), dark(mix(surface.dark, key.dark, 0.35), accent.dark),
                         light(key.highLight, accent.highLight), dark(mix(surface.highDark, key.highDark, 0.35), accent.highDark))
        }

        private func mix(_ a: UInt32, _ b: UInt32, _ amount: Double) -> UInt32 {
            [16, 8, 0].reduce(0) { sum, shift in
                let (from, to) = (Double(a >> UInt32(shift) & 0xFF), Double(b >> UInt32(shift) & 0xFF))
                return sum | UInt32((from + (to - from) * amount).rounded()) << UInt32(shift)
            }
        }
    }

    var shades: Shades {
        switch self {
        case .paper: Shades(
            surface: Shade(0xE9E7DF, 0x1B1A18),
            key: Shade(0xFBFAF6, 0x35332F),
            ink: Shade(0x22211E, 0xF1EFE8),
            inkSecondary: Shade(0x66635A, 0xA5A196, 0x3D3B35, 0xD6D2C6),
            rule: Shade(0xCBC8BC, 0x3B3934, 0x7D7A6F, 0x8A867B),
            accent: Shade(0xE55A2C, 0xF5733F),
            accentInk: Shade(0xB83C15, 0xFF7A45),
            accentKey: Shade(0xC8431A, 0xFF7A45))
        case .rose: Shades(
            surface: Shade(0xF3DDE2, 0x22151A),
            key: Shade(0xFFF6F8, 0x412A33),
            ink: Shade(0x2B1A20, 0xF9EAEF),
            inkSecondary: Shade(0x73505C, 0xC4A5B0, 0x47303A, 0xE6CFD7),
            rule: Shade(0xDFBBC5, 0x4D323C, 0x93707C, 0xA07F8B),
            accent: Shade(0xD93A7A, 0xFF7FAE),
            accentInk: Shade(0xA81F57, 0xFF94BB),
            accentKey: Shade(0xBE2A66, 0xFF8CB6))
        case .sky: Shades(
            surface: Shade(0xD9E4EF, 0x10181F),
            key: Shade(0xF6FAFE, 0x263747),
            ink: Shade(0x14202B, 0xE8F0F7),
            inkSecondary: Shade(0x4A5E70, 0x9FB4C6, 0x2E3E4C, 0xCAD8E4),
            rule: Shade(0xB3C5D6, 0x2D3F4F, 0x66798B, 0x7F95A8),
            accent: Shade(0x2C55D4, 0x7C9CFF),
            accentInk: Shade(0x2247BC, 0x9DB5FF),
            accentKey: Shade(0x2A50C8, 0x93ADFF))
        case .sage: Shades(
            surface: Shade(0xDDE5D8, 0x161C15),
            key: Shade(0xF7FBF4, 0x2D382B),
            ink: Shade(0x1A231A, 0xEBF2E7),
            inkSecondary: Shade(0x52614D, 0xA6B5A0, 0x354032, 0xD0DBCB),
            rule: Shade(0xB9C6B2, 0x35412F, 0x6C7B66, 0x85957F),
            accent: Shade(0x1F7A4A, 0x63C98F),
            accentInk: Shade(0x176039, 0x7ED6A3),
            accentKey: Shade(0x1B6B41, 0x72CF99))
        case .mono: Shades(
            surface: Shade(0xE5E5E5, 0x151515),
            key: Shade(0xFCFCFC, 0x303030),
            ink: Shade(0x1A1A1A, 0xF2F2F2),
            inkSecondary: Shade(0x5E5E5E, 0xA8A8A8, 0x393939, 0xD4D4D4),
            rule: Shade(0xC6C6C6, 0x3A3A3A, 0x767676, 0x8A8A8A),
            accent: Shade(0xD3202F, 0xFF5F64),
            accentInk: Shade(0xB01622, 0xFF8488),
            accentKey: Shade(0xC01A27, 0xFF7A7F))
        }
    }
}

/// One colour in light and dark, and with Increase Contrast on if that differs.
struct Shade {
    let light, dark, highLight, highDark: UInt32

    init(_ light: UInt32, _ dark: UInt32, _ highLight: UInt32? = nil, _ highDark: UInt32? = nil) {
        (self.light, self.dark) = (light, dark)
        (self.highLight, self.highDark) = (highLight ?? light, highDark ?? dark)
    }

    /// For showing a scheme other than the one in use.
    var color: Color { Color(UIColor(dynamicProvider: color(in:))) }

    func color(in traits: UITraitCollection) -> UIColor {
        let isHigh = traits.accessibilityContrast == .high
        let hex = traits.userInterfaceStyle == .dark ? (isHigh ? highDark : dark) : (isHigh ? highLight : light)
        return UIColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                       blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

/// Goes down from the scene like dark mode does, also into a sheet that is open. SwiftUI has it
/// in its environment too, or it wouldn't know that what it drew in another scheme is out of date.
struct PaletteTrait: UITraitDefinition, UITraitBridgedEnvironmentKey {
    static let defaultValue = Palette.paper
    static let affectsColorAppearance = true

    static func read(from traits: UITraitCollection) -> Palette { traits[PaletteTrait.self] }
    static func write(to traits: inout UIMutableTraits, value: Palette) { traits[PaletteTrait.self] = value }
}

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteTrait.self] }
        set { self[PaletteTrait.self] = newValue }
    }
}

/// Light or dark, or whichever the phone is in.
enum Appearance: String, CaseIterable, Identifiable {
    case system, light, dark

    /// Where the choice is kept.
    static let key = "appearance"

    var id: Self { self }

    var name: LocalizedStringResource {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
}

extension UIApplication {
    /// The icon on the Home Screen in these colours. The phone tells of each change in an alert,
    /// so this is for once the choice is made. If it fails, the next time tries again.
    func wearIcon(_ palette: Palette) {
        let name = palette == .paper ? nil : "AppIcon-\(palette.rawValue)"
        if alternateIconName != name { setAlternateIconName(name) }
    }

    /// Puts the whole app in these colours.
    func wear(_ palette: Palette, _ appearance: Appearance) {
        for case let scene as UIWindowScene in connectedScenes {
            scene.traitOverrides[PaletteTrait.self] = palette
            switch appearance {
            case .system: scene.traitOverrides.remove(UITraitUserInterfaceStyle.self)
            case .light: scene.traitOverrides.userInterfaceStyle = .light
            case .dark: scene.traitOverrides.userInterfaceStyle = .dark
            }
        }
    }
}
