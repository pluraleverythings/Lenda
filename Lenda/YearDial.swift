import SwiftUI

/// The year as an upright radio dial, down the side of the days: one tick per day, with
/// the hours of each calendar stacked on it in colour, and a fixed needle at the day on top. Drag to tune, tap to jump.
struct YearDial: View {
    @ObservedObject var store: CalendarStore
    @ObservedObject var reel: Reel

    static let width: CGFloat = 54
    /// Level with the date of the day on top.
    private static let needleY: CGFloat = 38
    private static let spacing: CGFloat = 7

    /// Gesture state, because it also resets when the system cuts a drag short.
    @GestureState private var isDragging = false
    @State private var dragStart: Double?

    var body: some View {
        Canvas { context, size in draw(in: &context, size: size) }
            .frame(width: Self.width)
            .background(DR.window)
            .contentShape(Rectangle())
            .onTapGesture { point in
                reel.move(to: (reel.position + Double((point.y - Self.needleY) / Self.spacing)).rounded())
            }
            .gesture(tuning)
            .onChange(of: isDragging) { _, isDragging in
                guard !isDragging else { return }
                dragStart = nil
                reel.isHeld = false
                reel.settle()
            }
            .accessibilityElement()
            .accessibilityLabel("Year dial")
            .accessibilityHint("Swipe up or down to move a week")
            .accessibilityValue(store.date(at: reel.topDay).formatted(date: .complete, time: .omitted))
            .accessibilityAdjustableAction { direction in
                reel.move(to: Double(reel.topDay + (direction == .increment ? 7 : -7)))
            }
    }

    private var tuning: some Gesture {
        DragGesture(minimumDistance: 4)
            .updating($isDragging) { _, isDragging, _ in isDragging = true }
            .onChanged { drag in
                let start = dragStart ?? reel.position
                dragStart = start
                reel.isHeld = true
                reel.move(to: start - Double(drag.translation.height / Self.spacing))
            }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let first = Int((reel.position - Double(Self.needleY / Self.spacing)).rounded(.down)) - 2
        let last = first + Int(size.height / Self.spacing) + 5
        let today = store.dayIndex(for: store.today)
        for index in first...last where reel.track.range.contains(index) {
            let y = Self.needleY + CGFloat(Double(index) - reel.position) * Self.spacing
            guard let day = store.day(at: index) else { continue }
            let date = day.date
            var x = size.width - 8
            for share in day.shares {
                // Wide enough to see, however short.
                let width = max(1.5, 16 * CGFloat(share.amount))
                context.fill(Path(CGRect(x: x - width, y: y - 1.75, width: width, height: 3.5)),
                             with: .color(share.color.opacity(index < today ? 0.5 : 1)))
                x -= width
            }
            var tick = Path()
            tick.move(to: CGPoint(x: size.width - 4, y: y))
            tick.addLine(to: CGPoint(x: size.width - 8, y: y))
            context.stroke(tick, with: .color(index == today ? DR.accent : index < today ? DR.inkSecondary.opacity(0.6) : DR.ink),
                           lineWidth: index == today ? 2.5 : 1.25)

            guard store.calendar.component(.day, from: date) == 1 else { continue }
            let isJanuary = store.calendar.component(.month, from: date) == 1
            let name = isJanuary ? date.formatted(.dateTime.year())
                : date.formatted(.dateTime.month(.abbreviated)).lowercased()
            context.draw(Text(name).font(.custom(isJanuary ? "HelveticaNeue-Bold" : "Helvetica Neue", fixedSize: 11))
                .foregroundStyle(DR.ink), at: CGPoint(x: 5, y: y), anchor: .leading)
        }

        var needle = Path()
        needle.addLines([CGPoint(x: size.width, y: Self.needleY - 5), CGPoint(x: size.width - 7, y: Self.needleY),
                         CGPoint(x: size.width, y: Self.needleY + 5)])
        needle.closeSubpath()
        needle.addRect(CGRect(x: 0, y: Self.needleY - 0.75, width: size.width, height: 1.5))
        context.fill(needle, with: .color(DR.accent))
    }
}
