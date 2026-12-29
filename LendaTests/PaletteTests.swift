import SwiftUI
import XCTest
@testable import Lenda

final class PaletteTests: XCTestCase {
    /// WCAG AA for all lettering, in every scheme.
    func test_letteringIsReadable_inEveryScheme() {
        for palette in Palette.allCases {
            let s = palette.shades
            let pairs: [(String, Shade, Shade)] = [
                ("ink on surface", s.ink, s.surface), ("ink on key", s.ink, s.key),
                ("secondary on surface", s.inkSecondary, s.surface), ("secondary on key", s.inkSecondary, s.key),
                ("accent on surface", s.accentInk, s.surface), ("accent on key", s.accentInk, s.key),
                ("ink on today", s.ink, s.today), ("secondary on today", s.inkSecondary, s.today), ("accent on today", s.accentInk, s.today),
                ("on accent key", Shade(0xFFFFFF, s.surface.dark), s.accentKey),
            ]
            for (name, a, b) in pairs {
                XCTAssertGreaterThanOrEqual(contrast(a.light, b.light), 4.5, "\(palette) light: \(name)")
                XCTAssertGreaterThanOrEqual(contrast(a.dark, b.dark), 4.5, "\(palette) dark: \(name)")
                XCTAssertGreaterThanOrEqual(contrast(a.highLight, b.highLight), 4.5, "\(palette) light, high: \(name)")
                XCTAssertGreaterThanOrEqual(contrast(a.highDark, b.highDark), 4.5, "\(palette) dark, high: \(name)")
            }
        }
    }

    func test_coloursFollowTheChoice() {
        for palette in Palette.allCases {
            let traits = UITraitCollection { $0[PaletteTrait.self] = palette; $0.userInterfaceStyle = .dark }
            XCTAssertEqual(UIColor(DR.surface).resolvedColor(with: traits), palette.shades.surface.color(in: traits), "\(palette)")
        }
    }

    /// Or SwiftUI would leave what it has drawn as it is.
    func test_coloursFollowTheEnvironment() {
        var environment = EnvironmentValues()
        for palette in Palette.allCases {
            environment.palette = palette
            XCTAssertEqual(DR.surface.resolve(in: environment), palette.shades.surface.color.resolve(in: environment), "\(palette)")
        }
    }

    /// The app asks for them by these names.
    func test_everyChoiceHasItsIcon() throws {
        let icons = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "CFBundleIcons") as? [String: Any])
        let others = try XCTUnwrap(icons["CFBundleAlternateIcons"] as? [String: Any])
        XCTAssertEqual(Set(others.keys), Set(Palette.allCases.filter { $0 != .paper }.map { "AppIcon-\($0.rawValue)" }))
    }

    private func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        func luminance(_ hex: UInt32) -> Double {
            func part(_ shift: UInt32) -> Double {
                let value = Double(hex >> shift & 0xFF) / 255
                return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * part(16) + 0.7152 * part(8) + 0.0722 * part(0)
        }
        let (high, low) = (max(luminance(a), luminance(b)), min(luminance(a), luminance(b)))
        return (high + 0.05) / (low + 0.05)
    }
}
