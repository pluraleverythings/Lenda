import SwiftUI

/// The year as a radio dial: one tick per week, months lettered, and a fixed needle at the
/// week on show. Drag to tune, tap to jump.
struct WeekDial: View {
    @ObservedObject var store: CalendarStore
    let shownWeek: Int
    let onTune: (Int) -> Void

    static let height: CGFloat = 30
    private let spacing: CGFloat = 13
    /// Where the scale is held while a finger is on it, in weeks.
    @State private var held: Double?
    @State private var dragStart: Int?

    var body: some View {
        GeometryReader { proxy in
            WeekScale(position: held ?? Double(shownWeek), spacing: spacing, store: store)
                .contentShape(Rectangle())
                .onTapGesture { point in
                    onTune(clamp(Double(shownWeek) + (point.x - proxy.size.width / 2) / spacing))
                }
                .gesture(tuning)
        }
        .frame(height: Self.height)
        .background(DR.window)
        .overlay(alignment: .top) { Needle().fill(DR.accent).frame(width: 9) }
        .sensoryFeedback(.selection, trigger: shownWeek)
        .accessibilityElement()
        .accessibilityLabel("Week dial")
        .accessibilityHint("Swipe up or down to change week")
        .accessibilityValue("Week of " + store.weekStart(at: shownWeek).formatted(date: .long, time: .omitted))
        .accessibilityAdjustableAction { direction in
            onTune(clamp(Double(shownWeek + (direction == .increment ? 1 : -1))))
        }
    }

    private var tuning: some Gesture {
        DragGesture(minimumDistance: 4)
            .onChanged { drag in
                let start = dragStart ?? shownWeek
                dragStart = start
                let position = Double(start) - drag.translation.width / spacing
                held = position
                let week = clamp(position)
                if week != shownWeek { onTune(week) }
            }
            .onEnded { _ in
                dragStart = nil
                withAnimation(.easeOut(duration: 0.15)) { held = nil }
            }
    }

    private func clamp(_ position: Double) -> Int {
        min(store.weekIndices.upperBound, max(store.weekIndices.lowerBound, Int(position.rounded())))
    }
}

private struct WeekScale: View, Animatable {
    var position: Double
    let spacing: CGFloat
    let store: CalendarStore

    var animatableData: Double {
        get { position }
        set { position = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let reach = Int(size.width / 2 / spacing) + 4
            let middle = Int(position.rounded())
            for week in (middle - reach)...(middle + reach) where store.weekIndices.contains(week) {
                let x = size.width / 2 + (Double(week) - position) * spacing
                let start = store.weekStart(at: week)
                let last = store.calendar.date(byAdding: .day, value: 6, to: start) ?? start
                // A month is lettered at the week holding its first day.
                let opensMonth = store.calendar.component(.day, from: last) <= 7
                var tick = Path()
                tick.move(to: CGPoint(x: x, y: size.height - 4))
                tick.addLine(to: CGPoint(x: x, y: size.height - (opensMonth ? 13 : 9)))
                context.stroke(tick, with: .color(opensMonth ? DR.ink : DR.inkSecondary), lineWidth: 0.75)
                guard opensMonth else { continue }
                let isJanuary = store.calendar.component(.month, from: last) == 1
                let name = isJanuary ? last.formatted(.dateTime.year())
                    : last.formatted(.dateTime.month(.abbreviated)).lowercased()
                context.draw(Text(name).font(.custom("Helvetica Neue", fixedSize: 11))
                    .foregroundStyle(isJanuary ? DR.ink : DR.inkSecondary),
                    at: CGPoint(x: x, y: 9))
            }
        }
    }
}

/// A pointer hanging from the top edge, as on a tuning dial.
struct Needle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.addLines([rect.origin, CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.midX, y: rect.minY + 6)])
        path.closeSubpath()
        path.addRect(CGRect(x: rect.midX - 0.75, y: rect.minY, width: 1.5, height: rect.height))
        return path
    }
}
