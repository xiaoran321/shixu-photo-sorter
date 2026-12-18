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
        var companions: [CompanionMove] = []
    }

    private struct RestoredPair {
        let originalSource: URL
        let sortedDestination: URL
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
                for companion in move.companions {
                    var companionIsDirectory: ObjCBool = false
                    guard fileManager.fileExists(
                        atPath: companion.source.path,
                        isDirectory: &companionIsDirectory
                    ), !companionIsDirectory.boolValue else {
                        throw SortMoveError(
                            failedItem: companion.source,
                            reason: "预览之后 XMP 附属文件已不存在，或不再是普通文件。"
                        )
                    }
                }
            }
        }

        var movedPairs: [MovedPair] = []
        var createdDirectories: [URL] = []

        do {
            for group in plan.groups {
                // A target may now be nested as year/month/date. Create the
                // whole chain in order and remember every directory this
                // execution created so rollback and undo can remove them only
                // when they are empty.
                let chain = try destinationDirectoryChain(
                    directoryURL: group.directoryURL,
                    root: plan.rootURL
                )
                for directoryURL in chain {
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

                    for companion in move.companions {
                        guard !fileManager.fileExists(atPath: companion.destination.path) else {
                            throw SortMoveError(
                                failedItem: companion.destination,
                                reason: "目标位置已存在同名 XMP，未覆盖任何内容。"
                            )
                        }
                        var companionIsDirectory: ObjCBool = false
                        guard fileManager.fileExists(
                            atPath: companion.source.path,
                            isDirectory: &companionIsDirectory
                        ), !companionIsDirectory.boolValue else {
                            throw SortMoveError(
                                failedItem: companion.source,
                                reason: "XMP 附属文件已不存在，或不再是普通文件。"
                            )
                        }
                        do {
                            try fileManager.moveItem(
                                at: companion.source,
                                to: companion.destination
                            )
                        } catch {
                            throw SortMoveError(
                                failedItem: companion.source,
                                reason: error.localizedDescription
                            )
                        }
                        movedPairs[movedPairs.count - 1].companions.append(companion)
                    }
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
                timeSource: pair.timeSource,
                companions: pair.companions
            )
        }

        return MoveResult(
            rootURL: plan.rootURL,
            intervalMinutes: plan.intervalMinutes,
            moved: records,
            createdDirectoryURLs: createdDirectories
        )
    }

    /// Returns the directory chain from just below `root` down to the final
    /// date folder. For a flat plan this contains one URL; for a month layout
    /// it contains month and date folders; for a year layout it contains year,
    /// month and date folders.
    private static func destinationDirectoryChain(
        directoryURL: URL,
        root: URL
    ) throws -> [URL] {
        let rootComponents = root.standardizedFileURL.pathComponents
        let destinationComponents = directoryURL.standardizedFileURL.pathComponents
        guard destinationComponents.starts(with: rootComponents),
              destinationComponents.count > rootComponents.count else {
            throw SortMoveError(
                failedItem: directoryURL,
                reason: "目标文件夹不在所选根目录下，操作已停止。"
            )
        }

        var current = root.standardizedFileURL
        var chain: [URL] = []
        for component in destinationComponents.dropFirst(rootComponents.count) {
            current.appendPathComponent(component, isDirectory: true)
            chain.append(current)
        }
        return chain
    }

    /// Reverses a completed move: every file goes back to its exact original
    /// path, and only time folders created by that execution are removed if
    /// they are now empty.
    ///
    /// The complete undo is preflighted before anything is moved. Missing
    /// sorted files and occupied original paths therefore abort the undo
    /// without overwriting anything or partially restoring files. Source
    /// subfolders that were emptied by the original sort and later deleted are
    /// safely recreated below the still-existing selected root.
    public static func undo(_ result: MoveResult) throws -> UndoResult {
        let fileManager = FileManager.default

        var rootIsDirectory: ObjCBool = false
        guard fileManager.fileExists(
            atPath: result.rootURL.path,
            isDirectory: &rootIsDirectory
        ), rootIsDirectory.boolValue else {
            throw SortMoveError(
                failedItem: result.rootURL,
                reason: "原来的大文件夹已不存在，无法撤回。"
            )
        }

        var missingSourceDirectoriesByPath: [String: URL] = [:]
        for record in result.moved {
            let missing = try validateUndoItem(
                source: record.source,
                destination: record.destination,
                root: result.rootURL,
                fileManager: fileManager
            )
            for directory in missing {
                missingSourceDirectoriesByPath[directory.path] = directory
            }
            for companion in record.companions {
                let missingCompanionDirectories = try validateUndoItem(
                    source: companion.source,
                    destination: companion.destination,
                    root: result.rootURL,
                    fileManager: fileManager
                )
                for directory in missingCompanionDirectories {
                    missingSourceDirectoriesByPath[directory.path] = directory
                }
            }
        }
        let missingSourceDirectories = missingSourceDirectoriesByPath.values.sorted {
            if $0.pathComponents.count != $1.pathComponents.count {
                return $0.pathComponents.count < $1.pathComponents.count
            }
            return $0.path < $1.path
        }

        var restoredPairs: [RestoredPair] = []
        var recreatedSourceDirectories: [URL] = []
        do {
            for directory in missingSourceDirectories {
                if fileManager.fileExists(atPath: directory.path) {
                    // A racing external change may have recreated this folder.
                    // Only continue if it is still an ordinary directory.
                    let values = try? directory.resourceValues(
                        forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
                    )
                    guard values?.isDirectory == true,
                          values?.isSymbolicLink != true else {
                        throw SortMoveError(
                            failedItem: directory,
                            reason: "原路径被同名文件或符号链接占用，未执行撤回，也没有覆盖它。"
                        )
                    }
                    continue
                }
                do {
                    try fileManager.createDirectory(
                        at: directory,
                        withIntermediateDirectories: false
                    )
                    recreatedSourceDirectories.append(directory)
                } catch {
                    throw SortMoveError(
                        failedItem: directory,
                        reason: "无法重建原来的子文件夹：\(error.localizedDescription)"
                    )
                }
            }

            for record in result.moved.reversed() {
                for companion in record.companions.reversed() {
                    try moveBackForUndo(
                        from: companion.destination,
                        to: companion.source,
                        fileManager: fileManager
                    )
                    restoredPairs.append(
                        RestoredPair(
                            originalSource: companion.source,
                            sortedDestination: companion.destination
                        )
                    )
                }
                try moveBackForUndo(
                    from: record.destination,
                    to: record.source,
                    fileManager: fileManager
                )
                restoredPairs.append(
                    RestoredPair(
                        originalSource: record.source,
                        sortedDestination: record.destination
                    )
                )
            }
        } catch {
            let primary = error as? SortMoveError
                ?? SortMoveError(
                    failedItem: result.rootURL,
                    reason: (error as NSError).localizedDescription
                )
            let rollbackFailures = rollbackUndo(
                restoredPairs: restoredPairs,
                createdSourceDirectories: recreatedSourceDirectories,
                fileManager: fileManager
            )
            throw SortMoveError(
                failedItem: primary.failedItem,
                reason: primary.reason,
                rollbackFailures: rollbackFailures
            )
        }

        // Only folders created by the original execution are eligible. Never
        // remove a pre-existing folder, a symlink, or a folder with contents.
        var removedDirectories: [URL] = []
        for directory in result.createdDirectoryURLs.reversed() {
            let values = try? directory.resourceValues(
                forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
            )
            guard values?.isDirectory == true,
                  values?.isSymbolicLink != true else {
                continue
            }
            do {
                let contents = try fileManager.contentsOfDirectory(atPath: directory.path)
                if contents.isEmpty {
                    try fileManager.removeItem(at: directory)
                    removedDirectories.append(directory)
                }
            } catch {
                // Files are already safely restored. A failed empty-folder
                // cleanup does not undo that success; the folder simply stays.
            }
        }

        return UndoResult(
            rootURL: result.rootURL,
            restored: result.moved,
            removedDirectoryURLs: removedDirectories,
            recreatedDirectoryURLs: recreatedSourceDirectories
        )
    }

    private static func validateUndoItem(
        source: URL,
        destination: URL,
        root: URL,
        fileManager: FileManager
    ) throws -> [URL] {
        let destinationValues = try? destination.resourceValues(
            forKeys: [.isRegularFileKey, .isSymbolicLinkKey]
        )
        guard destinationValues?.isRegularFile == true,
              destinationValues?.isSymbolicLink != true else {
            throw SortMoveError(
                failedItem: destination,
                reason: "整理后的文件已不存在或不再是普通文件，未执行撤回。"
            )
        }

        guard !fileManager.fileExists(atPath: source.path) else {
            throw SortMoveError(
                failedItem: source,
                reason: "原来的位置已被同名项目占用，未执行撤回，也没有覆盖它。"
            )
        }

        return try missingSourceDirectories(
            for: source.deletingLastPathComponent(),
            root: root,
            fileManager: fileManager
        )
    }

    /// Empty source folders may have been deleted after sorting. Validate the
    /// path from the still-existing selected root and return only the missing
    /// descendants that undo may safely recreate.
    private static func missingSourceDirectories(
        for sourceDirectory: URL,
        root: URL,
        fileManager: FileManager
    ) throws -> [URL] {
        // Enumerated children may carry the /private prefix for a /var path
        // (macOS temp folders). Resolve the longest existing prefix of both
        // paths, then compare the remaining path components.
        let canonicalRoot = canonicalizedPath(root)
        let canonicalSource = canonicalizedPath(sourceDirectory)
        let rootComponents = canonicalRoot.pathComponents
        let canonicalSourceComponents = canonicalSource.pathComponents
        guard canonicalSourceComponents.starts(with: rootComponents) else {
            throw SortMoveError(
                failedItem: sourceDirectory,
                reason: "原路径不在所选根目录内，未执行撤回。"
            )
        }
        let relativeComponents = Array(
            canonicalSourceComponents.dropFirst(rootComponents.count)
        )
        let originalSourceComponents = sourceDirectory.standardizedFileURL.pathComponents
        guard originalSourceComponents.suffix(relativeComponents.count)
            .elementsEqual(relativeComponents) else {
            throw SortMoveError(
                failedItem: sourceDirectory,
                reason: "原路径被同名文件或符号链接占用，未执行撤回，也没有覆盖或绕过它。"
            )
        }

        var current = root.standardizedFileURL

        var missing: [URL] = []
        for component in relativeComponents {
            current.appendPathComponent(component, isDirectory: true)
            if fileManager.fileExists(atPath: current.path) {
                let values = try? current.resourceValues(
                    forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
                )
                guard values?.isDirectory == true,
                      values?.isSymbolicLink != true else {
                    throw SortMoveError(
                        failedItem: current,
                        reason: "原路径被同名文件或符号链接占用，未执行撤回，也没有覆盖或绕过它。"
                    )
                }
            } else {
                missing.append(current)
            }
        }
        return missing
    }

    /// Resolve symlinks only in the portion of the path that still exists.
    /// This makes a /private/var temp path and its /var spelling comparable
    /// even when the deleted source folder is not available to realpath().
    private static func canonicalizedPath(_ url: URL) -> URL {
        let fileManager = FileManager.default
        var existing = url.standardizedFileURL
        var missingComponents: [String] = []
        while !fileManager.fileExists(atPath: existing.path) {
            let parent = existing.deletingLastPathComponent()
            if parent.path == existing.path { break }
            missingComponents.insert(existing.lastPathComponent, at: 0)
            existing = parent
        }
        var resolved = existing.resolvingSymlinksInPath()
        for component in missingComponents {
            resolved.appendPathComponent(component, isDirectory: true)
        }
        return resolved.standardizedFileURL
    }

    private static func moveBackForUndo(
        from sortedDestination: URL,
        to originalSource: URL,
        fileManager: FileManager
    ) throws {
        guard !fileManager.fileExists(atPath: originalSource.path) else {
            throw SortMoveError(
                failedItem: originalSource,
                reason: "原来的位置在撤回过程中被占用，未覆盖它。"
            )
        }
        do {
            try fileManager.moveItem(at: sortedDestination, to: originalSource)
        } catch {
            throw SortMoveError(
                failedItem: sortedDestination,
                reason: error.localizedDescription
            )
        }
    }

    private static func rollbackUndo(
        restoredPairs: [RestoredPair],
        createdSourceDirectories: [URL] = [],
        fileManager: FileManager
    ) -> [String] {
        var failures: [String] = []
        for pair in restoredPairs.reversed() {
            do {
                guard !fileManager.fileExists(atPath: pair.sortedDestination.path) else {
                    throw NSError(
                        domain: "Shixu.UndoRollback",
                        code: 1,
                        userInfo: [
                            NSLocalizedDescriptionKey: "整理后的位置已出现同名项目，未覆盖它"
                        ]
                    )
                }
                try fileManager.moveItem(
                    at: pair.originalSource,
                    to: pair.sortedDestination
                )
            } catch {
                failures.append(
                    "\(pair.originalSource.path) → \(pair.sortedDestination.path)：\(error.localizedDescription)"
                )
            }
        }
        for directory in createdSourceDirectories.reversed() {
            do {
                let values = try directory.resourceValues(
                    forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
                )
                guard values.isDirectory == true, values.isSymbolicLink != true,
                      try fileManager.contentsOfDirectory(atPath: directory.path).isEmpty else {
                    continue
                }
                try fileManager.removeItem(at: directory)
            } catch {
                failures.append(
                    "\(directory.path)：\(error.localizedDescription)"
                )
            }
        }
        return failures
    }

    private static func rollback(
        movedPairs: [MovedPair],
        createdDirectories: [URL],
        fileManager: FileManager
    ) -> [String] {
        var failures: [String] = []

        for pair in movedPairs.reversed() {
            for companion in pair.companions.reversed() {
                do {
                    guard !fileManager.fileExists(atPath: companion.source.path) else {
                        throw NSError(
                            domain: "Shixu.Rollback",
                            code: 1,
                            userInfo: [
                                NSLocalizedDescriptionKey: "原位置已出现同名项目，未覆盖它"
                            ]
                        )
                    }
                    try fileManager.moveItem(
                        at: companion.destination,
                        to: companion.source
                    )
                } catch {
                    failures.append(
                        "\(companion.destination.path) → \(companion.source.path)：\(error.localizedDescription)"
                    )
                }
            }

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
