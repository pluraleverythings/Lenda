import SwiftUI

/// How sure an event is, in how its colour is laid on: full on one that takes place, hatched on a
/// maybe, and only the outline until it is answered. A declined one is grey, and only an outline on a dial.
struct EventBar: View {
    let color: Color
    var answer: Answer?
    var isPast = false

    var body: some View {
        let color = color.opacity(isPast ? 0.5 : 1)
        switch answer {
        case nil, .accepted, .declined: color
        case .maybe: Hatch(gap: 5).fill(color).clipped()
        case .waiting: Rectangle().strokeBorder(color, lineWidth: 1).background(DR.key)
        }
    }
}

extension DayEvent {
    func bar(isPast: Bool = false) -> EventBar { EventBar(color: color, answer: answer, isPast: isPast) }
}

/// Slanted lines, as wide as what is between them.
struct Hatch: Shape {
    /// From one to the next.
    let gap: CGFloat

    func path(in rect: CGRect) -> Path {
        Path { path in
            for y in stride(from: rect.minY, to: rect.maxY + rect.width, by: gap) {
                path.addLines([CGPoint(x: rect.minX, y: y), CGPoint(x: rect.maxX, y: y - rect.width),
                               CGPoint(x: rect.maxX, y: y - rect.width + gap / 2), CGPoint(x: rect.minX, y: y + gap / 2)])
                path.closeSubpath()
            }
        }
    }
}

extension GraphicsContext {
    /// An event as a band on a dial.
    func fill(_ band: CGRect, as event: DayEvent, isOver: Bool) {
        let color = event.color.opacity(isOver ? 0.5 : 1)
        guard event.isUnsure || event.isDeclined else { return fill(Path(band), with: .color(color)) }
        let edge: CGFloat = event.isDeclined ? 1 : 1.5
        // What was declined hides nothing.
        if !event.isDeclined { fill(Path(band), with: .color(DR.key)) }
        if event.answer == .maybe {
            var inside = self
            inside.clip(to: Path(band))
            inside.fill(Hatch(gap: 7).path(in: band), with: .color(color.opacity(0.4)))
        }
        stroke(Path(band.insetBy(dx: edge / 2, dy: min(edge, band.height) / 2)), with: .color(color), lineWidth: min(edge, band.height))
    }
}
