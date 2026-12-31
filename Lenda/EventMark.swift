import SwiftUI

/// How sure an event is, in how its colour is laid on: full on one that takes place, a broken
/// outline on a maybe, and a whole one until it is answered. A declined one is grey, and only an outline on a dial.
struct EventBar: View {
    let color: Color
    var answer: Answer?
    var isPast = false

    static let dash: [CGFloat] = [4, 2.5]

    var body: some View {
        let color = color.opacity(isPast ? 0.5 : 1)
        switch answer {
        case nil, .accepted, .declined: color
        // Too narrow for an outline, it is broken itself.
        case .maybe: GeometryReader { bar in
            Path { $0.addLines([CGPoint(x: bar.size.width / 2, y: 0), CGPoint(x: bar.size.width / 2, y: bar.size.height)]) }
                .stroke(color, style: StrokeStyle(lineWidth: bar.size.width, dash: Self.dash))
        }
        case .waiting: Rectangle().strokeBorder(color, lineWidth: 1).background(DR.key)
        }
    }
}

extension DayEvent {
    func bar(isPast: Bool = false) -> EventBar { EventBar(color: color, answer: answer, isPast: isPast) }
}

extension GraphicsContext {
    /// An event as a band on a dial.
    func fill(_ band: CGRect, as event: DayEvent, isOver: Bool) {
        let color = event.color.opacity(isOver ? 0.5 : 1)
        // What was declined hides nothing.
        if !event.isDeclined { fill(Path(band), with: .color(DR.key)) }
        guard event.isUnsure || event.isDeclined else { return fill(Path(band), with: .color(color)) }
        let edge: CGFloat = event.isDeclined ? 1 : 1.5
        stroke(Path(band.insetBy(dx: edge / 2, dy: min(edge, band.height) / 2)), with: .color(color),
               style: StrokeStyle(lineWidth: min(edge, band.height), dash: event.answer == .maybe ? EventBar.dash : []))
    }
}
