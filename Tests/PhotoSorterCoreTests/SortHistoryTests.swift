import Foundation
import Testing
import PhotoSorterCore

@Suite struct SortHistoryTests {
    @Test func missingHistoryFileLoadsAsEmpty() throws {
        try withTemporaryDirectory { directory in
            let store = SortHistoryStore(fileURL: directory.appendingPathComponent("history.json"))

            let entries = try store.load()
            #expect(entries.isEmpty)
        }
    }

    @Test func historyEntriesRoundTripWithCompanionsAndUndoStatus() throws {
        try withTemporaryDirectory { directory in
            let root = directory.appendingPathComponent("春日外拍", isDirectory: true)
            let source = root.appendingPathComponent("100LEICA/IMG_20240501_100000.ARW")
            let destination = root.appendingPathComponent(
                "2024-05-01 10.00 - 2024-05-01 11.00/IMG_20240501_100000 (2).ARW"
            )
            let xmpSource = root.appendingPathComponent("100LEICA/IMG_20240501_100000.xmp")
            let xmpDestination = destination
                .deletingLastPathComponent()
                .appendingPathComponent("IMG_20240501_100000 (2).xmp")
            let createdAt = Date(timeIntervalSince1970: 1_714_540_000)
            let undoneAt = Date(timeIntervalSince1970: 1_714_650_000)
            let result = MoveResult(
                rootURL: root,
                intervalMinutes: 60,
                moved: [
                    MoveRecord(
                        source: source,
                        destination: destination,
                        wasRenamed: true,
                        timeSource: .exifDateTimeOriginal,
                        companions: [
                            CompanionMove(
                                source: xmpSource,
                                destination: xmpDestination,
                                kind: .xmp,
                                wasRenamed: true
                            )
                        ]
                    )
                ],
                createdDirectoryURLs: [destination.deletingLastPathComponent()]
            )
            let entry = SortHistoryEntry(
                id: UUID(uuidString: "8A6B0F36-5DD8-4EDE-8EC6-EBB9C4E7B6DB")!,
                completedAt: createdAt,
                result: result
            )
            var undone = entry
            undone.undoneAt = undoneAt
            let store = SortHistoryStore(
                fileURL: directory.appendingPathComponent("nested/history.json")
            )

            try store.save([entry, undone])
            let loaded = try store.load()

            #expect(loaded == [entry, undone])
            #expect(loaded[0].isUndone == false)
            #expect(loaded[1].isUndone)
            #expect(loaded[1].undoneAt == undoneAt)
            #expect(loaded[0].result.xmpCount == 1)
            #expect(loaded[0].result.renamedCount == 1)
        }
    }

    @Test func corruptHistoryFileReportsReadFailure() throws {
        try withTemporaryDirectory { directory in
            let fileURL = directory.appendingPathComponent("history.json")
            try writeFixture("history.json", content: "not json", in: directory)
            let store = SortHistoryStore(fileURL: fileURL)

            do {
                _ = try store.load()
                Issue.record("Expected corrupt history to throw a read failure")
            } catch let error as SortHistoryStoreError {
                guard case .readFailed(let url, let detail) = error else {
                    Issue.record("Unexpected history error: \(error)")
                    return
                }
                #expect(url == fileURL)
                #expect(!detail.isEmpty)
            } catch {
                Issue.record("Unexpected error type: \(error)")
            }
        }
    }
}
