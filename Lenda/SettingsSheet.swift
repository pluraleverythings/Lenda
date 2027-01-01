import SwiftUI

struct SettingsSheet: View {
    @ObservedObject var store: CalendarStore
    /// From the start.
    let showHints: () -> Void
    /// They were asked for, and iOS or the person said no.
    @State private var isRefused = false
    @State private var hasOutlook = false
    @State private var height: CGFloat = 560
    @Environment(\.openURL) private var openURL
    @AppStorage(Palette.key) private var palette = Palette.paper
    @AppStorage(Appearance.key) private var appearance = Appearance.system
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    /// The same pages as the App Store's, in fastlane/metadata.
    private static let pages = URL(string: "https://github.com/pluraleverythings/Lenda/blob/HEAD/docs")!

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
                    // All in one row, until the lettering needs more room.
                    let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 2 : 5)
                    LazyVGrid(columns: columns, spacing: 16) { ForEach(Palette.allCases) { swatch($0) } }
                    Text("The icon on your Home Screen follows.").font(DR.type(.caption)).foregroundStyle(DR.inkSecondary)
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Appearance").font(DR.type(.subheadline)).foregroundStyle(DR.inkSecondary)
                        .accessibilityAddTraits(.isHeader)
                    Picker("Appearance", selection: $appearance) {
                        ForEach(Appearance.allCases) { Text($0.name) }
                    }
                    .pickerStyle(.segmented)
                }
                // iOS only offers the choice to someone who uses more than one.
                if Locale.preferredLanguages.count > 1, let url = URL(string: UIApplication.openSettingsURLString) {
                    Button { openURL(url) } label: {
                        HStack(spacing: 8) {
                            Text("Language").foregroundStyle(DR.ink)
                            Spacer()
                            Text(Locale.current.language.languageCode.flatMap { Locale.current.localizedString(forLanguageCode: $0.identifier) }?.localizedCapitalized ?? "")
                                .foregroundStyle(DR.inkSecondary)
                            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(DR.accentInk)
                                .accessibilityHidden(true)
                        }
                        .font(DR.type(.body)).frame(minHeight: 44).contentShape(Rectangle())
                    }
                }
                Toggle(isOn: $store.showsDeclined) {
                    Text("Show declined events").font(DR.type(.body)).foregroundStyle(DR.ink)
                    if hasOutlook { Text("Outlook deletes them, unless it is set to save them.").font(DR.type(.caption)).foregroundStyle(DR.inkSecondary) }
                }
                .tint(DR.accentKey)
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(isOn: Binding { store.showsReminders } set: { isOn in Task { isRefused = await !store.showReminders(isOn) } }) {
                        Text("Reminders on their days").font(DR.type(.body)).foregroundStyle(DR.ink)
                    }
                    .tint(DR.accentKey)
                    if isRefused {
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        } label: {
                            Text("Lancetta may not see them. \(Text("Open Settings").fontWeight(.medium).foregroundStyle(DR.accentInk)) and allow Reminders.")
                                .frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
                        }
                        .font(DR.type(.footnote)).foregroundStyle(DR.inkSecondary)
                    }
                }
                if let galendar = store.galendar { GalendarSettings(galendar: galendar) }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Siri").font(DR.type(.subheadline)).foregroundStyle(DR.inkSecondary)
                        .accessibilityAddTraits(.isHeader)
                    Text("“Tell me about my day in Lancetta.”").font(DR.type(.body)).foregroundStyle(DR.ink)
                }
                Button {
                    showHints()
                    dismiss()
                } label: {
                    Text("Show the hints again").font(DR.type(.body, .medium)).foregroundStyle(DR.accentInk)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                HStack(spacing: 24) {
                    ForEach([(Text("Privacy policy"), "privacy.md"), (Text("Support"), "support.md")], id: \.1) { name, page in
                        Link(destination: Self.pages.appending(path: page)) {
                            name.frame(minHeight: 44).contentShape(Rectangle())
                        }
                    }
                }
                .font(DR.type(.body, .medium)).foregroundStyle(DR.accentInk)
            }
            .padding(.horizontal, DR.horizontalPadding)
            .padding(.vertical, 12)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .buttonStyle(.plain)
        // As tall as what is in it, or its round corners cut through the last line.
        .onAppear { hasOutlook = store.calendars.contains(where: \.isOutlook) }    // once, listing them takes a while
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
        .presentationBackground(DR.surface)
        // Undimmed, so that the page shows the colours as they are picked.
        .presentationBackgroundInteraction(.enabled(upThrough: .height(height)))
        .sensoryFeedback(.selection, trigger: palette)
        .onDisappear { UIApplication.shared.wearIcon(palette) }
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
            RoundedRectangle(cornerRadius: 3).fill(shades.key.color).frame(width: 32, height: 10)
            Capsule().fill(shades.ink.color).frame(width: 26, height: 3)
        }
        .padding(8)
        .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
        .background(shades.surface.color)
        .overlay(alignment: .bottomTrailing) {
            Circle().fill(shades.key.color.shadow(.inner(color: .black.opacity(0.25), radius: 1.5, y: 1)))
                .overlay { Circle().fill(shades.key.color).shadow(color: .black.opacity(0.3), radius: 1).padding(12) }
                .overlay {
                    Hand.blade(from: CGPoint(x: 38, y: 38), to: CGPoint(x: 14, y: 14), rootWidth: 5, tipWidth: 2).fill(shades.accent.color)
                }
                .frame(width: 76, height: 76)
                .offset(x: 38, y: 38)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .accessibilityHidden(true)
    }
}
