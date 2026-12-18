import Foundation
import ImageIO
import Testing
@testable import PhotoSorterCore

@Suite struct EXIFDateTimeTests {
    private func date(_ raw: String) -> Date? {
        EXIFDateTimeParser.parse(raw, timeZone: shanghai)
    }

    @Test func parsesStandardEXIFDateTime() throws {
        let parsed = try #require(date("2024:05:02 03:04:05"))
        let actual = dateComponents(parsed)
        #expect(actual.year == 2024)
        #expect(actual.month == 5)
        #expect(actual.day == 2)
        #expect(actual.hour == 3)
        #expect(actual.minute == 4)
        #expect(actual.second == 5)
    }

    @Test func parsesCommonTagVariants() throws {
        for raw in [
            "2024:05:02 03:04:05",
            "2024-05-02 03:04:05.123",
            "2024/05/02T03:04:05",
            "2024-05-02T03:04:05+08:00",
            "  2024:05:02 03:04:05\0 "
        ] {
            let parsed = try #require(date(raw), "Expected to parse \(raw)")
            let actual = dateComponents(parsed)
            #expect(actual.year == 2024 && actual.month == 5 && actual.day == 2)
            #expect(actual.hour == 3 && actual.minute == 4 && actual.second == 5)
        }
    }

    @Test func rejectsInvalidOrIncompleteEXIFValues() {
        #expect(date("2023:02:29 10:00:00") == nil)
        #expect(date("2024:02:30 10:00:00") == nil)
        #expect(date("2024:05:02 24:00:00") == nil)
        #expect(date("2024:05:02 10:00") == nil)
        #expect(date("0000:00:00 00:00:00") == nil)
        #expect(date("") == nil)
        #expect(date("not a date") == nil)
    }

    @Test func readsJPEGDateTimeOriginal() throws {
        try withTemporaryDirectory { directory in
            let url = try writeJPEGFixture(
                "IMG_0001.JPG",
                in: directory,
                exif: [kCGImagePropertyExifDateTimeOriginal: "2024:05:02 03:04:05"]
            )
            let parsed = try #require(
                EXIFDateTimeReader.read(from: url, timeZone: shanghai)
            )
            #expect(parsed.source == .exifDateTimeOriginal)
            #expect(parsed.rawValue == "2024:05:02 03:04:05")
            let actual = dateComponents(parsed.date)
            #expect(actual.year == 2024 && actual.month == 5 && actual.day == 2)
            #expect(actual.hour == 3 && actual.minute == 4 && actual.second == 5)
        }
    }

    @Test func readsTagsInDocumentedPriorityOrder() throws {
        try withTemporaryDirectory { directory in
            let both = try writeJPEGFixture(
                "both.JPG",
                in: directory,
                exif: [
                    kCGImagePropertyExifDateTimeOriginal: "2024:05:02 03:04:05",
                    kCGImagePropertyExifDateTimeDigitized: "2022:01:01 00:00:00"
                ],
                tiff: [kCGImagePropertyTIFFDateTime: "2021:01:01 00:00:00"]
            )
            let digitized = try writeJPEGFixture(
                "digitized.JPG",
                in: directory,
                exif: [kCGImagePropertyExifDateTimeDigitized: "2022:01:01 00:00:00"],
                tiff: [kCGImagePropertyTIFFDateTime: "2021:01:01 00:00:00"]
            )
            let modified = try writeJPEGFixture(
                "modified.JPG",
                in: directory,
                tiff: [kCGImagePropertyTIFFDateTime: "2021:01:01 00:00:00"]
            )

            #expect(EXIFDateTimeReader.read(from: both, timeZone: shanghai)?.source == .exifDateTimeOriginal)
            #expect(EXIFDateTimeReader.read(from: digitized, timeZone: shanghai)?.source == .exifDateTimeDigitized)
            #expect(EXIFDateTimeReader.read(from: modified, timeZone: shanghai)?.source == .exifDateTime)
        }
    }

    @Test func skipsInvalidHigherPriorityTagAndUsesNextValidOne() throws {
        try withTemporaryDirectory { directory in
            let url = try writeJPEGFixture(
                "fallback.JPG",
                in: directory,
                exif: [
                    kCGImagePropertyExifDateTimeOriginal: "2023:02:29 10:00:00",
                    kCGImagePropertyExifDateTimeDigitized: "2022:01:01 00:00:00"
                ]
            )
            #expect(EXIFDateTimeReader.read(from: url, timeZone: shanghai)?.source == .exifDateTimeDigitized)
        }
    }

    @Test func textFilesAndJPEGsWithoutDatesReturnNil() throws {
        try withTemporaryDirectory { directory in
            let text = try writeFixture("notes.jpg", in: directory)
            #expect(EXIFDateTimeReader.read(from: text, timeZone: shanghai) == nil)

            let blank = try writeJPEGFixture("blank.JPG", in: directory)
            #expect(EXIFDateTimeReader.read(from: blank, timeZone: shanghai) == nil)
        }
    }
}
