import Foundation

/// Another language for the line an event is written in. Its words for days, times and repeats are
/// put into those `EventReader` knows, so there is one reader for all. For one more language, write
/// its rules and add it to `all`.
struct Wording {
    struct Rule {
        let pattern: String
        /// From the match and its groups. A group that isn't there is empty.
        let plain: ([String]) -> String

        init(_ pattern: String, _ plain: @escaping ([String]) -> String) { (self.pattern, self.plain) = (pattern, plain) }
        init(_ pattern: String, _ plain: String) { self.init(pattern) { _ in plain } }
    }

    /// Each works on what those before it made.
    let rules: [Rule]
    /// Words for what is usually in the evening, or in the morning.
    let evening: String, morning: String
    /// That can lead up to a place, with the space after it, or to when something ends.
    let toPlace: String, until: String
    /// Left at the end once a time after them was taken out.
    let loose: String

    static let all = ["it": italian]
    /// The one the app is shown in. Nil in English, which needs none.
    static let current = Bundle.main.preferredLocalizations.first.flatMap { all[String($0.prefix(2))] }

    /// A line in the reader's words, and how to get back to the writer's.
    struct Plain {
        fileprivate(set) var text: String
        fileprivate var changes: [(new: String, old: String)] = []
        fileprivate let loose: String
        fileprivate let line: String

        /// Words that rules put in to join others.
        private static let joining: Set = ["on", "and", "to", "for", "until", "by", "from", "at", "the", "every"]

        /// What wasn't about a time belongs to the title, as it was written.
        func title(_ title: String) -> String {
            var title = title
            for change in changes.reversed() {
                guard let range = title.range(of: #"(?<!\w)\#(NSRegularExpression.escapedPattern(for: change.new))(?!\w)"#,
                                              options: [.regularExpression, .caseInsensitive]) else { continue }
                title.replaceSubrange(range, with: change.old)
            }
            let own = Set(line.lowercased().split(separator: " ").map(String.init))
            title = title.split(separator: " ").filter { !Self.joining.contains($0.lowercased()) || own.contains($0.lowercased()) }.joined(separator: " ")
            // Unless the line ends like that itself. In small letters: "vitamina E", "Il Sole 24 Ore".
            if let last = title.split(separator: " ").last, line.split(separator: " ").last != last {
                title = title.replacingOccurrences(of: #"(?:(?:^|\s+)(?:\#(loose)))+$"#, with: "", options: .regularExpression)
            }
            return title.prefix(1).uppercased() + title.dropFirst()
        }
    }

    func plain(_ line: String) -> Plain {
        var plain = Plain(text: line, loose: loose, line: line)
        for rule in rules {
            guard let regex = EventReader.regex(#"(?<!\w)(?:\#(rule.pattern))(?!\w)"#) else { continue }
            let text = plain.text
            // From the end, so that the places of the others stay right.
            for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
                let groups = (0..<match.numberOfRanges).map { Range(match.range(at: $0), in: text).map { String(text[$0]) } ?? "" }
                let new = rule.plain(groups)
                guard new != groups[0], let range = Range(match.range, in: plain.text) else { continue }
                plain.text.replaceSubrange(range, with: new)
                if !new.isEmpty { plain.changes.append((new, groups[0])) }
            }
        }
        return plain
    }
}
