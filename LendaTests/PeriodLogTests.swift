import XCTest
@testable import Lenda

final class PeriodLogTests: XCTestCase {
    private var folder: URL!
    private var url: URL { folder.appending(path: "in/Periods.json") }

    override func setUp() { folder = .temporaryDirectory.appending(path: UUID().uuidString) }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func write(_ text: String) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    func test_itIsKept_asCalendarDays() throws {
        let days = Set(["2026-12-31", "2026-12-30"].compactMap(DayNumber.read))
        try PeriodLog(url: url).save(days)
        XCTAssertEqual(PeriodLog(url: url).days, days)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), #"{"days":["2026-12-30","2026-12-31"],"version":1}"#)
    }

    func test_untilSomethingIsLogged_thereIsNoFile() {
        let log = PeriodLog(url: url)
        XCTAssertNil(log.problem)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func test_aFileItCannotRead_isLeftAsItIs() throws {
        for (text, isNewer) in [("{\"version\":1,\"days\":[\"2026-1", false), (#"{"version":1,"days":["yesterday"]}"#, false), (#"{"version":2,"entries":{}}"#, true)] {
            try write(text)
            let log = PeriodLog(url: url)
            switch log.problem {
            case .newer: XCTAssertTrue(isNewer)
            case .damaged: XCTAssertFalse(isNewer)
            default: XCTFail("\(text) was read")
            }
            XCTAssertThrowsError(try log.save([1]))
            XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), text)
        }
    }

    func test_whatCannotBeWritten_isNotKept() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let log = PeriodLog(url: folder.appending(path: "Periods.json"))
        try log.save([1])
        try FileManager.default.removeItem(at: folder)
        try Data().write(to: folder)    // a file where the folder was
        XCTAssertThrowsError(try log.save([1, 2]))
        XCTAssertEqual(log.days, [1])
    }

    func test_deleting_takesEverything_alsoWhatCannotBeRead() throws {
        try write("nonsense")
        let log = PeriodLog(url: url)
        try log.deleteAll()
        XCTAssertNil(log.problem)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        try log.deleteAll()    // nothing there
        try log.save([1])
        XCTAssertEqual(log.days, [1])
    }
}
