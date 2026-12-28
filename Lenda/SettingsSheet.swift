import SwiftUI

struct SettingsSheet: View {
    @AppStorage(Palette.key) private var palette = Palette.paper
    @AppStorage(Appearance.key) private var appearance = Appearance.system
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("Settings").font(DR.type(.title3, .bold)).foregroundStyle(DR.ink)
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Done") { dismiss() }
                        .font(DR.type(.body, .medium)).foregroundStyle(DR.accentInk)
                        .frame(minWidth: 44, minHeight: 44, alignment: .trailing)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Colour scheme").font(DR.type(.subheadline)).foregroundStyle(DR.inkSecondary)
                        .accessibilityAddTraits(.isHeader)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 16) {
                        ForEach(Palette.allCases) { swatch($0) }
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Appearance").font(DR.type(.subheadline)).foregroundStyle(DR.inkSecondary)
                        .accessibilityAddTraits(.isHeader)
                    Picker("Appearance", selection: $appearance) {
                        ForEach(Appearance.allCases) { Text($0.name) }
                    }
                    .pickerStyle(.segmented)
                }
            }
            .padding(.horizontal, DR.horizontalPadding)
            .padding(.vertical, 12)
        }
        .buttonStyle(.plain)
        .presentationDetents([.medium, .large])
        .presentationBackground(DR.surface)
        .sensoryFeedback(.selection, trigger: palette)
    }

    private func swatch(_ choice: Palette) -> some View {
        let isChosen = choice == palette
        return Button { palette = choice } label: {
            VStack(spacing: 6) {
                PaletteSample(shades: choice.shades)
                    .overlay {
                        RoundedRectangle(cornerRadius: 12).strokeBorder(isChosen ? DR.accent : DR.rule, lineWidth: isChosen ? 3 : 1)
                    }
                Text(choice.name).font(DR.type(.footnote, isChosen ? .bold : .regular)).foregroundStyle(DR.ink)
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

/// The app in small: lettering and a key on the casing, and the knob in its corner.
private struct PaletteSample: View {
    let shades: Palette.Shades

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: "30").font(.custom("HelveticaNeue-Bold", fixedSize: 24)).foregroundStyle(shades.accentInk.color)
            RoundedRectangle(cornerRadius: 3).fill(shades.key.color).frame(width: 40, height: 12)
            Capsule().fill(shades.ink.color).frame(width: 34, height: 3)
            Capsule().fill(shades.inkSecondary.color).frame(width: 24, height: 3)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
        .background(shades.surface.color)
        .overlay(alignment: .bottomTrailing) {
            Circle().fill(shades.key.color.shadow(.inner(color: .black.opacity(0.25), radius: 1.5, y: 1)))
                .overlay { Circle().fill(shades.accentKey.color).padding(20) }
                .frame(width: 80, height: 80)
                .offset(x: 40, y: 40)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
    }
}
