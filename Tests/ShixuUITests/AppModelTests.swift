import Foundation
import PhotoSorterCore
import ShixuUI
import Testing
import UniformTypeIdentifiers

@Suite @MainActor
struct AppModelTests {
    private let shanghai = TimeZone(identifier: "Asia/Shanghai")!

    private func makeModel(
        choice: IntervalChoice = .oneHour,
        customMinutes: Int = 30,
        moveXMPCompanions: Bool? = nil,
        dayStartMinutes: Int? = nil
    ) -> (AppModel, UserDefaults, String) {
        let suite = "app.shixu.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let model = AppModel(
            defaults: defaults,
            timeZone: shanghai,
            choice: choice,
            customMinutes: customMinutes,
            moveXMPCompanions: moveXMPCompanions,
            dayStartMinutes: dayStartMinutes
        )
        return (model, defaults, suite)
    }

    private func withTemporaryFolder(_ body: (URL) async throws -> Void) async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ShixuModelTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        do {
            try await body(url)
            try? FileManager.default.removeItem(at: url)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw error
        }
    }

    private func write(_ name: String, in directory: URL) throws {
        try Data("fixture".utf8).write(to: directory.appendingPathComponent(name))
    }

    private func waitUntil(
        timeoutSeconds: Double = 6,
        _ condition: @MainActor () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while !condition() {
            if Date() > deadline {
                Issue.record("Timed out waiting for AppModel state")
                return
            }
            try await Task.sleep(nanoseconds: 25_000_000)
        }
    }

    @Test func droppingOneFolderShowsAPreview() async throws {
        try await withTemporaryFolder { folder in
            try write("IMG_20240501_100500.ARW", in: folder)
            try write("IMG_20240501_110500.ARW", in: folder)
            try write("notes.txt", in: folder)
            let (model, _, suite) = makeModel()
            defer { UserDefaults().removePersistentDomain(forName: suite) }

            let provider = NSItemProvider(object: folder as NSURL)
            #expect(provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier))
            #expect(model.acceptDrop(providers: [provider]))

            try await waitUntil {
                !model.isScanning && (model.plan != nil || model.errorMessage != nil)
            }

            #expect(model.errorMessage == nil)
            #expect(model.folderURL == folder.standardizedFileURL)
            let plan = try #require(model.plan)
            #expect(plan.movableCount == 2)
            #expect(plan.groups.count == 2)
            #expect(plan.unclassifiedCount == 1)
            #expect(model.expandedGroupIDs.count == 2)
        }
    }

    @Test func droppingMultipleItemsIsRejectedWithoutChangingTheFolder() async throws {
        try await withTemporaryFolder { folder in
            let (model, _, suite) = makeModel()
            defer { UserDefaults().removePersistentDomain(forName: suite) }
            let providers = [
                NSItemProvider(object: folder as NSURL),
                NSItemProvider(object: folder as NSURL)
            ]

            #expect(!model.acceptDrop(providers: providers))
            #expect(model.errorMessage?.contains("一次只能拖入一个文件夹") == true)
            #expect(model.folderURL == nil)
            #expect(model.plan == nil)
        }
    }

    @Test func droppingARegularFileIsRejected() async throws {
        try await withTemporaryFolder { folder in
            let file = folder.appendingPathComponent("IMG_20240501_100500.ARW")
            try Data("fixture".utf8).write(to: file)
            let (model, _, suite) = makeModel()
            defer { UserDefaults().removePersistentDomain(forName: suite) }

            #expect(model.acceptDrop(providers: [NSItemProvider(object: file as NSURL)]))
            try await waitUntil { model.errorMessage != nil }

            #expect(model.errorMessage?.contains("普通的文件夹") == true)
            #expect(model.folderURL == nil)
            #expect(model.plan == nil)
        }
    }

    @Test func changingChoiceAndCustomMinutesRebuildsThePreview() async throws {
        try await withTemporaryFolder { folder in
            try write("IMG_20240501_101000.ARW", in: folder)
            try write("IMG_20240501_124000.ARW", in: folder)
            let (model, defaults, suite) = makeModel()
            defer { UserDefaults().removePersistentDomain(forName: suite) }

            model.selectFolder(folder)
            try await waitUntil { !model.isScanning && model.plan != nil }
            #expect(model.plan?.groups.count == 2)

            model.setChoice(.custom)
            model.setCustomMinutes(150)
            try await waitUntil {
                !model.isScanning && model.plan?.intervalMinutes == 150
            }

            #expect(model.choice == .custom)
            #expect(model.customMinutes == 150)
            #expect(model.intervalMinutes == 150)
            #expect(model.intervalSummary == "每 150 分钟")
            #expect(model.plan?.groups.map(\.directoryName) == [
                "2024-05-01 10.00 - 2024-05-01 12.30",
                "2024-05-01 12.30 - 2024-05-01 15.00"
            ])
            #expect(defaults.string(forKey: "shixu.intervalChoice") == "custom")
            #expect(defaults.integer(forKey: "shixu.customMinutes") == 150)

            model.setCustomMinutes(0)
            #expect(model.customMinutes == 1)
            model.setCustomMinutes(5000)
            #expect(model.customMinutes == 1440)
        }
    }

    @Test func sortingThroughTheModelProducesAResultAndMovesFiles() async throws {
        try await withTemporaryFolder { folder in
            try write("IMG_20240501_100500.ARW", in: folder)
            try write("IMG_20240501_110500.ARW", in: folder)
            try write("holiday.jpg", in: folder)
            let (model, _, suite) = makeModel()
            defer { UserDefaults().removePersistentDomain(forName: suite) }

            model.selectFolder(folder)
            try await waitUntil { !model.isScanning && model.plan != nil }
            model.startSorting()
            try await waitUntil { !model.isSorting && model.result != nil }

            let result = try #require(model.result)
            #expect(result.movedCount == 2)
            #expect(result.moved.map(\.directoryName) == [
                "2024-05-01 10.00 - 2024-05-01 11.00",
                "2024-05-01 11.00 - 2024-05-01 12.00"
            ])
            #expect(model.plan == nil)
            #expect(model.errorMessage == nil)
            #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("holiday.jpg").path))
            #expect(!FileManager.default.fileExists(
                atPath: folder.appendingPathComponent("IMG_20240501_100500.ARW").path
            ))
            for record in result.moved {
                #expect(FileManager.default.fileExists(atPath: record.destination.path))
            }
        }
    }

    @Test func previewAndSortFallBackToEXIFWhenFilenameHasNoTime() async throws {
        try await withTemporaryFolder { folder in
            try writeJPEGWithOriginalDate(
                "holiday.JPG",
                in: folder,
                value: "2024:05:02 09:10:11"
            )
            let (model, _, suite) = makeModel()
            defer { UserDefaults().removePersistentDomain(forName: suite) }

            model.selectFolder(folder)
            try await waitUntil { !model.isScanning && model.plan != nil }

            let plan = try #require(model.plan)
            #expect(plan.movableCount == 1)
            #expect(plan.exifCount == 1)
            #expect(plan.groups.first?.directoryName == "2024-05-02 09.00 - 2024-05-02 10.00")
            #expect(plan.groups.first?.moves.first?.timeSource == .exifDateTimeOriginal)

            model.startSorting()
            try await waitUntil { !model.isSorting && model.result != nil }

            let result = try #require(model.result)
            #expect(result.exifCount == 1)
            #expect(result.moved.first?.timeSource == .exifDateTimeOriginal)
            #expect(
                FileManager.default.fileExists(
                    atPath: folder
                        .appendingPathComponent("2024-05-02 09.00 - 2024-05-02 10.00")
                        .appendingPathComponent("holiday.JPG")
                        .path
                )
            )
            #expect(model.errorMessage == nil)
        }
    }

    @Test func recursivePreviewAndUndoRestoreNestedFilesThroughTheModel() async throws {
        try await withTemporaryFolder { folder in
            let firstCamera = folder.appendingPathComponent("100LEICA", isDirectory: true)
            let secondCamera = folder.appendingPathComponent("106LEICA", isDirectory: true)
            for camera in [firstCamera, secondCamera] {
                try FileManager.default.createDirectory(at: camera, withIntermediateDirectories: true)
            }
            try write("IMG_20240501_100000.JPG", in: firstCamera)
            try write("IMG_20240501_100000.JPG", in: secondCamera)
            let (model, _, suite) = makeModel()
            defer { UserDefaults().removePersistentDomain(forName: suite) }

            model.selectFolder(folder)
            try await waitUntil { !model.isScanning && model.plan != nil }

            let plan = try #require(model.plan)
            #expect(plan.movableCount == 2)
            #expect(plan.renamedCount == 1)
            #expect(plan.groups.first?.moves.first?.sourceRelativePath
                == "100LEICA/IMG_20240501_100000.JPG")
            let groupDirectory = try #require(plan.groups.first?.directoryURL)

            model.startSorting()
            try await waitUntil { !model.isSorting && model.result != nil }
            #expect(FileManager.default.fileExists(atPath: groupDirectory.path))
            #expect(model.canUndo)

            model.undoLastSort()
            try await waitUntil {
                !model.isUndoing
                    && model.result == nil
                    && !model.isScanning
                    && model.plan != nil
                    && model.undoCompletionMessage != nil
            }

            #expect(!FileManager.default.fileExists(atPath: groupDirectory.path))
            #expect(FileManager.default.fileExists(
                atPath: firstCamera.appendingPathComponent("IMG_20240501_100000.JPG").path
            ))
            #expect(FileManager.default.fileExists(
                atPath: secondCamera.appendingPathComponent("IMG_20240501_100000.JPG").path
            ))
            #expect(model.undoCompletionMessage?.contains("已撤回刚才的整理") == true)
            #expect(model.undoCompletionMessage?.contains("2 个文件") == true)
            #expect(!model.canUndo)
            #expect(model.plan?.movableCount == 2)

            model.clearUndoCompletion()
            #expect(model.undoCompletionMessage == nil)
        }
    }

    @Test func failedUndoKeepsTheCompletionResultAndShowsAnError() async throws {
        try await withTemporaryFolder { folder in
            let camera = folder.appendingPathComponent("100LEICA", isDirectory: true)
            try FileManager.default.createDirectory(at: camera, withIntermediateDirectories: true)
            try write("IMG_20240501_100000.JPG", in: camera)
            let (model, _, suite) = makeModel()
            defer { UserDefaults().removePersistentDomain(forName: suite) }

            model.selectFolder(folder)
            try await waitUntil { !model.isScanning && model.plan != nil }
            let plan = try #require(model.plan)
            let destination = try #require(plan.groups.first?.moves.first?.destination)
            let originalPath = camera.appendingPathComponent("IMG_20240501_100000.JPG")
            model.startSorting()
            try await waitUntil { !model.isSorting && model.result != nil }
            try write("IMG_20240501_100000.JPG", in: camera)

            model.undoLastSort()
            try await waitUntil { !model.isUndoing && model.errorMessage != nil }

            #expect(model.errorMessage?.contains("已被同名项目占用") == true)
            #expect(model.result != nil)
            #expect(model.canUndo)
            #expect(FileManager.default.fileExists(atPath: destination.path))
            #expect(
                try String(contentsOf: originalPath, encoding: .utf8)
                    == "fixture"
            )
        }
    }

    @Test func yearMonthHierarchyThroughTheModelCanBeUndone() async throws {
        try await withTemporaryFolder { folder in
            let dayKeys = [
                "20240101", "20240102", "20240103",
                "20240201", "20240202",
                "20240301", "20240302", "20240303",
                "20240401",
                "20240501", "20240502",
                "20240601", "20240602",
                "20240701", "20240702", "20240703"
            ]
            for day in dayKeys {
                try write("IMG_\(day)_120000.JPG", in: folder)
            }
            let (model, _, suite) = makeModel(choice: .oneDay)
            defer { UserDefaults().removePersistentDomain(forName: suite) }

            model.selectFolder(folder)
            try await waitUntil { !model.isScanning && model.plan != nil }

            let plan = try #require(model.plan)
            #expect(plan.groups.count == 16)
            #expect(plan.usesMonthOrYearFolders)
            #expect(plan.groups.first?.relativeDirectoryPath
                == "2024/一月/2024-01-01 00.00 - 2024-01-02 00.00")

            model.startSorting()
            try await waitUntil { !model.isSorting && model.result != nil }
            #expect(model.result?.createdDirectoryURLs.count == 24)
            let yearFolder = folder.appendingPathComponent("2024", isDirectory: true)
            #expect(FileManager.default.fileExists(atPath: yearFolder.path))

            model.undoLastSort()
            try await waitUntil {
                !model.isUndoing
                    && model.result == nil
                    && !model.isScanning
                    && model.plan != nil
                    && model.undoCompletionMessage != nil
            }

            #expect(!FileManager.default.fileExists(atPath: yearFolder.path))
            #expect(model.plan?.movableCount == 16)
            #expect(model.errorMessage == nil)
        }
    }

    @Test func xmpSwitchDefaultsOffPersistsAndReplans() async throws {
        try await withTemporaryFolder { folder in
            try write("IMG_20240501_100000.ARW", in: folder)
            try write("IMG_20240501_100000.xmp", in: folder)
            let (model, defaults, suite) = makeModel()
            defer { UserDefaults().removePersistentDomain(forName: suite) }

            #expect(!model.moveXMPCompanions)
            model.selectFolder(folder)
            try await waitUntil { !model.isScanning && model.plan != nil }
            #expect(model.plan?.movableCount == 1)
            #expect(model.plan?.xmpCount == 0)
            #expect(model.plan?.unclassified.isEmpty == true)

            model.setMoveXMPCompanions(true)
            try await waitUntil {
                !model.isScanning
                    && model.plan?.xmpCount == 1
                    && model.moveXMPCompanions
            }
            let move = try #require(model.plan?.groups.first?.moves.first)
            #expect(move.companions.map(\.sourceFilename) == ["IMG_20240501_100000.xmp"])
            #expect(defaults.bool(forKey: "shixu.moveXMPCompanions"))

            // The preference is read back from UserDefaults by a new instance.
            let reloaded = AppModel(
                defaults: defaults,
                timeZone: shanghai,
                choice: .oneHour,
                customMinutes: 30
            )
            #expect(reloaded.moveXMPCompanions)

            model.setMoveXMPCompanions(false)
            try await waitUntil {
                !model.isScanning
                    && model.plan?.xmpCount == 0
                    && !model.moveXMPCompanions
            }
            #expect(model.plan?.movableCount == 1)
            #expect(model.plan?.groups.first?.moves.first?.companions.isEmpty == true)
        }
    }

    @Test func xmpCompanionMoveAndUndoThroughTheModel() async throws {
        try await withTemporaryFolder { folder in
            let photoPath = folder.appendingPathComponent("IMG_20240501_100000.ARW")
            let xmpPath = folder.appendingPathComponent("IMG_20240501_100000.xmp")
            try write(photoPath.lastPathComponent, in: folder)
            try write(xmpPath.lastPathComponent, in: folder)
            let (model, _, suite) = makeModel(moveXMPCompanions: true)
            defer { UserDefaults().removePersistentDomain(forName: suite) }

            model.selectFolder(folder)
            try await waitUntil { !model.isScanning && model.plan?.xmpCount == 1 }
            let groupDirectory = try #require(model.plan?.groups.first?.directoryURL)
            model.startSorting()
            try await waitUntil { !model.isSorting && model.result != nil }

            let result = try #require(model.result)
            let companion = try #require(result.moved.first?.companions.first)
            #expect(result.xmpCount == 1)
            #expect(!FileManager.default.fileExists(atPath: photoPath.path))
            #expect(!FileManager.default.fileExists(atPath: xmpPath.path))
            #expect(FileManager.default.fileExists(atPath: companion.destination.path))

            model.undoLastSort()
            try await waitUntil {
                !model.isUndoing
                    && model.result == nil
                    && !model.isScanning
                    && model.plan != nil
                    && model.undoCompletionMessage != nil
            }

            #expect(FileManager.default.fileExists(atPath: photoPath.path))
            #expect(FileManager.default.fileExists(atPath: xmpPath.path))
            #expect(!FileManager.default.fileExists(atPath: groupDirectory.path))
            #expect(model.undoCompletionMessage?.contains("XMP") == true)
            #expect(model.errorMessage == nil)
        }
    }

    @Test func customDayStartPersistsAndRescansOnlyForOneDay() async throws {
        try await withTemporaryFolder { folder in
            try write("IMG_20240501_013000.JPG", in: folder)
            try write("IMG_20240501_023000.JPG", in: folder)
            let (model, defaults, suite) = makeModel(choice: .oneDay)
            defer { UserDefaults().removePersistentDomain(forName: suite) }

            #expect(model.dayStartMinutes == 0)
            model.selectFolder(folder)
            try await waitUntil { !model.isScanning && model.plan != nil }
            #expect(model.plan?.groups.count == 1)
            #expect(model.plan?.groups.first?.directoryName
                == "2024-05-01 00.00 - 2024-05-02 00.00")

            model.setDayStartMinutes(120)
            try await waitUntil {
                !model.isScanning
                    && model.plan?.intervalMinutes == 1440
                    && model.plan?.groups.count == 2
            }
            #expect(model.dayStartMinutes == 120)
            #expect(model.intervalSummary == "每天 02:00 起")
            #expect(model.intervalDetail == "每天从 02:00 开始，到次日同一时间")
            #expect(model.plan?.groups.map(\.directoryName) == [
                "2024-04-30 02.00 - 2024-05-01 02.00",
                "2024-05-01 02.00 - 2024-05-02 02.00"
            ])
            #expect(model.plan?.groups.map(\.moves.count) == [1, 1])
            #expect(defaults.integer(forKey: "shixu.dayStartMinutes") == 120)

            let reloaded = AppModel(
                defaults: defaults,
                timeZone: shanghai,
                choice: .oneDay,
                customMinutes: 30
            )
            #expect(reloaded.dayStartMinutes == 120)

            // The stored day start does not affect non-daily intervals.
            model.setChoice(.sixHours)
            try await waitUntil {
                !model.isScanning && model.plan?.intervalMinutes == 360
            }
            #expect(model.plan?.groups.count == 1)
            #expect(model.plan?.groups.first?.directoryName
                == "2024-05-01 00.00 - 2024-05-01 06.00")

            model.setChoice(.oneDay)
            try await waitUntil {
                !model.isScanning
                    && model.plan?.intervalMinutes == 1440
                    && model.plan?.groups.count == 2
            }
            #expect(model.plan?.groups.first?.directoryName
                == "2024-04-30 02.00 - 2024-05-01 02.00")
        }
    }

    @Test func packageBundleIsNotAcceptedAsAFolder() async throws {
        try await withTemporaryFolder { folder in
            let package = folder.appendingPathComponent("Demo.app", isDirectory: true)
            try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
            try write("IMG_20240501_100500.ARW", in: package)
            let (model, _, suite) = makeModel()
            defer { UserDefaults().removePersistentDomain(forName: suite) }

            model.selectFolder(package)

            #expect(model.folderURL == nil)
            #expect(model.plan == nil)
            #expect(model.errorMessage?.contains("普通") == true)
        }
    }
}
