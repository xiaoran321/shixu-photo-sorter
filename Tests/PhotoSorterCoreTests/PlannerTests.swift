import Foundation
import ImageIO
import Testing
@testable import PhotoSorterCore

@Suite struct PlannerTests {
    private let standardNames = [
        "IMG_20240501_105959.ARW",
        "IMG_20240501_110000.ARW",
        "IMG_20240501_115959.ARW",
        "IMG_20240502_000000.ARW"
    ]

    @Test func planIsReadOnlyAndGroupsByHour() throws {
        try withTemporaryDirectory { directory in
            for name in standardNames {
                try writeFixture(name, in: directory)
            }
            try writeFixture("notes.txt", in: directory)

            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai
            )

            #expect(plan.movableCount == 4)
            #expect(plan.unclassifiedCount == 1)
            #expect(plan.scannedFileCount == 5)
            #expect(plan.groups.map(\.directoryName) == [
                "2024-05-01 10.00 - 2024-05-01 11.00",
                "2024-05-01 11.00 - 2024-05-01 12.00",
                "2024-05-02 00.00 - 2024-05-02 01.00"
            ])
            #expect(plan.groups.map(\.moves.count) == [1, 2, 1])
            #expect(plan.groups[1].moves.map(\.filename) == [
                "IMG_20240501_110000.ARW",
                "IMG_20240501_115959.ARW"
            ])
            #expect(plan.unclassified.first?.filename == "notes.txt")
            #expect(plan.unclassified.first?.reason == .noValidDate)

            // A preview must not change the directory at all.
            let names = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
            #expect(names == (standardNames + ["notes.txt"]).sorted())
            #expect(!FileManager.default.fileExists(atPath: plan.groups[0].directoryURL.path))
        }
    }

    @Test func presetIntervalsProduceExpectedGroups() throws {
        try withTemporaryDirectory { directory in
            for name in standardNames {
                try writeFixture(name, in: directory)
            }

            let sixHour = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 360,
                timeZone: shanghai
            )
            #expect(sixHour.movableCount == 4)
            #expect(sixHour.groups.map(\.directoryName) == [
                "2024-05-01 06.00 - 2024-05-01 12.00",
                "2024-05-02 00.00 - 2024-05-02 06.00"
            ])

            let twelveHour = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 720,
                timeZone: shanghai
            )
            #expect(twelveHour.groups.map(\.directoryName) == [
                "2024-05-01 00.00 - 2024-05-01 12.00",
                "2024-05-02 00.00 - 2024-05-02 12.00"
            ])

            let daily = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai
            )
            #expect(daily.groups.map(\.directoryName) == [
                "2024-05-01 00.00 - 2024-05-02 00.00",
                "2024-05-02 00.00 - 2024-05-03 00.00"
            ])
        }
    }

    @Test func missingFilenameTimeFallsBackToEXIFInPriorityOrder() throws {
        try withTemporaryDirectory { directory in
            try writeJPEGFixture(
                "holiday.JPG",
                in: directory,
                exif: [kCGImagePropertyExifDateTimeOriginal: "2024:05:02 09:10:11"]
            )
            try writeJPEGFixture(
                "digitized.JPG",
                in: directory,
                exif: [kCGImagePropertyExifDateTimeDigitized: "2024:05:02 10:10:11"]
            )
            try writeJPEGFixture(
                "modified.JPG",
                in: directory,
                tiff: [kCGImagePropertyTIFFDateTime: "2024:05:02 11:10:11"]
            )
            // A valid filename timestamp must win over EXIF.
            try writeJPEGFixture(
                "IMG_20240501_120000.JPG",
                in: directory,
                exif: [kCGImagePropertyExifDateTimeOriginal: "2020:01:01 00:00:00"]
            )
            try writeFixture("notes.txt", in: directory)

            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai
            )

            #expect(plan.movableCount == 4)
            #expect(plan.exifCount == 3)
            #expect(plan.unclassified.map(\.filename) == ["notes.txt"])
            #expect(plan.groups.map(\.directoryName) == [
                "2024-05-01 12.00 - 2024-05-01 13.00",
                "2024-05-02 09.00 - 2024-05-02 10.00",
                "2024-05-02 10.00 - 2024-05-02 11.00",
                "2024-05-02 11.00 - 2024-05-02 12.00"
            ])

            let moves = Dictionary(
                uniqueKeysWithValues: plan.groups.flatMap(\.moves).map {
                    ($0.filename, $0)
                }
            )
            #expect(moves["IMG_20240501_120000.JPG"]?.timeSource == .filename)
            #expect(moves["IMG_20240501_120000.JPG"]?.matchedText == "20240501_120000")
            #expect(moves["holiday.JPG"]?.timeSource == .exifDateTimeOriginal)
            #expect(moves["holiday.JPG"]?.matchedText == "2024:05:02 09:10:11")
            #expect(moves["digitized.JPG"]?.timeSource == .exifDateTimeDigitized)
            #expect(moves["modified.JPG"]?.timeSource == .exifDateTime)
            #expect(!FileManager.default.fileExists(atPath: plan.groups[0].directoryURL.path))
        }
    }

    @Test func invalidEXIFKeepsFileInPlace() throws {
        try withTemporaryDirectory { directory in
            try writeJPEGFixture(
                "broken-date.JPG",
                in: directory,
                exif: [kCGImagePropertyExifDateTimeOriginal: "2023:02:30 10:00:00"]
            )
            try writeJPEGFixture(
                "undated.JPG",
                in: directory
            )

            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai
            )

            #expect(plan.movableCount == 0)
            #expect(plan.exifCount == 0)
            #expect(plan.unclassified.map(\.filename) == ["broken-date.JPG", "undated.JPG"])
            #expect(plan.unclassified.allSatisfy { $0.reason == .noValidDate })
            #expect(plan.unclassified.first?.reason.message == "文件名与 EXIF 中均未找到有效时间")
        }
    }

    @Test func customNinetyMinuteInterval() throws {
        try withTemporaryDirectory { directory in
            for name in [
                "IMG_20240501_000000.JPG",
                "IMG_20240501_012959.JPG",
                "IMG_20240501_013000.JPG",
                "IMG_20240501_235959.JPG"
            ] {
                try writeFixture(name, in: directory)
            }

            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 90,
                timeZone: shanghai
            )
            #expect(plan.groups.map(\.directoryName) == [
                "2024-05-01 00.00 - 2024-05-01 01.30",
                "2024-05-01 01.30 - 2024-05-01 03.00",
                "2024-05-01 22.30 - 2024-05-02 00.00"
            ])
            #expect(plan.groups.map(\.moves.count) == [2, 1, 1])
        }
    }

    @Test func recursivelyScansSubfoldersWhileSkippingGeneratedTimeFolders() throws {
        try withTemporaryDirectory { directory in
            let firstCamera = directory.appendingPathComponent("100LEICA", isDirectory: true)
            let dayOne = firstCamera.appendingPathComponent("Day 1", isDirectory: true)
            let secondCamera = directory.appendingPathComponent("106LEICA", isDirectory: true)
            let nestedTimeLookingFolder = firstCamera
                .appendingPathComponent("2024-04-01 00.00 - 2024-04-01 01.00", isDirectory: true)
            for child in [firstCamera, dayOne, secondCamera, nestedTimeLookingFolder] {
                try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
            }

            try writeFixture("IMG_20240501_090000.ARW", in: directory)
            try writeFixture("IMG_20240501_100000.JPG", in: firstCamera)
            try writeFixture("IMG_20240501_100500.JPG", in: dayOne)
            try writeFixture("IMG_20240401_000500.JPG", in: nestedTimeLookingFolder)
            try writeFixture("notes.txt", in: secondCamera)

            // A root-level folder with the generated name format is treated as
            // already sorted and skipped together with its whole subtree.
            let alreadySorted = directory
                .appendingPathComponent("2024-05-01 08.00 - 2024-05-01 09.00", isDirectory: true)
            try FileManager.default.createDirectory(at: alreadySorted, withIntermediateDirectories: true)
            try writeFixture("already-sorted.jpg", in: alreadySorted)

            // Hidden files and hidden folders are not considered.
            try writeFixture(".IMG_20240501_100000.JPG", in: directory)
            let hiddenFolder = directory.appendingPathComponent(".hidden", isDirectory: true)
            try FileManager.default.createDirectory(at: hiddenFolder, withIntermediateDirectories: true)
            try writeFixture("IMG_20200101_000000.JPG", in: hiddenFolder)

            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai
            )

            #expect(plan.movableCount == 4)
            #expect(plan.scannedFileCount == 5)
            #expect(plan.groups.map(\.directoryName) == [
                "2024-04-01 00.00 - 2024-04-01 01.00",
                "2024-05-01 09.00 - 2024-05-01 10.00",
                "2024-05-01 10.00 - 2024-05-01 11.00"
            ])
            #expect(plan.unclassified.map(\.displayPath) == ["106LEICA/notes.txt"])

            let moves = plan.groups.flatMap(\.moves)
            #expect(moves.first { $0.filename == "IMG_20240501_090000.ARW" }?.sourceRelativePath
                == "IMG_20240501_090000.ARW")
            #expect(moves.first { $0.filename == "IMG_20240501_100000.JPG" }?.sourceRelativePath
                == "100LEICA/IMG_20240501_100000.JPG")
            #expect(moves.first { $0.filename == "IMG_20240501_100500.JPG" }?.sourceRelativePath
                == "100LEICA/Day 1/IMG_20240501_100500.JPG")
            #expect(moves.contains { $0.filename == "already-sorted.jpg" } == false)

            // Destination folders stay at the selected folder's root.
            #expect(plan.groups.allSatisfy {
                $0.directoryURL.deletingLastPathComponent() == directory.standardizedFileURL
            })
        }
    }

    @Test func duplicateNamesAcrossSubfoldersGetDeterministicSuffixes() throws {
        try withTemporaryDirectory { directory in
            let first = directory.appendingPathComponent("100LEICA", isDirectory: true)
            let second = directory.appendingPathComponent("106LEICA", isDirectory: true)
            for child in [first, second] {
                try FileManager.default.createDirectory(at: child, withIntermediateDirectories: true)
            }
            try writeFixture("IMG_20240501_100000.JPG", content: "first", in: first)
            try writeFixture("IMG_20240501_100000.JPG", content: "second", in: second)

            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai
            )

            let moves = try #require(plan.groups.first?.moves)
            #expect(moves.map(\.sourceRelativePath) == [
                "100LEICA/IMG_20240501_100000.JPG",
                "106LEICA/IMG_20240501_100000.JPG"
            ])
            #expect(moves.map(\.destinationFilename) == [
                "IMG_20240501_100000.JPG",
                "IMG_20240501_100000 (2).JPG"
            ])
            #expect(moves.map(\.wasRenamed) == [false, true])
            #expect(plan.renamedCount == 1)
        }
    }

    @Test func symbolicLinksAreNotTraversed() throws {
        try withTemporaryDirectory { directory in
            let real = directory.appendingPathComponent("real", isDirectory: true)
            try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
            try writeFixture("IMG_20240501_100000.JPG", in: real)
            let link = directory.appendingPathComponent("linked-folder")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)

            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai
            )

            #expect(plan.movableCount == 1)
            #expect(plan.unclassified.first?.filename == "linked-folder")
            #expect(plan.unclassified.first?.reason == .symbolicLink)
        }
    }

    @Test func existingNameGetsSuffixAndIsNeverOverwritten() throws {
        try withTemporaryDirectory { directory in
            let sourceName = "IMG_20240501_100000.ARW"
            try writeFixture(sourceName, content: "new photo", in: directory)
            let groupName = "2024-05-01 10.00 - 2024-05-01 11.00"
            let groupDirectory = directory.appendingPathComponent(groupName, isDirectory: true)
            try FileManager.default.createDirectory(at: groupDirectory, withIntermediateDirectories: true)
            try writeFixture(sourceName, content: "existing photo", in: groupDirectory)

            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai
            )
            let move = try #require(plan.groups.first?.moves.first)
            #expect(move.wasRenamed)
            #expect(move.destinationFilename == "IMG_20240501_100000 (2).ARW")
            #expect(plan.renamedCount == 1)
            #expect(
                try String(
                    contentsOf: groupDirectory.appendingPathComponent(sourceName),
                    encoding: .utf8
                ) == "existing photo"
            )
        }
    }

    @Test func blockedDestinationDirectoryNameFailsPlanning() throws {
        try withTemporaryDirectory { directory in
            try writeFixture("IMG_20240501_100000.ARW", in: directory)
            let blockedName = "2024-05-01 10.00 - 2024-05-01 11.00"
            try writeFixture(blockedName, content: "not a folder", in: directory)

            do {
                _ = try Planner.makePlan(
                    folderURL: directory,
                    intervalMinutes: 60,
                    timeZone: shanghai
                )
                Issue.record("Expected a blocked destination error")
            } catch let error as PlannerError {
                guard case .destinationBlocked(let url) = error else {
                    Issue.record("Unexpected error: \(error)")
                    return
                }
                #expect(url.lastPathComponent == blockedName)
            } catch {
                Issue.record("Unexpected error type: \(error)")
            }
        }
    }

    @Test func invalidIntervalAndMissingFolderAreRejected() throws {
        try withTemporaryDirectory { directory in
            #expect(throws: PlannerError.invalidInterval(0)) {
                _ = try Planner.makePlan(
                    folderURL: directory,
                    intervalMinutes: 0,
                    timeZone: shanghai
                )
            }
            let missing = directory.appendingPathComponent("missing", isDirectory: true)
            #expect(throws: PlannerError.notDirectory(missing.standardizedFileURL)) {
                _ = try Planner.makePlan(
                    folderURL: missing,
                    intervalMinutes: 60,
                    timeZone: shanghai
                )
            }
        }
    }

    @Test func filesWithInvalidOrMissingTimestampsStayInPlace() throws {
        try withTemporaryDirectory { directory in
            try writeFixture("IMG_20240501_100000.ARW", in: directory)
            try writeFixture("IMG_20230229_100000.ARW", in: directory)
            try writeFixture("holiday.jpg", in: directory)

            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai
            )
            #expect(plan.movableCount == 1)
            #expect(plan.unclassified.map(\.filename) == [
                "holiday.jpg",
                "IMG_20230229_100000.ARW"
            ])
            #expect(plan.unclassified.allSatisfy { $0.reason == .noValidDate })
        }
    }
}
