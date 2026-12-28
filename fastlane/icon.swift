// Draws the app icon: the corner knob, cut by the hand into what is spent and what is open.
// swift fastlane/icon.swift Lenda/Assets.xcassets/AppIcon.appiconset
import AppKit

let folder = CommandLine.arguments[1]
let side: CGFloat = 1024, rim: CGFloat = 820
// field, open dial, spent dial, spent ticks, open ticks, hand
let looks: [(name: String, colours: [Int])] = [
    ("AppIcon", [0xE55A2C, 0xFBFAF6, 0xE2DED1, 0x8F8B7F, 0x22211E, 0xE55A2C]),
    ("AppIcon-Dark", [0x1B1A18, 0x45423C, 0x2F2D29, 0x827E73, 0xF1EFE8, 0xF5733F]),
    ("AppIcon-Tinted", [0x000000, 0x4A4A4A, 0x282828, 0x767676, 0xC8C8C8, 0xFFFFFF]),
]

for look in looks {
    let context = CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    func use(_ part: Int) {
        let hex = look.colours[part]
        context.setFillColor(CGColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1))
    }
    use(0)
    context.fill(CGRect(x: 0, y: 0, width: side, height: side))
    // From here the corner is the origin, and x runs out from it along the rim's radius.
    context.translateBy(x: side, y: 0)
    context.scaleBy(x: -1, y: 1)
    for (part, angles) in [(1, 0...CGFloat.pi / 2), (2, 0...CGFloat.pi / 4)] {
        use(part)
        context.move(to: .zero)
        context.addArc(center: .zero, radius: rim, startAngle: angles.lowerBound, endAngle: angles.upperBound, clockwise: false)
        context.fillPath()
    }
    func turned(_ degrees: CGFloat, _ draw: () -> Void) {
        context.saveGState()
        context.rotate(by: degrees * .pi / 180)
        draw()
        context.restoreGState()
    }
    for degrees in [15, 30, 60, 75] as [CGFloat] {
        use(degrees < 45 ? 3 : 4)
        turned(degrees) { context.fill(CGRect(x: 614, y: -22, width: 150, height: 44)) }
    }
    use(5)
    turned(45) {
        context.addLines(between: [CGPoint(x: 0, y: -75), CGPoint(x: 764, y: -28), CGPoint(x: 764, y: 28), CGPoint(x: 0, y: 75)])
        context.fillPath()
    }
    let file = URL(fileURLWithPath: folder).appendingPathComponent(look.name + ".png")
    try NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: file)
}
