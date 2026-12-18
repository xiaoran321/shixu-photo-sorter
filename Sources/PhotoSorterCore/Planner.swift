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
        var xmpSource: URL?
    }

    private struct SidecarFile {
        let url: URL
        let filename: String
        let relativePath: String
        let directoryPath: String
        let baseKey: String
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
        "01月", "02月", "03月", "04月", "05月", "06月",
        "07月", "08月", "09月", "10月", "11月", "12月"
    ]

    /// Month folder names written by older versions are still recognized as
    /// generated hierarchy so an upgrade does not re-sort those folders.
    private static let legacyMonthNames = [
        "一月", "二月", "三月", "四月", "五月", "六月",
        "七月", "八月", "九月", "十月", "十一月", "十二月"
    ]

    public static func makePlan(
        folderURL: URL,
        intervalMinutes: Int,
        timeZone: TimeZone = .current,
        moveXMPCompanions: Bool = false,
        dayStartMinutes: Int = 0
    ) throws -> SortPlan {
        let schedule: GroupingSchedule
        do {
            schedule = try GroupingSchedule(
                intervalMinutes: intervalMinutes,
                dayStartMinutes: dayStartMinutes
            )
        } catch ScheduleError.intervalOutOfRange(let value) {
            throw PlannerError.invalidInterval(value)
        } catch ScheduleError.dayStartOutOfRange(let value) {
            throw PlannerError.invalidDayStartMinutes(value)
        } catch ScheduleError.dayStartRequiresDailyInterval(let value) {
            throw PlannerError.dayStartRequiresDailyInterval(value)
        } catch {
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
        var sidecarFiles: [SidecarFile] = []
        var photoCountsByKey: [String: Int] = [:]
        var candidateIndexByKey: [String: Int] = [:]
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

                if isXMPFilename(filename) {
                    // XMP files are metadata sidecars, never photo candidates.
                    // With the switch off they stay beside the original and do
                    // not participate in the plan at all.
                    if moveXMPCompanions {
                        sidecarFiles.append(
                            SidecarFile(
                                url: url,
                                filename: filename,
                                relativePath: relativePath,
                                directoryPath: url.deletingLastPathComponent().path,
                                baseKey: normalizedBaseName(filename)
                            )
                        )
                    }
                    continue
                }

                let photoKey = pairingKey(
                    directoryPath: url.deletingLastPathComponent().path,
                    baseName: normalizedBaseName(filename)
                )
                photoCountsByKey[photoKey, default: 0] += 1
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
                        window: window,
                        xmpSource: nil
                    )
                )
                candidateIndexByKey[photoKey] = candidates.count - 1
            }
        }

        try walk(root, relativePrefix: "", isTopLevel: true)

        if moveXMPCompanions {
            for sidecar in sidecarFiles {
                let key = pairingKey(
                    directoryPath: sidecar.directoryPath,
                    baseName: sidecar.baseKey
                )
                let matchingPhotoCount = photoCountsByKey[key] ?? 0
                if matchingPhotoCount == 0 {
                    scannedFileCount += 1
                    unclassified.append(
                        UnclassifiedFile(
                            url: sidecar.url,
                            filename: sidecar.filename,
                            reason: .orphanXMP,
                            relativePath: sidecar.relativePath
                        )
                    )
                } else if matchingPhotoCount > 1 {
                    scannedFileCount += 1
                    unclassified.append(
                        UnclassifiedFile(
                            url: sidecar.url,
                            filename: sidecar.filename,
                            reason: .ambiguousXMP,
                            relativePath: sidecar.relativePath
                        )
                    )
                } else if let index = candidateIndexByKey[key] {
                    if candidates[index].xmpSource == nil {
                        candidates[index].xmpSource = sidecar.url
                    } else {
                        // A second sidecar spelling matches the same photo.
                        // Keep the first pairing deterministic and surface the
                        // extra file instead of silently moving it.
                        scannedFileCount += 1
                        unclassified.append(
                            UnclassifiedFile(
                                url: sidecar.url,
                                filename: sidecar.filename,
                                reason: .ambiguousXMP,
                                relativePath: sidecar.relativePath
                            )
                        )
                    }
                }
                // If the single matching photo did not qualify for moving,
                // its sidecar simply stays beside it and is not counted as an
                // independent unclassified file.
            }
        }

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
                    hasXMPCompanion: member.xmpSource != nil,
                    fileManager: fileManager,
                    reserved: &reservedDestinations
                )
                var companions: [CompanionMove] = []
                if let xmpSource = member.xmpSource {
                    companions.append(
                        CompanionMove(
                            source: xmpSource,
                            destination: xmpDestinationURL(forPhotoDestination: allocation.url),
                            kind: .xmp,
                            wasRenamed: allocation.wasRenamed
                        )
                    )
                }
                moves.append(
                    PlannedMove(
                        source: member.url,
                        destination: allocation.url,
                        capturedAt: member.capturedAt,
                        matchedText: member.matchedText,
                        wasRenamed: allocation.wasRenamed,
                        timeSource: member.timeSource,
                        sourceRelativePath: member.relativePath,
                        companions: companions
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

    private static func isXMPFilename(_ filename: String) -> Bool {
        (filename as NSString).pathExtension.lowercased() == "xmp"
    }

    /// `IMG_1234.ARW` and `IMG_1234.xmp` both normalize to `img_1234`.
    private static func normalizedBaseName(_ filename: String) -> String {
        let base = (filename as NSString).deletingPathExtension
        return base.precomposedStringWithCanonicalMapping.lowercased()
    }

    private static func pairingKey(directoryPath: String, baseName: String) -> String {
        let normalizedDirectory = directoryPath
            .precomposedStringWithCanonicalMapping
            .lowercased()
        return normalizedDirectory + "\u{0}" + baseName
    }

    /// Lightroom Classic's sidecar convention keeps the photo's base name and
    /// replaces its final extension with `.xmp`.
    private static func xmpDestinationURL(forPhotoDestination photoURL: URL) -> URL {
        let base = (photoURL.lastPathComponent as NSString).deletingPathExtension
        return photoURL
            .deletingLastPathComponent()
            .appendingPathComponent(base + ".xmp", isDirectory: false)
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
        guard monthNames.contains(name) || legacyMonthNames.contains(name) else {
            return false
        }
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

    /// A generated year folder contains only generated month folders that each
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
        hasXMPCompanion: Bool,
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
            let companionURL = hasXMPCompanion
                ? xmpDestinationURL(forPhotoDestination: candidateURL)
                : nil
            let companionKey = companionURL.map(destinationKey(for:))
            let photoIsFree = !reserved.contains(key)
                && !fileManager.fileExists(atPath: candidateURL.path)
            let companionIsFree: Bool
            if let companionURL, let companionKey {
                companionIsFree = !reserved.contains(companionKey)
                    && !fileManager.fileExists(atPath: companionURL.path)
            } else {
                companionIsFree = true
            }
            if photoIsFree && companionIsFree {
                reserved.insert(key)
                if let companionKey {
                    reserved.insert(companionKey)
                }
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
