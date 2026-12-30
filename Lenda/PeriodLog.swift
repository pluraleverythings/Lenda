import Foundation

/// The days a period was logged on, in a file on this device that can't be read while it is locked. It
/// holds days and not moments, so that they stay the same in another time zone.
///
/// A file that can't be understood is left as it is: nothing is written over it.
final class PeriodLog {
    enum Problem: LocalizedError {
        case unreadable, damaged, newer

        var errorDescription: String? {
            switch self {
            case .unreadable: String(localized: "Your logged days can't be read right now. Nothing was changed.")
            case .damaged: String(localized: "The file with your logged days is damaged. It was left as it is.")
            case .newer: String(localized: "Your logged days were saved by a newer version of Lancetta. Update the app to see them.")
            }
        }
    }

    private struct File: Codable {
        static let version = 1
        var version = File.version
        let days: [String]
    }
    /// Read by itself first, because a newer file may have changed in every other way.
    private struct Version: Decodable { let version: Int }

    private let url: URL
    private(set) var days: Set<Int> = []
    /// Why they can't be read, and so not changed either.
    private(set) var problem: Problem?

    static let standardURL = URL.applicationSupportDirectory.appending(path: "Periods.json")

    init(url: URL = standardURL) {
        self.url = url
        read()
    }

    /// Again, for when the phone was locked before.
    func read() {
        do {
            days = try load()
            problem = nil
        } catch {
            days = []
            problem = error as? Problem ?? .unreadable
        }
    }

    private func load() throws -> Set<Int> {
        let data: Data
        do { data = try Data(contentsOf: url) } catch CocoaError.fileReadNoSuchFile { return [] }
        guard let version = try? JSONDecoder().decode(Version.self, from: data).version else { throw Problem.damaged }
        guard version <= File.version else { throw Problem.newer }
        guard let file = try? JSONDecoder().decode(File.self, from: data) else { throw Problem.damaged }
        let days = file.days.compactMap(DayNumber.read)
        guard days.count == file.days.count else { throw Problem.damaged }
        return Set(days)
    }

    /// Kept only once it is written.
    func save(_ new: Set<Int>) throws {
        if let problem { throw problem }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(File(days: new.sorted().map(DayNumber.text)))
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: [.atomic, .completeFileProtection])
        days = new
    }

    /// All of it, also a file that can't be read.
    func deleteAll() throws {
        do { try FileManager.default.removeItem(at: url) } catch CocoaError.fileNoSuchFile {}
        read()
    }
}
