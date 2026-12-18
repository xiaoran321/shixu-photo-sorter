import Foundation
import ImageIO
import Testing
@testable import PhotoSorterCore

private let datesInJanuary16 = (1...16).map { String(format: "202401%02d", $0) }

private let datesAcrossSixMonths16 = [
    "20240101", "20240102", "20240103",
    "20240201", "20240202", "20240203",
    "20240301", "20240302", "20240303",
    "20240401", "20240402", "20240403",
    "20240501", "20240502", "20240601", "20240602"
]

private let datesAcrossSevenMonths16 = [
    "20240101", "20240102", "20240103",
    "20240201", "20240202",
    "20240301", "20240302", "20240303",
    "20240401",
    "20240501", "20240502",
    "20240601", "20240602",
    "20240701", "20240702", "20240703"
]

private let datesAcrossTwoYears16 = [
    "20241220", "20241221", "20241222", "20241223",
    "20241224", "20241225", "20241226", "20241227",
    "20250101", "20250102", "20250103", "20250104",
    "20250105", "20250106", "20250107", "20250108"
]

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

    @Test func sixteenDateFoldersWithinOneYearAndSixMonthsUseMonthFoldersOnly() throws {
        try withTemporaryDirectory { directory in
            try writeDailyFixtures(datesAcrossSixMonths16, in: directory)
            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai
            )

            #expect(plan.groups.count == 16)
            #expect(plan.usesMonthOrYearFolders)
            #expect(plan.groups.allSatisfy {
                $0.relativeDirectoryPath.split(separator: "/").count == 2
            })
            #expect(plan.groups.first?.relativeDirectoryPath
                == "01月/2024-01-01 00.00 - 2024-01-02 00.00")
            #expect(plan.groups.last?.relativeDirectoryPath
                == "06月/2024-06-02 00.00 - 2024-06-03 00.00")
            #expect(plan.groups.allSatisfy {
                $0.directoryURL.deletingLastPathComponent().lastPathComponent
                    == String($0.relativeDirectoryPath.split(separator: "/")[0])
            })
            #expect(plan.groups.allSatisfy {
                !$0.relativeDirectoryPath.hasPrefix("2024/")
            })
        }
    }

    @Test func sixteenDateFoldersAcrossSevenMonthsAddYearFolders() throws {
        try withTemporaryDirectory { directory in
            try writeDailyFixtures(datesAcrossSevenMonths16, in: directory)
            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai
            )

            #expect(plan.groups.count == 16)
            #expect(plan.usesMonthOrYearFolders)
            #expect(plan.groups.allSatisfy {
                $0.relativeDirectoryPath.split(separator: "/").count == 3
            })
            #expect(plan.groups.first?.relativeDirectoryPath
                == "2024/01月/2024-01-01 00.00 - 2024-01-02 00.00")
            #expect(plan.groups.last?.relativeDirectoryPath
                == "2024/07月/2024-07-03 00.00 - 2024-07-04 00.00")
            #expect(plan.groups.allSatisfy {
                $0.relativeDirectoryPath.hasPrefix("2024/")
            })
        }
    }

    @Test func fifteenDateFoldersStayFlatEvenAcrossSevenMonths() throws {
        try withTemporaryDirectory { directory in
            try writeDailyFixtures(Array(datesAcrossSevenMonths16.dropLast()), in: directory)
            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai
            )

            #expect(plan.groups.count == 15)
            #expect(!plan.usesMonthOrYearFolders)
            #expect(plan.groups.allSatisfy {
                $0.relativeDirectoryPath == $0.directoryName
            })
            #expect(plan.groups.allSatisfy {
                $0.directoryURL.deletingLastPathComponent() == directory.standardizedFileURL
            })
        }
    }

    @Test func sixteenDateFoldersAcrossTwoYearsAddYearFoldersEvenWithTwoMonthNames() throws {
        try withTemporaryDirectory { directory in
            try writeDailyFixtures(datesAcrossTwoYears16, in: directory)
            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai
            )

            #expect(plan.groups.count == 16)
            #expect(plan.usesMonthOrYearFolders)
            #expect(plan.groups.first?.relativeDirectoryPath
                == "2024/12月/2024-12-20 00.00 - 2024-12-21 00.00")
            #expect(plan.groups.last?.relativeDirectoryPath
                == "2025/01月/2025-01-08 00.00 - 2025-01-09 00.00")
        }
    }

    @Test func fifteenDateFoldersAcrossTwoYearsStayFlat() throws {
        try withTemporaryDirectory { directory in
            try writeDailyFixtures(Array(datesAcrossTwoYears16.dropLast()), in: directory)
            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai
            )

            #expect(plan.groups.count == 15)
            #expect(!plan.usesMonthOrYearFolders)
            #expect(plan.groups.allSatisfy {
                $0.relativeDirectoryPath == $0.directoryName
            })
        }
    }

    @Test func generatedMonthHierarchyIsSkippedOnRescan() throws {
        try withTemporaryDirectory { directory in
            try writeDailyFixtures(datesInJanuary16, in: directory)
            let firstPlan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai
            )
            #expect(firstPlan.groups.count == 16)
            _ = try FileMover.execute(firstPlan)
            #expect(FileManager.default.fileExists(
                atPath: directory.appendingPathComponent("01月").path
            ))

            let secondPlan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai
            )
            #expect(secondPlan.groups.isEmpty)
            #expect(secondPlan.unclassified.isEmpty)
            #expect(secondPlan.scannedFileCount == 0)
        }
    }

    @Test func legacyChineseMonthHierarchyIsStillSkipped() throws {
        try withTemporaryDirectory { directory in
            let dateFolder = directory.appendingPathComponent(
                "一月/2024-01-01 00.00 - 2024-01-02 00.00",
                isDirectory: true
            )
            try FileManager.default.createDirectory(
                at: dateFolder,
                withIntermediateDirectories: true
            )
            try writeFixture("IMG_20240101_120000.JPG", in: dateFolder)

            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai
            )

            #expect(plan.groups.isEmpty)
            #expect(plan.unclassified.isEmpty)
            #expect(plan.scannedFileCount == 0)
        }
    }

    @Test func generatedYearHierarchyIsSkippedOnRescan() throws {
        try withTemporaryDirectory { directory in
            try writeDailyFixtures(datesAcrossSevenMonths16, in: directory)
            let firstPlan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai
            )
            _ = try FileMover.execute(firstPlan)
            #expect(FileManager.default.fileExists(
                atPath: directory.appendingPathComponent("2024/01月").path
            ))

            let secondPlan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai
            )
            #expect(secondPlan.groups.isEmpty)
            #expect(secondPlan.unclassified.isEmpty)
            #expect(secondPlan.scannedFileCount == 0)
        }
    }

    @Test func newlyAddedDatesJoinExistingMonthHierarchy() throws {
        try withTemporaryDirectory { directory in
            try writeDailyFixtures(datesInJanuary16, in: directory)
            let firstPlan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai
            )
            _ = try FileMover.execute(firstPlan)

            let newSource = directory.appendingPathComponent("新照片", isDirectory: true)
            try FileManager.default.createDirectory(at: newSource, withIntermediateDirectories: true)
            try writeFixture("IMG_20240120_120000.JPG", in: newSource)

            let secondPlan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai
            )

            #expect(secondPlan.groups.count == 1)
            #expect(secondPlan.movableCount == 1)
            #expect(secondPlan.groups.first?.relativeDirectoryPath
                == "01月/2024-01-20 00.00 - 2024-01-21 00.00")
        }
    }

    @Test func newlyAddedDatesJoinExistingYearHierarchy() throws {
        try withTemporaryDirectory { directory in
            try writeDailyFixtures(datesAcrossSevenMonths16, in: directory)
            let firstPlan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai
            )
            _ = try FileMover.execute(firstPlan)

            let newSource = directory.appendingPathComponent("新照片", isDirectory: true)
            try FileManager.default.createDirectory(at: newSource, withIntermediateDirectories: true)
            try writeFixture("IMG_20240120_120000.JPG", in: newSource)
            try writeFixture("IMG_20240805_120000.JPG", in: newSource)

            let secondPlan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai
            )

            #expect(secondPlan.groups.count == 2)
            #expect(secondPlan.groups.map(\.relativeDirectoryPath) == [
                "2024/01月/2024-01-20 00.00 - 2024-01-21 00.00",
                "2024/08月/2024-08-05 00.00 - 2024-08-06 00.00"
            ])
        }
    }

    @Test func newlyAddedDateUsesExistingLegacyMonthDirectory() throws {
        try withTemporaryDirectory { directory in
            try writeDailyFixtures(datesInJanuary16, in: directory)
            let firstPlan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai
            )
            _ = try FileMover.execute(firstPlan)
            let modernMonth = directory.appendingPathComponent("01月", isDirectory: true)
            let legacyMonth = directory.appendingPathComponent("一月", isDirectory: true)
            try FileManager.default.moveItem(at: modernMonth, to: legacyMonth)

            let newSource = directory.appendingPathComponent("新照片", isDirectory: true)
            try FileManager.default.createDirectory(at: newSource, withIntermediateDirectories: true)
            try writeFixture("IMG_20240120_120000.JPG", in: newSource)

            let secondPlan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai
            )
            #expect(secondPlan.groups.first?.relativeDirectoryPath
                == "一月/2024-01-20 00.00 - 2024-01-21 00.00")
            #expect(!FileManager.default.fileExists(atPath: modernMonth.path))
        }
    }

    @Test func ordinaryFoldersNamedLikeAYearOrMonthAreStillScanned() throws {
        try withTemporaryDirectory { directory in
            let yearFolder = directory.appendingPathComponent("2024", isDirectory: true)
            let monthFolder = directory.appendingPathComponent("01月", isDirectory: true)
            for folder in [yearFolder, monthFolder] {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            try writeFixture("IMG_20240501_120000.JPG", in: yearFolder)
            try writeFixture("IMG_20240502_120000.JPG", in: monthFolder)

            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai
            )
            #expect(plan.movableCount == 2)
            #expect(plan.unclassified.isEmpty)
            #expect(plan.groups.count == 2)
        }
    }

    @Test func regularFileBlockingAMonthFolderIsReportedDuringPlanning() throws {
        try withTemporaryDirectory { directory in
            try writeDailyFixtures(datesInJanuary16, in: directory)
            let blocked = try writeFixture("01月", content: "not a folder", in: directory)

            do {
                _ = try Planner.makePlan(
                    folderURL: directory,
                    intervalMinutes: 1440,
                    timeZone: shanghai
                )
                Issue.record("Expected a blocked month-folder path")
            } catch let error as PlannerError {
                guard case .destinationBlocked(let url) = error else {
                    Issue.record("Unexpected error: \(error)")
                    return
                }
                #expect(url.lastPathComponent == blocked.lastPathComponent)
            } catch {
                Issue.record("Unexpected error type: \(error)")
            }
        }
    }

    @Test func xmpSwitchOffLeavesSidecarsAloneAndOnPairsThem() throws {
        try withTemporaryDirectory { directory in
            let photo = try writeFixture("IMG_20240501_100000.ARW", content: "raw", in: directory)
            let sidecar = try writeFixture("IMG_20240501_100000.xmp", content: "xmp", in: directory)

            let off = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai,
                moveXMPCompanions: false
            )
            #expect(off.movableCount == 1)
            #expect(off.xmpCount == 0)
            #expect(off.unclassified.isEmpty)
            #expect(off.groups.first?.moves.first?.companions.isEmpty == true)

            let on = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai,
                moveXMPCompanions: true
            )
            #expect(on.movableCount == 1)
            #expect(on.xmpCount == 1)
            #expect(on.unclassified.isEmpty)

            let move = try #require(on.groups.first?.moves.first)
            let companion = try #require(move.companions.first)
            #expect(move.companions.count == 1)
            #expect(companion.kind == .xmp)
            #expect(
                companion.source.resolvingSymlinksInPath()
                    == sidecar.resolvingSymlinksInPath()
            )
            #expect(companion.destinationFilename == "IMG_20240501_100000.xmp")
            #expect(companion.destination.deletingLastPathComponent().path
                == on.groups.first?.directoryURL.path)
            #expect(!companion.wasRenamed)

            // Planning is read-only for both the photo and its sidecar.
            #expect(FileManager.default.fileExists(atPath: photo.path))
            #expect(FileManager.default.fileExists(atPath: sidecar.path))
        }
    }

    @Test func xmpConflictSuffixesPhotoAndSidecarTogether() throws {
        try withTemporaryDirectory { directory in
            try writeFixture("IMG_20240501_100000.ARW", content: "new raw", in: directory)
            try writeFixture("IMG_20240501_100000.xmp", content: "new xmp", in: directory)
            let groupDirectory = directory
                .appendingPathComponent("2024-05-01 10.00 - 2024-05-01 11.00", isDirectory: true)
            try FileManager.default.createDirectory(at: groupDirectory, withIntermediateDirectories: true)
            let existingSidecar = try writeFixture(
                "IMG_20240501_100000.xmp",
                content: "existing xmp",
                in: groupDirectory
            )

            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai,
                moveXMPCompanions: true
            )
            let move = try #require(plan.groups.first?.moves.first)
            let companion = try #require(move.companions.first)

            #expect(move.wasRenamed)
            #expect(move.destinationFilename == "IMG_20240501_100000 (2).ARW")
            #expect(companion.wasRenamed)
            #expect(companion.destinationFilename == "IMG_20240501_100000 (2).xmp")
            #expect(try String(contentsOf: existingSidecar, encoding: .utf8) == "existing xmp")
        }
    }

    @Test func orphanAndAmbiguousXMPsStayInPlaceWithReasons() throws {
        try withTemporaryDirectory { directory in
            try writeFixture("IMG_20240501_100000.ARW", content: "raw", in: directory)
            try writeFixture("IMG_20240501_100000.CR2", content: "other raw", in: directory)
            try writeFixture("IMG_20240501_100000.xmp", content: "ambiguous", in: directory)
            try writeFixture("IMG_ORPHAN.xmp", content: "orphan 1", in: directory)
            try writeFixture("IMG_20240501_110000.xmp", content: "orphan 2", in: directory)

            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai,
                moveXMPCompanions: true
            )

            #expect(plan.movableCount == 2)
            #expect(plan.xmpCount == 0)
            #expect(plan.groups.first?.moves.allSatisfy { $0.companions.isEmpty } == true)

            let ambiguous = plan.unclassified.first { $0.filename == "IMG_20240501_100000.xmp" }
            #expect(ambiguous?.reason == .ambiguousXMP)
            #expect(plan.unclassified.filter { $0.reason == .orphanXMP }.map(\.filename).sorted() == [
                "IMG_20240501_110000.xmp",
                "IMG_ORPHAN.xmp"
            ])
            #expect(plan.unclassified.allSatisfy {
                $0.reason == .ambiguousXMP || $0.reason == .orphanXMP
            })
        }
    }

    @Test func sidecarBesideAnUnclassifiedPhotoStaysWithThatPhoto() throws {
        try withTemporaryDirectory { directory in
            try writeFixture("holiday.ARW", content: "raw", in: directory)
            try writeFixture("holiday.xmp", content: "xmp", in: directory)

            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai,
                moveXMPCompanions: true
            )

            #expect(plan.movableCount == 0)
            #expect(plan.xmpCount == 0)
            #expect(plan.unclassified.map(\.filename) == ["holiday.ARW"])
            #expect(plan.unclassified.first?.reason == .noValidDate)
            #expect(plan.unclassified.contains { $0.filename == "holiday.xmp" } == false)
        }
    }

    @Test func dailyBoundaryCanBeSetToTwoAM() throws {
        try withTemporaryDirectory { directory in
            try writeFixture("IMG_20240430_010000.JPG", in: directory)
            try writeFixture("IMG_20240501_015959.JPG", in: directory)
            try writeFixture("IMG_20240501_020000.JPG", in: directory)

            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai,
                dayStartMinutes: 120
            )

            #expect(plan.groups.map(\.directoryName) == [
                "2024-04-29 02.00 - 2024-04-30 02.00",
                "2024-04-30 02.00 - 2024-05-01 02.00",
                "2024-05-01 02.00 - 2024-05-02 02.00"
            ])
            #expect(plan.groups.map { $0.moves.map(\.filename) } == [
                ["IMG_20240430_010000.JPG"],
                ["IMG_20240501_015959.JPG"],
                ["IMG_20240501_020000.JPG"]
            ])
        }
    }

    @Test func customDayStartUsesWindowStartForMonthAndYearFolders() throws {
        try withTemporaryDirectory { directory in
            let days = [
                "20231220", "20231221", "20231222", "20231223",
                "20231224", "20231225", "20231226", "20231227",
                "20231228", "20231229", "20231230", "20231231",
                "20240101", "20240102", "20240103", "20240104"
            ]
            try writeDailyFixtures(days, time: "010000", in: directory)

            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai,
                dayStartMinutes: 120
            )

            #expect(plan.groups.count == 16)
            #expect(plan.usesMonthOrYearFolders)
            #expect(plan.groups[12].moves.first?.filename == "IMG_20240101_010000.JPG")
            #expect(plan.groups[12].relativeDirectoryPath
                == "2023/12月/2023-12-31 02.00 - 2024-01-01 02.00")
            #expect(plan.groups[13].moves.first?.filename == "IMG_20240102_010000.JPG")
            #expect(plan.groups[13].relativeDirectoryPath
                == "2024/01月/2024-01-01 02.00 - 2024-01-02 02.00")
        }
    }

    @Test func invalidDayStartAndNonDailyUseAreRejected() throws {
        try withTemporaryDirectory { directory in
            #expect(throws: PlannerError.invalidDayStartMinutes(1440)) {
                _ = try Planner.makePlan(
                    folderURL: directory,
                    intervalMinutes: 1440,
                    timeZone: shanghai,
                    dayStartMinutes: 1440
                )
            }
            #expect(throws: PlannerError.dayStartRequiresDailyInterval(120)) {
                _ = try Planner.makePlan(
                    folderURL: directory,
                    intervalMinutes: 60,
                    timeZone: shanghai,
                    dayStartMinutes: 120
                )
            }
        }
    }
}
