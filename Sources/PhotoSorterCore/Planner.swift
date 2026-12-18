import Foundation

/// Builds a preview from the regular files directly inside a folder.
///
/// Existing subfolders are never entered, so a folder that has already been
/// sorted can safely be previewed again. Planning is read-only.
public enum Planner {
    private struct Candidate {
        let url: URL
        let filename: String
        let capturedAt: Date
        let matchedText: String
        let timeSource: TimeSource
        let window: DateWindow
    }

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

        let resourceKeys: [URLResourceKey] = [
            .isRegularFileKey,
            .isDirectoryKey,
            .isSymbolicLinkKey,
            .fileSizeKey
        ]
        let entries: [URL]
        do {
            entries = try fileManager.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: resourceKeys,
                options: [.skipsHiddenFiles]
            )
        } catch {
            throw PlannerError.cannotReadDirectory(root, error.localizedDescription)
        }

        var candidates: [Candidate] = []
        var unclassified: [UnclassifiedFile] = []
        var scannedFileCount = 0

        for url in entries {
            let filename = url.lastPathComponent
            let values: URLResourceValues
            do {
                values = try url.resourceValues(forKeys: Set(resourceKeys))
            } catch {
                scannedFileCount += 1
                unclassified.append(
                    UnclassifiedFile(url: url, filename: filename, reason: .unreadable)
                )
                continue
            }

            if values.isSymbolicLink == true {
                scannedFileCount += 1
                unclassified.append(
                    UnclassifiedFile(url: url, filename: filename, reason: .symbolicLink)
                )
                continue
            }

            // Existing folders are intentionally ignored: this release only
            // reorganises files at the selected folder's root level.
            if values.isDirectory == true {
                continue
            }

            guard values.isRegularFile == true else {
                scannedFileCount += 1
                unclassified.append(
                    UnclassifiedFile(url: url, filename: filename, reason: .notRegularFile)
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
                    UnclassifiedFile(url: url, filename: filename, reason: .noValidDate)
                )
                continue
            }

            let window = schedule.window(containing: capturedAt, calendar: calendar)
            candidates.append(
                Candidate(
                    url: url,
                    filename: filename,
                    capturedAt: capturedAt,
                    matchedText: matchedText,
                    timeSource: timeSource,
                    window: window
                )
            )
        }

        let grouped = Dictionary(grouping: candidates, by: { $0.window.start })
        var groups: [SortGroup] = []
        var reservedDestinations = Set<String>()

        for start in grouped.keys.sorted() {
            guard let members = grouped[start], let first = members.first else { continue }
            let window = first.window
            let directoryName = schedule.directoryName(for: window, calendar: calendar)
            let directoryURL = root.appendingPathComponent(directoryName, isDirectory: true)

            if fileManager.fileExists(atPath: directoryURL.path) {
                let destinationValues = try? directoryURL.resourceValues(
                    forKeys: [.isDirectoryKey, .isSymbolicLinkKey]
                )
                guard destinationValues?.isDirectory == true,
                      destinationValues?.isSymbolicLink != true else {
                    throw PlannerError.destinationBlocked(directoryURL)
                }
            }

            let orderedMembers = members.sorted { lhs, rhs in
                if lhs.capturedAt != rhs.capturedAt {
                    return lhs.capturedAt < rhs.capturedAt
                }
                let comparison = lhs.filename.localizedStandardCompare(rhs.filename)
                if comparison != .orderedSame {
                    return comparison == .orderedAscending
                }
                return lhs.filename < rhs.filename
            }

            var moves: [PlannedMove] = []
            for member in orderedMembers {
                let allocation = allocateDestination(
                    filename: member.filename,
                    directoryURL: directoryURL,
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
                        timeSource: member.timeSource
                    )
                )
            }

            groups.append(
                SortGroup(
                    start: window.start,
                    end: window.end,
                    directoryName: directoryName,
                    directoryURL: directoryURL,
                    moves: moves
                )
            )
        }

        unclassified.sort { lhs, rhs in
            let comparison = lhs.filename.localizedStandardCompare(rhs.filename)
            if comparison != .orderedSame {
                return comparison == .orderedAscending
            }
            return lhs.filename < rhs.filename
        }

        return SortPlan(
            rootURL: root,
            intervalMinutes: intervalMinutes,
            groups: groups,
            unclassified: unclassified,
            scannedFileCount: scannedFileCount
        )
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
