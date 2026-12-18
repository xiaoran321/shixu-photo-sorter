import Foundation

/// One successful sort operation. The complete move result is kept so the
/// exact original paths, destination paths, companions, and created folders
/// can be restored after the app is relaunched.
public struct SortHistoryEntry: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let completedAt: Date
    public let result: MoveResult
    public var undoneAt: Date?

    public init(
        id: UUID = UUID(),
        completedAt: Date = Date(),
        result: MoveResult,
        undoneAt: Date? = nil
    ) {
        self.id = id
        self.completedAt = completedAt
        self.result = result
        self.undoneAt = undoneAt
    }

    public var isUndone: Bool { undoneAt != nil }
}

public enum SortHistoryStoreError: Error, LocalizedError, Equatable, Sendable {
    case readFailed(URL, String)
    case writeFailed(URL, String)

    public var errorDescription: String? {
        switch self {
        case .readFailed(let url, let detail):
            return "无法读取历史整理记录“\(url.path)”：\(detail)"
        case .writeFailed(let url, let detail):
            return "无法保存历史整理记录“\(url.path)”：\(detail)"
        }
    }
}

/// Local JSON persistence for sort history. The store is deliberately outside
/// the selected photo folder so moving photos never moves or deletes history.
public struct SortHistoryStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static func defaultFileURL(fileManager: FileManager = .default) -> URL {
        let applicationSupport = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? fileManager.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support", isDirectory: true)
        return applicationSupport
            .appendingPathComponent("app.shixu.sorter", isDirectory: true)
            .appendingPathComponent("sort-history.json", isDirectory: false)
    }

    /// A missing file is a valid empty history. Corrupt or unreadable files
    /// surface an error instead of silently discarding the stored records.
    public func load() throws -> [SortHistoryEntry] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return []
        }
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .millisecondsSince1970
            return try decoder.decode([SortHistoryEntry].self, from: data)
        } catch {
            throw SortHistoryStoreError.readFailed(fileURL, error.localizedDescription)
        }
    }

    public func save(_ entries: [SortHistoryEntry]) throws {
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .millisecondsSince1970
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(entries)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            throw SortHistoryStoreError.writeFailed(fileURL, error.localizedDescription)
        }
    }
}
