import Foundation
import Testing
@testable import PhotoSorterCore

let shanghai = TimeZone(identifier: "Asia/Shanghai")!

func gregorianCalendar(_ timeZone: TimeZone = shanghai) -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = timeZone
    calendar.locale = Locale(identifier: "en_US_POSIX")
    return calendar
}

func withTemporaryDirectory(_ body: (URL) throws -> Void) throws {
    let fileManager = FileManager.default
    let directory = fileManager.temporaryDirectory
        .appendingPathComponent("ShixuTests-\(UUID().uuidString)", isDirectory: true)
    try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
    defer {
        // Test-owned fixture directory under the system temporary directory.
        try? fileManager.removeItem(at: directory)
    }
    try body(directory)
}

@discardableResult
func writeFixture(_ name: String, content: String = "fixture", in directory: URL) throws -> URL {
    let url = directory.appendingPathComponent(name, isDirectory: false)
    try Data(content.utf8).write(to: url)
    return url
}

/// Writes one file per `yyyyMMdd` day key, all at the supplied time, so a
/// 1440-minute schedule produces exactly one date folder per supplied day.
func writeDailyFixtures(
    _ dayKeys: [String],
    time: String = "120000",
    in directory: URL
) throws {
    for day in dayKeys {
        try writeFixture("IMG_\(day)_\(time).JPG", in: directory)
    }
}

func dateComponents(
    _ date: Date,
    calendar: Calendar = gregorianCalendar()
) -> (year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int) {
    let parts = calendar.dateComponents(
        [.year, .month, .day, .hour, .minute, .second],
        from: date
    )
    return (
        parts.year ?? -1,
        parts.month ?? -1,
        parts.day ?? -1,
        parts.hour ?? -1,
        parts.minute ?? -1,
        parts.second ?? -1
    )
}
