import SwiftUI

/// Design tokens after Dieter Rams' work for Braun: a warm neutral casing, lighter keys on
/// it, plain grotesque lettering, and colour only where it says something. The colours
/// themselves come from the `Palette` that was chosen.
enum DR {
    /// The casing: tinted white, or near black in dark mode.
    static let surface = shade(\.surface)
    /// What sits on the casing: badges, the dial, popovers.
    static let key = shade(\.key)

    /// Behind today.
    static let today = shade(\.today)

    /// A dial set into the casing, shaded along its top edge.
    static var windowFill: some ShapeStyle { key.shadow(.inner(color: .black.opacity(0.25), radius: 1.5, y: 1)) }

    static let ink = shade(\.ink)
    static let inkSecondary = shade(\.inkSecondary)

    static let rule = shade(\.rule)
    static let hairline: CGFloat = 0.5
    /// A lamp that is off, and lines between keys. Shows on `key`, which `rule` does not in the dark.
    static let unlit = inkSecondary.opacity(0.45)

    static let error = color { _ in Shade(0xA8201A, 0xFF9B90) }

    /// The single functional accent, on paper a Braun-ish warm orange: where you are in time.
    /// For shapes; the two below are for lettering, which needs 4.5:1.
    static let accent = shade(\.accent)
    static let accentInk = shade(\.accentInk)
    /// Fill of a key with a number on it, and that number.
    static let accentKey = shade(\.accentKey)
    static let onAccentKey = color { Shade(0xFFFFFF, $0.surface.dark) }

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

    /// As printed on a Braun: small letters, set tight, with figures lighter than words.
    static func heading(_ title: String, _ style: Font.TextStyle = .title3) -> Text {
        title.lowercased(with: .autoupdatingCurrent).matches(of: /\d+|\D+/).reduce(Text(verbatim: "")) { line, part in
            let isNumber = part.output.first?.isNumber == true
            return line + Text(verbatim: String(part.output)).font(type(style, isNumber ? .regular : .medium)).foregroundStyle(isNumber ? inkSecondary : ink)
        }
        .kerning(-0.5)
    }

    /// For a column that is narrow, such as a day of the week.
    static func small(_ size: CGFloat) -> Font {
        .custom("Helvetica Neue", size: size, relativeTo: .caption2).weight(UIAccessibility.isBoldTextEnabled ? .bold : .medium)
    }

    /// Black or white on any colour, whichever stands out more. That is always 4.5:1 or better.
    static func lettering(on color: Color.Resolved) -> Color {
        0.2126 * color.linearRed + 0.7152 * color.linearGreen + 0.0722 * color.linearBlue > 0.179 ? .black : .white
    }

    /// Large figures, set tight. They come at one weight, and only their size says how much they matter.
    static func numeral(_ day: Date, _ size: CGFloat) -> Text {
        let figures = day.formatted(.dateTime.day())
        // Not after the last one, or its edge would be cut off.
        return (Text(figures.dropLast()).kerning(-size * 0.036) + Text(figures.suffix(1)))
            .font(.custom("HelveticaNeue-Bold", fixedSize: size))
    }

    private static func shade(_ part: KeyPath<Palette.Shades, Shade>) -> Color { color { $0[keyPath: part] } }

    private static func color(_ shade: @escaping (Palette.Shades) -> Shade) -> Color {
        Color(UIColor { shade($0[PaletteTrait.self].shades).color(in: $0) })
    }
}

extension Color.Resolved {
    /// As it looks at half its strength over another.
    func halfway(to other: Self) -> Self {
        Self(red: (red + other.red) / 2, green: (green + other.green) / 2, blue: (blue + other.blue) / 2)
    }
}

extension View {
    /// Figures that roll over to the next like a counter's, up or down as the number goes.
    func rolls(_ number: Double) -> some View { modifier(Rolling(number: number)) }
}

private struct Rolling: ViewModifier {
    let number: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.contentTransition(.numericText(value: number)).animation(reduceMotion ? nil : .snappy(duration: 0.3), value: number)
    }
}
