import Foundation

/// Moves the files in a plan and rolls back earlier moves if a later step fails.
///
/// Existing files at a destination are never overwritten. The planner avoids
/// collisions by choosing a suffixed name; the checks here also catch changes
/// made between the preview and the user's confirmation.
public enum FileMover {
    private struct MovedPair {
        let source: URL
        let destination: URL
        let timeSource: TimeSource
    }

    public static func execute(_ plan: SortPlan) throws -> MoveResult {
        let fileManager = FileManager.default

        // Validate the complete source list before creating anything. A file
        // added or removed after the preview is caught here or by the move.
        for group in plan.groups {
            for move in group.moves {
                var isDirectory: ObjCBool = false
                guard fileManager.fileExists(
                    atPath: move.source.path,
                    isDirectory: &isDirectory
                ), !isDirectory.boolValue else {
                    throw SortMoveError(
                        failedItem: move.source,
                        reason: "预览之后源文件已不存在，或不再是普通文件。"
                    )
                }
            }
        }

        var movedPairs: [MovedPair] = []
        var createdDirectories: [URL] = []

        do {
            for group in plan.groups {
                let directoryURL = group.directoryURL
                if fileManager.fileExists(atPath: directoryURL.path) {
                    let values = try? directoryURL.resourceValues(
                        forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
                    )
                    guard values?.isDirectory == true,
                          values?.isSymbolicLink != true else {
                        throw SortMoveError(
                            failedItem: directoryURL,
                            reason: "目标位置已存在同名项目，或目标文件夹是符号链接；为避免覆盖或写入其他位置，操作已停止。"
                        )
                    }
                } else {
                    try fileManager.createDirectory(
                        at: directoryURL,
                        withIntermediateDirectories: false
                    )
                    createdDirectories.append(directoryURL)
                }

                for move in group.moves {
                    guard !fileManager.fileExists(atPath: move.destination.path) else {
                        throw SortMoveError(
                            failedItem: move.destination,
                            reason: "目标位置已存在同名项目，未覆盖任何内容。"
                        )
                    }

                    var isDirectory: ObjCBool = false
                    guard fileManager.fileExists(
                        atPath: move.source.path,
                        isDirectory: &isDirectory
                    ), !isDirectory.boolValue else {
                        throw SortMoveError(
                            failedItem: move.source,
                            reason: "源文件已不存在，或不再是普通文件。"
                        )
                    }

                    do {
                        try fileManager.moveItem(at: move.source, to: move.destination)
                    } catch {
                        throw SortMoveError(
                            failedItem: move.source,
                            reason: error.localizedDescription
                        )
                    }
                    movedPairs.append(
                        MovedPair(
                            source: move.source,
                            destination: move.destination,
                            timeSource: move.timeSource
                        )
                    )
                }
            }
        } catch {
            let primary = error as? SortMoveError
                ?? SortMoveError(
                    failedItem: plan.rootURL,
                    reason: (error as NSError).localizedDescription
                )
            let rollbackFailures = rollback(
                movedPairs: movedPairs,
                createdDirectories: createdDirectories,
                fileManager: fileManager
            )
            throw SortMoveError(
                failedItem: primary.failedItem,
                reason: primary.reason,
                rollbackFailures: rollbackFailures
            )
        }

        let records = movedPairs.map { pair -> MoveRecord in
            let wasRenamed = pair.destination.lastPathComponent != pair.source.lastPathComponent
            return MoveRecord(
                source: pair.source,
                destination: pair.destination,
                wasRenamed: wasRenamed,
                timeSource: pair.timeSource
            )
        }

        return MoveResult(
            rootURL: plan.rootURL,
            intervalMinutes: plan.intervalMinutes,
            moved: records,
            createdDirectoryURLs: createdDirectories
        )
    }

    private static func rollback(
        movedPairs: [MovedPair],
        createdDirectories: [URL],
        fileManager: FileManager
    ) -> [String] {
        var failures: [String] = []

        for pair in movedPairs.reversed() {
            do {
                guard !fileManager.fileExists(atPath: pair.source.path) else {
                    throw NSError(
                        domain: "Shixu.Rollback",
                        code: 1,
                        userInfo: [
                            NSLocalizedDescriptionKey: "原位置已出现同名项目，未覆盖它"
                        ]
                    )
                }
                try fileManager.moveItem(at: pair.destination, to: pair.source)
            } catch {
                failures.append(
                    "\(pair.destination.path) → \(pair.source.path)：\(error.localizedDescription)"
                )
            }
        }

        // Only directories created by this execution are considered. removeItem
        // is called solely after confirming that the directory is empty.
        for directory in createdDirectories.reversed() {
            do {
                let contents = try fileManager.contentsOfDirectory(atPath: directory.path)
                if contents.isEmpty {
                    try fileManager.removeItem(at: directory)
                }
            } catch {
                failures.append(
                    "\(directory.path)：\(error.localizedDescription)"
                )
            }
        }

        return failures
    }
}
