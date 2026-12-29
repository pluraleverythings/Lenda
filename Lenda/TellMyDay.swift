import AppIntents

/// "Tell me about my day in Lancetta", read out by Siri. Also gives the words to a
/// shortcut of one's own.
struct TellMyDay: AppIntent {
    static let title: LocalizedStringResource = "Tell me about my day"
    static let description = IntentDescription("Says what is left of today and how tomorrow starts.")
    /// Or anyone could have a locked phone read out the day.
    static let authenticationPolicy = IntentAuthenticationPolicy.requiresAuthentication

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        // One of its own: the app may not have been opened, and its store follows its screen.
        let store = LendaApp.makeStore()
        await store.becameActive()
        let text = store.report ?? (store.lastError == nil ? String(localized: "Open Lancetta and give it access to your calendars first.")
            : String(localized: "Your calendars can't be read right now. Try again in a moment."))
        return .result(value: text, dialog: "\(text)")
    }
}

struct Phrases: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        // Siri only takes phrases with the app's name in them.
        AppShortcut(intent: TellMyDay(), phrases: [
            "Tell me about my day in \(.applicationName)",
            "Tell me about my day with \(.applicationName)",
            "Ask \(.applicationName) about my day",
            "How is my day in \(.applicationName)",
            "What's on today in \(.applicationName)",
            "\(.applicationName), tell me about my day",
        ], shortTitle: "Tell me about my day", systemImageName: "calendar")
    }
}
