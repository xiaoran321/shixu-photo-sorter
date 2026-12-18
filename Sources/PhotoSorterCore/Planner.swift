import Foundation

/// Builds a read-only preview by walking a folder and all of its subfolders.
///
/// Files are moved into date/time folders under the selected folder's root.
/// When a plan would create more than 15 date folders, those folders are placed
/// under Chinese month names. If the month folders span more than one year or
/// there are more than six of them, a year folder is inserted above each month.
///
/// Already-generated hierarchies at the root (date folders, month folders, and
/// year folders) are skipped together with their contents, so sorting the same
/// folder again does not reprocess them. Hidden files, packages and symbolic
/// links are never traversed. Planning never modifies the file system.
public enum Planner {
    private struct Candidate {
        let url: URL
        let filename: String
        let relativePath: String
        let capturedAt: Date
        let matchedText: String
        let timeSource: TimeSource
        let window: DateWindow
    }

    private struct GroupDraft {
        let window: DateWindow
        let directoryName: String
        let members: [Candidate]
        let year: Int
        let month: Int
    }

    private static let resourceKeys: [URLResourceKey] = [
        .isRegularFileKey,
        .isDirectoryKey,
        .isSymbolicLinkKey,
        .isPackageKey
    ]

    private static let generatedTimeFolderExpression = try! NSRegularExpression(
        pattern: #"^\d{4}-\d{2}-\d{2} \d{2}\.\d{2} - \d{4}-\d{2}-\d{2} \d{2}\.\d{2}$"#
    )

    private static let fourDigitYearExpression = try! NSRegularExpression(
        pattern: #"^\d{4}$"#
    )

    private static let monthNames = [
        "一月", "二月", "三月", "四月", "五月", "六月",
        "七月", "八月", "九月", "十月", "十一月", "十二月"
    ]

    public static func makePlan(
        folderURL: URL,
        intervalMinutes: Int,
        timeZone: TimeZone = .current
    ) throws -> SortPlan {
        guard let schedule = try? GroupingSchedule(intervalMinutes: intervalMinutes) else {
            throw PlannerError.invalidInterval(intervalMinutes)
        }

        let fileManager = FileManager.default
        let root = folderURL.standardizedFileURL
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: root.path, isDirectory: &isDirectory),
              isDirectory.boolValue else {
            throw PlannerError.notDirectory(root)
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "en_US_POSIX")

        let keySet = Set(resourceKeys)
        var candidates: [Candidate] = []
        var unclassified: [UnclassifiedFile] = []
        var scannedFileCount = 0

        func recordUnclassified(
            _ url: URL,
            filename: String,
            relativePath: String,
            reason: UnclassifiedReason
        ) {
            scannedFileCount += 1
            unclassified.append(
                UnclassifiedFile(
                    url: url,
                    filename: filename,
                    reason: reason,
                    relativePath: relativePath
                )
            )
        }

        func walk(_ directory: URL, relativePrefix: String, isTopLevel: Bool) throws {
            let entries: [URL]
            do {
                entries = try fileManager.contentsOfDirectory(
                    at: directory,
                    includingPropertiesForKeys: resourceKeys,
                    options: [.skipsHiddenFiles]
                )
            } catch {
                throw PlannerError.cannotReadDirectory(directory, error.localizedDescription)
            }

            let orderedEntries = entries.sorted { lhs, rhs in
                let leftName = lhs.lastPathComponent
                let rightName = rhs.lastPathComponent
                let comparison = leftName.localizedStandardCompare(rightName)
                if comparison != .orderedSame {
                    return comparison == .orderedAscending
                }
                return leftName < rightName
            }

            for url in orderedEntries {
                let filename = url.lastPathComponent
                let relativePath = relativePrefix.isEmpty
                    ? filename
                    : relativePrefix + "/" + filename

                let values: URLResourceValues
                do {
                    values = try url.resourceValues(forKeys: keySet)
                } catch {
                    recordUnclassified(
                        url,
                        filename: filename,
                        relativePath: relativePath,
                        reason: .unreadable
                    )
                    continue
                }

                // Never follow links. A link can point outside the selected
                // folder or form a cycle; it stays untouched.
                if values.isSymbolicLink == true {
                    recordUnclassified(
                        url,
                        filename: filename,
                        relativePath: relativePath,
                        reason: .symbolicLink
                    )
                    continue
                }

                if values.isDirectory == true {
                    if isTopLevel {
                        if isGeneratedTimeFolderName(filename) {
                            continue
                        }
                        if looksLikeGeneratedMonthDirectory(
                            url,
                            name: filename,
                            fileManager: fileManager
                        ) {
                            continue
                        }
                        if looksLikeGeneratedYearDirectory(
                            url,
                            name: filename,
                            fileManager: fileManager
                        ) {
                            continue
                        }
                    }
                    // Do not descend into application bundles, photo libraries
                    // and other packages.
                    if values.isPackage == true {
                        continue
                    }
                    try walk(url, relativePrefix: relativePath, isTopLevel: false)
                    continue
                }

                guard values.isRegularFile == true else {
                    recordUnclassified(
                        url,
                        filename: filename,
                        relativePath: relativePath,
                        reason: .notRegularFile
                    )
                    continue
                }

                scannedFileCount += 1
                let capturedAt: Date
                let matchedText: String
                let timeSource: TimeSource

                if let parsed = FilenameDateParser.parse(filename, timeZone: timeZone) {
                    capturedAt = parsed.date
                    matchedText = parsed.matchedText
                    timeSource = .filename
                } else if let parsed = EXIFDateTimeReader.read(from: url, timeZone: timeZone) {
                    // The file name had no usable timestamp, so fall back to EXIF:
                    // DateTimeOriginal, then DateTimeDigitized, then TIFF DateTime.
                    capturedAt = parsed.date
                    matchedText = parsed.rawValue
                    timeSource = parsed.source
                } else {
                    unclassified.append(
                        UnclassifiedFile(
                            url: url,
                            filename: filename,
                            reason: .noValidDate,
                            relativePath: relativePath
                        )
                    )
                    continue
                }

                let window = schedule.window(containing: capturedAt, calendar: calendar)
                candidates.append(
                    Candidate(
                        url: url,
                        filename: filename,
                        relativePath: relativePath,
                        capturedAt: capturedAt,
                        matchedText: matchedText,
                        timeSource: timeSource,
                        window: window
                    )
                )
            }
        }

        try walk(root, relativePrefix: "", isTopLevel: true)

        let grouped = Dictionary(grouping: candidates, by: { $0.window.start })
        var drafts: [GroupDraft] = []

        for start in grouped.keys.sorted() {
            guard let members = grouped[start], let first = members.first else { continue }
            let window = first.window
            let parts = calendar.dateComponents([.year, .month], from: window.start)
            guard let year = parts.year, let month = parts.month,
                  (1...12).contains(month) else {
                continue
            }
            let directoryName = schedule.directoryName(for: window, calendar: calendar)
            let orderedMembers = ordered(members)
            drafts.append(
                GroupDraft(
                    window: window,
                    directoryName: directoryName,
                    members: orderedMembers,
                    year: year,
                    month: month
                )
            )
        }

        // The hierarchy is chosen from this plan's date-folder count, not from
        // folders that already existed on disk (those are skipped above).
        let usesMonthFolders = drafts.count > 15
        let distinctMonthCount = Set(drafts.map(\.month)).count
        let distinctYearCount = Set(drafts.map(\.year)).count
        let usesYearFolders = usesMonthFolders
            && (distinctYearCount > 1 || distinctMonthCount > 6)

        var groups: [SortGroup] = []
        var reservedDestinations = Set<String>()

        for draft in drafts {
            let location = destinationLocation(
                root: root,
                draft: draft,
                usesMonthFolders: usesMonthFolders,
                usesYearFolders: usesYearFolders
            )
            try validateDirectoryChain(
                directoryURL: location.url,
                root: root,
                fileManager: fileManager
            )

            var moves: [PlannedMove] = []
            for member in draft.members {
                let allocation = allocateDestination(
                    filename: member.filename,
                    directoryURL: location.url,
                    fileManager: fileManager,
                    reserved: &reservedDestinations
                )
                moves.append(
                    PlannedMove(
                        source: member.url,
                        destination: allocation.url,
                        capturedAt: member.capturedAt,
                        matchedText: member.matchedText,
                        wasRenamed: allocation.wasRenamed,
                        timeSource: member.timeSource,
                        sourceRelativePath: member.relativePath
                    )
                )
            }

            groups.append(
                SortGroup(
                    start: draft.window.start,
                    end: draft.window.end,
                    directoryName: draft.directoryName,
                    directoryURL: location.url,
                    moves: moves,
                    relativeDirectoryPath: location.relativePath
                )
            )
        }

        unclassified.sort { lhs, rhs in
            let comparison = lhs.filename.localizedStandardCompare(rhs.filename)
            if comparison != .orderedSame {
                return comparison == .orderedAscending
            }
            let lhsPath = lhs.relativePath ?? lhs.filename
            let rhsPath = rhs.relativePath ?? rhs.filename
            let pathComparison = lhsPath.localizedStandardCompare(rhsPath)
            if pathComparison != .orderedSame {
                return pathComparison == .orderedAscending
            }
            return lhsPath < rhsPath
        }

        return SortPlan(
            rootURL: root,
            intervalMinutes: intervalMinutes,
            groups: groups,
            unclassified: unclassified,
            scannedFileCount: scannedFileCount
        )
    }

    private static func ordered(_ members: [Candidate]) -> [Candidate] {
        members.sorted { lhs, rhs in
            if lhs.capturedAt != rhs.capturedAt {
                return lhs.capturedAt < rhs.capturedAt
            }
            let comparison = lhs.filename.localizedStandardCompare(rhs.filename)
            if comparison != .orderedSame {
                return comparison == .orderedAscending
            }
            let pathComparison = lhs.relativePath.localizedStandardCompare(rhs.relativePath)
            if pathComparison != .orderedSame {
                return pathComparison == .orderedAscending
            }
            return lhs.relativePath < rhs.relativePath
        }
    }

    /// Returns the final date-folder URL and its path relative to the selected
    /// root, including the optional month/year folders.
    private static func destinationLocation(
        root: URL,
        draft: GroupDraft,
        usesMonthFolders: Bool,
        usesYearFolders: Bool
    ) -> (url: URL, relativePath: String) {
        guard usesMonthFolders else {
            return (
                root.appendingPathComponent(draft.directoryName, isDirectory: true),
                draft.directoryName
            )
        }

        let monthName = monthNames[draft.month - 1]
        if usesYearFolders {
            let yearName = String(draft.year)
            let url = root
                .appendingPathComponent(yearName, isDirectory: true)
                .appendingPathComponent(monthName, isDirectory: true)
                .appendingPathComponent(draft.directoryName, isDirectory: true)
            return (url, "\(yearName)/\(monthName)/\(draft.directoryName)")
        }

        let url = root
            .appendingPathComponent(monthName, isDirectory: true)
            .appendingPathComponent(draft.directoryName, isDirectory: true)
        return (url, "\(monthName)/\(draft.directoryName)")
    }

    /// Checks every existing component in the destination path before the user
    /// confirms. A regular file or symlink with the same name blocks planning.
    private static func validateDirectoryChain(
        directoryURL: URL,
        root: URL,
        fileManager: FileManager
    ) throws {
        let rootComponents = root.standardizedFileURL.pathComponents
        let destinationComponents = directoryURL.standardizedFileURL.pathComponents
        guard destinationComponents.starts(with: rootComponents) else {
            throw PlannerError.destinationBlocked(directoryURL)
        }

        var current = root.standardizedFileURL
        for component in destinationComponents.dropFirst(rootComponents.count) {
            current.appendPathComponent(component, isDirectory: true)
            if fileManager.fileExists(atPath: current.path) {
                let values = try? current.resourceValues(
                    forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
                )
                guard values?.isDirectory == true,
                      values?.isSymbolicLink != true else {
                    throw PlannerError.destinationBlocked(current)
                }
            }
        }
    }

    private static func isGeneratedTimeFolderName(_ name: String) -> Bool {
        let range = NSRange(name.startIndex..<name.endIndex, in: name)
        return generatedTimeFolderExpression.firstMatch(
            in: name,
            options: [],
            range: range
        ) != nil
    }

    private static func isPlainDirectory(_ url: URL, fileManager: FileManager) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return values?.isDirectory == true && values?.isSymbolicLink != true
    }

    /// A generated month folder contains only date/time folders (possibly none
    /// after the user manually emptied it). Any ordinary file makes it a normal
    /// source folder and it will be scanned normally.
    private static func looksLikeGeneratedMonthDirectory(
        _ url: URL,
        name: String,
        fileManager: FileManager
    ) -> Bool {
        guard monthNames.contains(name) else { return false }
        guard let children = try? fileManager.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: resourceKeys,
            options: [.skipsHiddenFiles]
        ) else {
            return false
        }
        return children.allSatisfy { child in
            isPlainDirectory(child, fileManager: fileManager)
                && isGeneratedTimeFolderName(child.lastPathComponent)
        }
    }

    /// A generated year folder contains only Chinese month folders that each
    /// look like generated month folders. A normal folder named `2026` with
    /// photos inside is therefore still scanned.
    private static func looksLikeGeneratedYearDirectory(
        _ url: URL,
        name: String,
        fileManager: FileManager
    ) -> Bool {
        let nameRange = NSRange(name.startIndex..<name.endIndex, in: name)
        guard fourDigitYearExpression.firstMatch(in: name, options: [], range: nameRange) != nil,
              let year = Int(name), (1900...2099).contains(year) else {
            return false
        }
        guard let children = try? fileManager.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: resourceKeys,
            options: [.skipsHiddenFiles]
        ), !children.isEmpty else {
            return false
        }
        return children.allSatisfy { child in
            let childName = child.lastPathComponent
            return isPlainDirectory(child, fileManager: fileManager)
                && looksLikeGeneratedMonthDirectory(
                    child,
                    name: childName,
                    fileManager: fileManager
                )
        }
    }

    private static func allocateDestination(
        filename: String,
        directoryURL: URL,
        fileManager: FileManager,
        reserved: inout Set<String>
    ) -> (url: URL, wasRenamed: Bool) {
        let path = filename as NSString
        let fileExtension = path.pathExtension
        let baseName = path.deletingPathExtension

        var attempt = 1
        while true {
            let candidateName: String
            if attempt == 1 {
                candidateName = filename
            } else if fileExtension.isEmpty {
                candidateName = "\(baseName) (\(attempt))"
            } else {
                candidateName = "\(baseName) (\(attempt)).\(fileExtension)"
            }

            let candidateURL = directoryURL.appendingPathComponent(
                candidateName,
                isDirectory: false
            )
            let key = destinationKey(for: candidateURL)
            if !reserved.contains(key),
               !fileManager.fileExists(atPath: candidateURL.path) {
                reserved.insert(key)
                return (candidateURL, attempt > 1)
            }
            attempt += 1
        }
    }

    /// Approximates the default case-insensitive, normalisation-insensitive
    /// behaviour of macOS file systems so two planned names do not collide.
    private static func destinationKey(for url: URL) -> String {
        url.standardizedFileURL.path
            .precomposedStringWithCanonicalMapping
            .lowercased()
    }
}
