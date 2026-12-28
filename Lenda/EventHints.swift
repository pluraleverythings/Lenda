import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Asks Apple's on-device model about a line, where there is one. Nothing leaves the phone.
enum EventHints {
    static func hints(for line: String) async -> EventDraft.Hints? {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), SystemLanguageModel.default.isAvailable {
            let session = LanguageModelSession(instructions: Words.instructions)
            // Any failure leaves the event as the rules read it.
            guard let words = try? await session.respond(to: line, generating: Words.self,
                                                         options: GenerationOptions(sampling: .greedy)).content else { return nil }
            return EventDraft.Hints(place: words.place, when: words.when, whenPlainly: words.whenPlainly)
        }
        #endif
        return nil
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, *)
@Generable
private struct Words {
    @Guide(description: "The place, copied exactly from the note, without 'at' or 'in'. Leave out if there is none.")
    var place: String?
    @Guide(description: "The words about the day or time, copied exactly from the note. Leave out if there are none.")
    var when: String?
    @Guide(description: "The same day and time in the form 'tomorrow at 3:30 pm', 'Friday from 2 pm to 4 pm' or '5 January'. Don't work out dates.")
    var whenPlainly: String?

    static let instructions = """
    You find the place and the time in a short note about a calendar event. Copy words exactly. \
    Never invent a place, a day or a time the note doesn't mention. A person's name is not a place.
    """
}
#endif
