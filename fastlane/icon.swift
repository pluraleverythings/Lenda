// Draws the app icon: a month on a ring-bound page, and over it the corner knob, cut by the hand
// into what is spent and what is open. No date: only Apple's own calendar can keep one right.
// swift fastlane/icon.swift Lenda/Assets.xcassets
import AppKit

let assets = CommandLine.arguments[1]
let side: CGFloat = 1024, rim: CGFloat = 600
// One for each `Palette`, in its accent. The first is the app's own; the app names the others
// after their palette.
// field, page, spent dial, spent ticks and days, rings and hand, open dial, open ticks
let schemes: [(name: String, light: [Int], dark: [Int])] = [
    ("AppIcon", [0xE55A2C, 0xFBFAF6, 0xE2DED1, 0x8F8B7F, 0x22211E, 0xE55A2C, 0xFBFAF6],
     [0x1B1A18, 0x45423C, 0x2F2D29, 0x827E73, 0xF1EFE8, 0xE55A2C, 0xF1EFE8]),
    ("AppIcon-rose", [0xD93A7A, 0xFFF6F8, 0xF1D5DD, 0xA8808E, 0x2B1A20, 0xD93A7A, 0xFFF6F8],
     [0x22151A, 0x513540, 0x37242C, 0x93727F, 0xF9EAEF, 0xD93A7A, 0xF9EAEF]),
    ("AppIcon-sky", [0x2C55D4, 0xF6FAFE, 0xD3E0ED, 0x7D92A6, 0x14202B, 0x2C55D4, 0xF6FAFE],
     [0x10181F, 0x32485C, 0x1F2D3A, 0x6F8599, 0xE8F0F7, 0x2C55D4, 0xE8F0F7]),
    ("AppIcon-sage", [0x1F7A4A, 0xF7FBF4, 0xD6E1D0, 0x83947D, 0x1A231A, 0x1F7A4A, 0xF7FBF4],
     [0x161C15, 0x3A4837, 0x263023, 0x76876F, 0xEBF2E7, 0x1F7A4A, 0xEBF2E7]),
    ("AppIcon-mono", [0xD3202F, 0xFCFCFC, 0xDEDEDE, 0x8A8A8A, 0x1A1A1A, 0xD3202F, 0xFCFCFC],
     [0x151515, 0x404040, 0x2A2A2A, 0x7D7D7D, 0xF2F2F2, 0xD3202F, 0xF2F2F2]),
]
let tinted = [0x000000, 0x3A3A3A, 0x1E1E1E, 0x767676, 0xFFFFFF, 0x8A8A8A, 0x1A1A1A]    // the phone colours it

for scheme in schemes {
    let folder = URL(fileURLWithPath: assets).appendingPathComponent(scheme.name + ".appiconset")
    for (file, colours) in [("AppIcon", scheme.light), ("AppIcon-Dark", scheme.dark), ("AppIcon-Tinted", tinted)] {
        try draw(colours, to: folder.appendingPathComponent(file + ".png"))
    }
}

func draw(_ colours: [Int], to file: URL) throws {
    let context = CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    func use(_ part: Int) {
        let hex = colours[part]
        context.setFillColor(CGColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1))
    }
    use(0)
    context.fill(CGRect(x: 0, y: 0, width: side, height: side))
    func box(_ part: Int, _ rect: CGRect, corner: CGFloat) {
        use(part)
        context.addPath(CGPath(roundedRect: rect, cornerWidth: corner, cornerHeight: corner, transform: nil))
        context.fillPath()
    }
    // The page runs off the icon to the right and below, and its days run on under the dial.
    box(1, CGRect(x: 104, y: -100, width: side, height: side - 100), corner: 64)
    for x in [328, 720] as [CGFloat] { box(4, CGRect(x: x, y: 708, width: 72, height: 236), corner: 36) }
    context.setAlpha(0.6)
    for row in 0..<4 {
        for column in 0..<5 {
            box(3, CGRect(x: 184 + CGFloat(column) * 156, y: 520 - CGFloat(row) * 156, width: 104, height: 104), corner: 16)
        }
    }
    context.setAlpha(1)
    // From here the corner is the origin, and x runs out from it along the rim's radius.
    context.translateBy(x: side, y: 0)
    context.scaleBy(x: -1, y: 1)
    // First a rim of bare page, to keep the days off the dial.
    for (part, radius, angles) in [(1, rim + 24, 0...CGFloat.pi / 2), (5, rim, CGFloat.pi / 4...CGFloat.pi / 2), (2, rim, 0...CGFloat.pi / 4)] {
        use(part)
        context.move(to: .zero)
        context.addArc(center: .zero, radius: radius, startAngle: angles.lowerBound, endAngle: angles.upperBound, clockwise: false)
        context.fillPath()
    }
    func turned(_ degrees: CGFloat, _ draw: () -> Void) {
        context.saveGState()
        context.rotate(by: degrees * .pi / 180)
        draw()
        context.restoreGState()
    }
    for degrees in [15, 30, 60, 75] as [CGFloat] {
        use(degrees < 45 ? 3 : 6)
        turned(degrees) { context.fill(CGRect(x: rim - 200, y: -21, width: 140, height: 42)) }
    }
    use(4)
    turned(45) {
        context.addLines(between: [CGPoint(x: 0, y: -75), CGPoint(x: rim - 56, y: -28), CGPoint(x: rim - 56, y: 28), CGPoint(x: 0, y: 75)])
        context.fillPath()
    }
    try NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!.write(to: file)
}
