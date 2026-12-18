import Foundation
import ImageIO
import Testing
@testable import PhotoSorterCore

@Suite struct FileMoverTests {
    @Test func executeMovesFilesAndLeavesUnclassifiedFilesUntouched() throws {
        try withTemporaryDirectory { directory in
            let first = try writeFixture("IMG_20240501_100500.ARW", content: "first", in: directory)
            let second = try writeFixture("IMG_20240501_110500.ARW", content: "second", in: directory)
            let notes = try writeFixture("notes.txt", content: "notes", in: directory)
            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai
            )

            let result = try FileMover.execute(plan)

            #expect(result.movedCount == 2)
            #expect(result.renamedCount == 0)
            #expect(result.createdDirectoryURLs.count == 2)
            #expect(!FileManager.default.fileExists(atPath: first.path))
            #expect(!FileManager.default.fileExists(atPath: second.path))
            #expect(FileManager.default.fileExists(atPath: notes.path))
            #expect(try String(contentsOf: plan.groups[0].moves[0].destination, encoding: .utf8) == "first")
            #expect(try String(contentsOf: plan.groups[1].moves[0].destination, encoding: .utf8) == "second")
            #expect(result.moved.map(\.directoryName) == [
                "2024-05-01 10.00 - 2024-05-01 11.00",
                "2024-05-01 11.00 - 2024-05-01 12.00"
            ])
        }
    }

    @Test func executePreservesExistingFileAndMovesWithSuffixedName() throws {
        try withTemporaryDirectory { directory in
            let sourceName = "IMG_20240501_100000.ARW"
            try writeFixture(sourceName, content: "source", in: directory)
            let groupName = "2024-05-01 10.00 - 2024-05-01 11.00"
            let groupDirectory = directory.appendingPathComponent(groupName, isDirectory: true)
            try FileManager.default.createDirectory(at: groupDirectory, withIntermediateDirectories: true)
            let existing = try writeFixture(sourceName, content: "existing", in: groupDirectory)
            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai
            )

            let result = try FileMover.execute(plan)

            #expect(result.movedCount == 1)
            #expect(result.renamedCount == 1)
            #expect(result.createdDirectoryURLs.isEmpty)
            #expect(try String(contentsOf: existing, encoding: .utf8) == "existing")
            let moved = try #require(result.moved.first)
            #expect(moved.destination.lastPathComponent == "IMG_20240501_100000 (2).ARW")
            #expect(try String(contentsOf: moved.destination, encoding: .utf8) == "source")
        }
    }

    @Test func executePreservesEXIFTimeSourceInTheResult() throws {
        try withTemporaryDirectory { directory in
            let source = try writeJPEGFixture(
                "holiday.JPG",
                in: directory,
                exif: [kCGImagePropertyExifDateTimeOriginal: "2024:05:02 09:10:11"]
            )
            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai
            )

            let result = try FileMover.execute(plan)

            #expect(result.movedCount == 1)
            #expect(result.exifCount == 1)
            #expect(result.moved.first?.timeSource == .exifDateTimeOriginal)
            #expect(!FileManager.default.fileExists(atPath: source.path))
            #expect(
                FileManager.default.fileExists(
                    atPath: directory
                        .appendingPathComponent("2024-05-02 09.00 - 2024-05-02 10.00")
                        .appendingPathComponent("holiday.JPG")
                        .path
                )
            )

            let undoResult = try FileMover.undo(result)
            #expect(undoResult.restoredCount == 1)
            #expect(undoResult.removedDirectoryURLs.count == 1)
            #expect(FileManager.default.fileExists(atPath: source.path))
            #expect(!FileManager.default.fileExists(
                atPath: directory
                    .appendingPathComponent("2024-05-02 09.00 - 2024-05-02 10.00")
                    .path
            ))
        }
    }

    @Test func undoRestoresNestedDuplicatesAndRemovesNewFolders() throws {
        try withTemporaryDirectory { directory in
            let firstFolder = directory.appendingPathComponent("100LEICA", isDirectory: true)
            let secondFolder = directory.appendingPathComponent("106LEICA", isDirectory: true)
            for folder in [firstFolder, secondFolder] {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            }
            let firstSource = try writeFixture(
                "IMG_20240501_100000.JPG",
                content: "first",
                in: firstFolder
            )
            let secondSource = try writeFixture(
                "IMG_20240501_100000.JPG",
                content: "second",
                in: secondFolder
            )
            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai
            )

            let result = try FileMover.execute(plan)
            let group = try #require(plan.groups.first)
            #expect(result.movedCount == 2)
            #expect(result.moved.map(\.destination.lastPathComponent) == [
                "IMG_20240501_100000.JPG",
                "IMG_20240501_100000 (2).JPG"
            ])
            #expect(result.createdDirectoryURLs == [group.directoryURL])

            let undoResult = try FileMover.undo(result)

            #expect(undoResult.restoredCount == 2)
            #expect(undoResult.removedDirectoryURLs == [group.directoryURL])
            #expect(!FileManager.default.fileExists(atPath: group.directoryURL.path))
            #expect(try String(contentsOf: firstSource, encoding: .utf8) == "first")
            #expect(try String(contentsOf: secondSource, encoding: .utf8) == "second")
            #expect(FileManager.default.fileExists(atPath: firstFolder.path))
            #expect(FileManager.default.fileExists(atPath: secondFolder.path))
        }
    }

    @Test func undoRefusesWhenAnOriginalPathIsOccupied() throws {
        try withTemporaryDirectory { directory in
            let cameraFolder = directory.appendingPathComponent("100LEICA", isDirectory: true)
            try FileManager.default.createDirectory(at: cameraFolder, withIntermediateDirectories: true)
            try writeFixture("IMG_20240501_100000.ARW", content: "source", in: cameraFolder)
            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai
            )
            let result = try FileMover.execute(plan)
            let destination = try #require(result.moved.first?.destination)
            let blocker = try writeFixture(
                "IMG_20240501_100000.ARW",
                content: "blocker",
                in: cameraFolder
            )

            do {
                _ = try FileMover.undo(result)
                Issue.record("Expected undo to refuse an occupied original path")
            } catch let error as SortMoveError {
                #expect(error.reason.contains("已被同名项目占用"))
                #expect(error.rollbackFailures.isEmpty)
            } catch {
                Issue.record("Unexpected error type: \(error)")
            }

            #expect(try String(contentsOf: blocker, encoding: .utf8) == "blocker")
            #expect(FileManager.default.fileExists(atPath: destination.path))
            #expect(FileManager.default.fileExists(atPath: destination.deletingLastPathComponent().path))
        }
    }

    @Test func undoRefusesAllMovesWhenOneSortedFileIsMissing() throws {
        try withTemporaryDirectory { directory in
            try writeFixture("IMG_20240501_100000.ARW", content: "first", in: directory)
            try writeFixture("IMG_20240501_100500.ARW", content: "second", in: directory)
            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai
            )
            let result = try FileMover.execute(plan)
            let groupDirectory = try #require(plan.groups.first?.directoryURL)
            try FileManager.default.removeItem(at: result.moved[0].destination)

            do {
                _ = try FileMover.undo(result)
                Issue.record("Expected undo to fail when a sorted file is missing")
            } catch let error as SortMoveError {
                #expect(error.reason.contains("已不存在"))
                #expect(error.rollbackFailures.isEmpty)
            } catch {
                Issue.record("Unexpected error type: \(error)")
            }

            // Preflight aborts the whole undo, so the other file is still sorted.
            #expect(FileManager.default.fileExists(atPath: result.moved[1].destination.path))
            #expect(!FileManager.default.fileExists(atPath: result.moved[1].source.path))
            #expect(FileManager.default.fileExists(atPath: groupDirectory.path))
        }
    }

    @Test func undoLeavesPreexistingFolderAndExistingFileUntouched() throws {
        try withTemporaryDirectory { directory in
            let sourceName = "IMG_20240501_100000.ARW"
            let source = try writeFixture(sourceName, content: "source", in: directory)
            let groupName = "2024-05-01 10.00 - 2024-05-01 11.00"
            let groupDirectory = directory.appendingPathComponent(groupName, isDirectory: true)
            try FileManager.default.createDirectory(at: groupDirectory, withIntermediateDirectories: true)
            let existing = try writeFixture(sourceName, content: "existing", in: groupDirectory)
            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai
            )
            let result = try FileMover.execute(plan)
            let movedDestination = try #require(result.moved.first?.destination)
            #expect(result.createdDirectoryURLs.isEmpty)

            let undoResult = try FileMover.undo(result)

            #expect(undoResult.removedDirectoryURLs.isEmpty)
            #expect(FileManager.default.fileExists(atPath: groupDirectory.path))
            #expect(FileManager.default.fileExists(atPath: existing.path))
            #expect(try String(contentsOf: existing, encoding: .utf8) == "existing")
            #expect(!FileManager.default.fileExists(atPath: movedDestination.path))
            #expect(try String(contentsOf: source, encoding: .utf8) == "source")
        }
    }

    @Test func midwayFailureRollsBackEarlierMoveAndKeepsBlocker() throws {
        try withTemporaryDirectory { directory in
            let first = try writeFixture("IMG_20240501_100500.ARW", content: "first", in: directory)
            try writeFixture("IMG_20240501_100600.ARW", content: "second", in: directory)
            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai
            )
            let group = try #require(plan.groups.first)
            try FileManager.default.createDirectory(
                at: group.directoryURL,
                withIntermediateDirectories: true
            )
            let blocker = try writeFixture(
                group.moves[1].destination.lastPathComponent,
                content: "blocker",
                in: group.directoryURL
            )

            do {
                _ = try FileMover.execute(plan)
                Issue.record("Expected a mid-way move failure")
            } catch let error as SortMoveError {
                #expect(error.rollbackFailures.isEmpty)
            } catch {
                Issue.record("Unexpected error type: \(error)")
            }

            #expect(FileManager.default.fileExists(atPath: first.path))
            #expect(!FileManager.default.fileExists(atPath: group.moves[0].destination.path))
            #expect(FileManager.default.fileExists(atPath: group.moves[1].source.path))
            #expect(try String(contentsOf: blocker, encoding: .utf8) == "blocker")
        }
    }

    @Test func midwayFailureRemovesNewlyCreatedEmptyFolder() throws {
        try withTemporaryDirectory { directory in
            let source = try writeFixture("IMG_20240501_100500.ARW", content: "first", in: directory)
            try writeFixture("IMG_20240501_110500.ARW", content: "second", in: directory)
            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai
            )
            #expect(plan.groups.count == 2)
            // Make the second group's folder path impossible to create. The
            // first group's newly created folder must be removed on rollback.
            try writeFixture(plan.groups[1].directoryName, content: "blocker", in: directory)

            #expect(throws: SortMoveError.self) {
                _ = try FileMover.execute(plan)
            }

            #expect(FileManager.default.fileExists(atPath: source.path))
            #expect(!FileManager.default.fileExists(atPath: plan.groups[0].directoryURL.path))
            #expect(!FileManager.default.fileExists(atPath: plan.groups[0].moves[0].destination.path))
            #expect(FileManager.default.fileExists(atPath: plan.groups[1].moves[0].source.path))
        }
    }

    @Test func missingSourceIsDetectedBeforeAnyFolderIsCreated() throws {
        try withTemporaryDirectory { directory in
            let first = try writeFixture("IMG_20240501_100500.ARW", in: directory)
            let second = try writeFixture("IMG_20240501_110500.ARW", in: directory)
            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai
            )
            try FileManager.default.removeItem(at: second)

            #expect(throws: SortMoveError.self) {
                _ = try FileMover.execute(plan)
            }

            #expect(FileManager.default.fileExists(atPath: first.path))
            #expect(!FileManager.default.fileExists(atPath: plan.groups[0].directoryURL.path))
            #expect(!FileManager.default.fileExists(atPath: plan.groups[1].directoryURL.path))
        }
    }

    @Test func executeAndUndoYearMonthDateHierarchy() throws {
        try withTemporaryDirectory { directory in
            let dayKeys = [
                "20240101", "20240102", "20240103",
                "20240201", "20240202",
                "20240301", "20240302", "20240303",
                "20240401",
                "20240501", "20240502",
                "20240601", "20240602",
                "20240701", "20240702", "20240703"
            ]
            try writeDailyFixtures(dayKeys, in: directory)
            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 1440,
                timeZone: shanghai
            )
            #expect(plan.groups.count == 16)

            let result = try FileMover.execute(plan)

            #expect(result.movedCount == 16)
            // One year + seven months + sixteen date folders.
            #expect(result.createdDirectoryURLs.count == 24)
            let firstDestination = try #require(result.moved.first?.destination)
            #expect(firstDestination.path.contains(
                "/2024/01月/2024-01-01 00.00 - 2024-01-02 00.00/IMG_20240101_120000.JPG"
            ))
            let yearFolder = directory.appendingPathComponent("2024", isDirectory: true)
            #expect(FileManager.default.fileExists(atPath: yearFolder.path))

            let undoResult = try FileMover.undo(result)

            #expect(undoResult.restoredCount == 16)
            #expect(undoResult.removedDirectoryURLs.count == 24)
            #expect(!FileManager.default.fileExists(atPath: yearFolder.path))
            let remaining = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
            #expect(remaining == dayKeys.map { "IMG_\($0)_120000.JPG" }.sorted())
        }
    }

    @Test func executeMovesXMPWithPhotoAndUndoRestoresBoth() throws {
        try withTemporaryDirectory { directory in
            let photo = try writeFixture("IMG_20240501_100000.ARW", content: "raw", in: directory)
            let sidecar = try writeFixture("IMG_20240501_100000.xmp", content: "xmp", in: directory)
            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai,
                moveXMPCompanions: true
            )

            let result = try FileMover.execute(plan)
            let record = try #require(result.moved.first)
            let companion = try #require(record.companions.first)

            #expect(result.movedCount == 1)
            #expect(result.xmpCount == 1)
            #expect(companion.destination.deletingLastPathComponent().path
                == record.destination.deletingLastPathComponent().path)
            #expect(!FileManager.default.fileExists(atPath: photo.path))
            #expect(!FileManager.default.fileExists(atPath: sidecar.path))
            #expect(FileManager.default.fileExists(atPath: record.destination.path))
            #expect(FileManager.default.fileExists(atPath: companion.destination.path))

            let undoResult = try FileMover.undo(result)
            #expect(undoResult.restoredCount == 1)
            #expect(undoResult.restoredXMPCount == 1)
            #expect(FileManager.default.fileExists(atPath: photo.path))
            #expect(FileManager.default.fileExists(atPath: sidecar.path))
            #expect(try String(contentsOf: photo, encoding: .utf8) == "raw")
            #expect(try String(contentsOf: sidecar, encoding: .utf8) == "xmp")
            #expect(!FileManager.default.fileExists(atPath: record.destination.path))
            #expect(!FileManager.default.fileExists(atPath: companion.destination.path))
        }
    }

    @Test func companionConflictAfterPreviewRollsBackPhoto() throws {
        try withTemporaryDirectory { directory in
            let photo = try writeFixture("IMG_20240501_100000.ARW", content: "raw", in: directory)
            let sidecar = try writeFixture("IMG_20240501_100000.xmp", content: "xmp", in: directory)
            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai,
                moveXMPCompanions: true
            )
            let move = try #require(plan.groups.first?.moves.first)
            let companion = try #require(move.companions.first)
            try FileManager.default.createDirectory(
                at: companion.destination.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let blocker = try writeFixture(
                companion.destination.lastPathComponent,
                content: "blocker",
                in: companion.destination.deletingLastPathComponent()
            )

            do {
                _ = try FileMover.execute(plan)
                Issue.record("Expected the XMP destination conflict to stop the move")
            } catch let error as SortMoveError {
                #expect(error.reason.contains("XMP"))
                #expect(error.rollbackFailures.isEmpty)
            } catch {
                Issue.record("Unexpected error type: \(error)")
            }

            #expect(FileManager.default.fileExists(atPath: photo.path))
            #expect(FileManager.default.fileExists(atPath: sidecar.path))
            #expect(!FileManager.default.fileExists(atPath: move.destination.path))
            #expect(FileManager.default.fileExists(atPath: companion.destination.path))
            #expect(try String(contentsOf: blocker, encoding: .utf8) == "blocker")
        }
    }

    @Test func undoRefusesWhenMovedXMPIsMissing() throws {
        try withTemporaryDirectory { directory in
            try writeFixture("IMG_20240501_100000.ARW", content: "raw", in: directory)
            try writeFixture("IMG_20240501_100000.xmp", content: "xmp", in: directory)
            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai,
                moveXMPCompanions: true
            )
            let result = try FileMover.execute(plan)
            let record = try #require(result.moved.first)
            let companion = try #require(record.companions.first)
            try FileManager.default.removeItem(at: companion.destination)

            do {
                _ = try FileMover.undo(result)
                Issue.record("Expected undo to fail when a moved XMP is missing")
            } catch let error as SortMoveError {
                #expect(error.reason.contains("已不存在"))
                #expect(error.rollbackFailures.isEmpty)
            } catch {
                Issue.record("Unexpected error type: \(error)")
            }

            // Preflight aborts the complete undo: the photo stays sorted.
            #expect(FileManager.default.fileExists(atPath: record.destination.path))
            #expect(!FileManager.default.fileExists(atPath: record.source.path))
            #expect(FileManager.default.fileExists(
                atPath: record.destination.deletingLastPathComponent().path
            ))
        }
    }

    @Test func undoRecreatesDeletedSourceDirectoriesAndRestoresXMP() throws {
        try withTemporaryDirectory { directory in
            let tripDirectory = directory.appendingPathComponent("trip", isDirectory: true)
            let sourceDirectory = tripDirectory.appendingPathComponent("day1", isDirectory: true)
            try FileManager.default.createDirectory(
                at: sourceDirectory,
                withIntermediateDirectories: true
            )
            try writeFixture("IMG_20240501_100000.ARW", content: "raw", in: sourceDirectory)
            try writeFixture("IMG_20240501_100000.xmp", content: "xmp", in: sourceDirectory)

            let plan = try Planner.makePlan(
                folderURL: directory,
                intervalMinutes: 60,
                timeZone: shanghai,
                moveXMPCompanions: true
            )
            let result = try FileMover.execute(plan)
            #expect(try FileManager.default.contentsOfDirectory(atPath: sourceDirectory.path).isEmpty)

            // Simulate the user deleting the now-empty source folders.
            try FileManager.default.removeItem(at: sourceDirectory)
            try FileManager.default.removeItem(at: tripDirectory)
            #expect(!FileManager.default.fileExists(atPath: sourceDirectory.path))

            let undoResult = try FileMover.undo(result)

            #expect(undoResult.recreatedCount == 2)
            #expect(undoResult.recreatedDirectoryURLs.map(\.lastPathComponent)
                == ["trip", "day1"])
            #expect(try String(
                contentsOf: sourceDirectory.appendingPathComponent("IMG_20240501_100000.ARW"),
                encoding: .utf8
            ) == "raw")
            #expect(try String(
                contentsOf: sourceDirectory.appendingPathComponent("IMG_20240501_100000.xmp"),
                encoding: .utf8
            ) == "xmp")
            #expect(undoResult.restoredXMPCount == 1)
            #expect(result.createdDirectoryURLs.allSatisfy {
                !FileManager.default.fileExists(atPath: $0.path)
            })
        }
    }
}
