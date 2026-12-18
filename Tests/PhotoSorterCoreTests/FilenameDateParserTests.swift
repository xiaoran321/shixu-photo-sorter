import Foundation
import Testing
@testable import PhotoSorterCore

@Suite struct FilenameDateParserTests {
    private func parse(_ name: String) -> ParsedFilenameDate? {
        FilenameDateParser.parse(name, timeZone: shanghai)
    }

    private func assertParsed(
        _ name: String,
        _ expected: (Int, Int, Int, Int, Int, Int)
    ) throws {
        let parsed = try #require(parse(name), "Expected a date in \(name)")
        let actual = dateComponents(parsed.date)
        #expect(actual.year == expected.0)
        #expect(actual.month == expected.1)
        #expect(actual.day == expected.2)
        #expect(actual.hour == expected.3)
        #expect(actual.minute == expected.4)
        #expect(actual.second == expected.5)
    }

    @Test func compactCameraFilename() throws {
        try assertParsed("IMG_20240501_123456.ARW", (2024, 5, 1, 12, 34, 56))
        #expect(parse("IMG_20240501_123456.ARW")?.matchedText == "20240501_123456")
    }

    @Test func fullySeparatedTimestamp() throws {
        try assertParsed("DSC_2024-05-01_12-34-56.jpg", (2024, 5, 1, 12, 34, 56))
        try assertParsed("DSC_2024_05_01_12_34_56.jpg", (2024, 5, 1, 12, 34, 56))
        try assertParsed("DSC_2024-05-01T12:34:56.jpg", (2024, 5, 1, 12, 34, 56))
    }

    @Test func screenshotStyleWithAtAndDots() throws {
        try assertParsed("Screenshot 2024-05-01 at 12.34.56.png", (2024, 5, 1, 12, 34, 56))
    }

    @Test func separatedDateWithCompactTime() throws {
        try assertParsed("DSC_2024-05-01_123456.JPG", (2024, 5, 1, 12, 34, 56))
        try assertParsed("DSC_2024.05.01-123456.JPG", (2024, 5, 1, 12, 34, 56))
    }

    @Test func noSeparatorBetweenDateAndCompactTime() throws {
        try assertParsed("VID_20240501123456.mp4", (2024, 5, 1, 12, 34, 56))
        try assertParsed("20240501-123456.jpg", (2024, 5, 1, 12, 34, 56))
    }

    @Test func leapDayIsAcceptedAndNonLeapDayIsRejected() throws {
        try assertParsed("IMG_20240229_235959.jpg", (2024, 2, 29, 23, 59, 59))
        #expect(parse("IMG_20230229_235959.jpg") == nil)
        #expect(parse("IMG_20240431_120000.jpg") == nil)
        #expect(parse("IMG_20241301_120000.jpg") == nil)
    }

    @Test func impossibleClockValuesAreRejected() {
        #expect(parse("IMG_20240501_240000.jpg") == nil)
        #expect(parse("IMG_20240501_126000.jpg") == nil)
        #expect(parse("IMG_20240501_123460.jpg") == nil)
        #expect(parse("IMG_20240501_1234.jpg") == nil)
        #expect(parse("IMG_20240501.jpg") == nil)
    }

    @Test func nonTimestampNumbersAreRejected() {
        #expect(parse("DSC_000123.JPG") == nil)
        #expect(parse("PXL_2024.JPG") == nil)
        #expect(parse("Screenshot 2024-05-01 at 12.34.png") == nil)
        #expect(parse("IMG_1202405011234567.jpg") == nil)
    }

    @Test func yearMustBeInSupportedRange() throws {
        #expect(parse("IMG_18991231_235959.jpg") == nil)
        #expect(parse("IMG_21000101_000000.jpg") == nil)
        try assertParsed("IMG_19000101_000000.jpg", (1900, 1, 1, 0, 0, 0))
        try assertParsed("IMG_20991231_235959.jpg", (2099, 12, 31, 23, 59, 59))
    }

    @Test func timeZoneIsHonoured() {
        let date = FilenameDateParser.parse("IMG_20240501_123456.jpg", timeZone: shanghai)?.date
        #expect(date != nil)
        #expect(date?.timeIntervalSince1970 == 1_714_538_096)
    }
}
