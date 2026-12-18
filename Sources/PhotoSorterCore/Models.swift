import Foundation

/// Where the timestamp used to group a file came from.
public enum TimeSource: String, Equatable, Hashable, Sendable, Codable {
    case filename
    case exifDateTimeOriginal
    case exifDateTimeDigitized
    case exifDateTime

    public var isEXIF: Bool { self != .filename }

    public var displayName: String {
        switch self {
        case .filename:
            return "文件名"
        case .exifDateTimeOriginal:
            return "EXIF 拍摄时间"
        case .exifDateTimeDigitized:
            return "EXIF 数字化时间"
        case .exifDateTime:
            return "EXIF 修改时间"
        }
    }
}

public enum UnclassifiedReason: String, Equatable, Sendable {
    case noValidDate
    case symbolicLink
    case unreadable
    case notRegularFile
    case orphanXMP
    case ambiguousXMP

    public var message: String {
        switch self {
        case .noValidDate:
            return "文件名与 EXIF 中均未找到有效时间"
        case .symbolicLink:
            return "符号链接不会移动"
        case .unreadable:
            return "无法读取文件信息"
        case .notRegularFile:
            return "不是普通文件"
        case .orphanXMP:
            return "没有找到同名的原片，XMP 留在原处"
        case .ambiguousXMP:
            return "找到多个同名原片，无法确定 XMP 属于哪一张"
        }
    }
}

public struct UnclassifiedFile: Equatable, Hashable, Sendable, Identifiable {
    public var id: URL { url }
    public let url: URL
    public let filename: String
    public let relativePath: String?
    public let reason: UnclassifiedReason

    public init(
        url: URL,
        filename: String,
        reason: UnclassifiedReason,
        relativePath: String? = nil
    ) {
        self.url = url
        self.filename = filename
        self.reason = reason
        self.relativePath = relativePath
    }

    public var displayPath: String { relativePath ?? filename }
}

public enum CompanionFileKind: String, Equatable, Hashable, Sendable, Codable {
    case xmp

    public var displayName: String {
        switch self {
        case .xmp: return "XMP 附属文件"
        }
    }
}

/// A metadata sidecar that travels with a photo. XMP sidecars are never
/// treated as photographs in their own right.
public struct CompanionMove: Equatable, Hashable, Sendable, Identifiable, Codable {
    public var id: URL { source }
    public let source: URL
    public let destination: URL
    public let kind: CompanionFileKind
    public let wasRenamed: Bool

    public init(
        source: URL,
        destination: URL,
        kind: CompanionFileKind,
        wasRenamed: Bool
    ) {
        self.source = source
        self.destination = destination
        self.kind = kind
        self.wasRenamed = wasRenamed
    }

    public var sourceFilename: String { source.lastPathComponent }
    public var destinationFilename: String { destination.lastPathComponent }
}

public struct PlannedMove: Equatable, Hashable, Sendable, Identifiable {
    public var id: URL { source }
    public let source: URL
    public let destination: URL
    public let capturedAt: Date
    public let matchedText: String
    public let wasRenamed: Bool
    public let timeSource: TimeSource
    public let sourceRelativePath: String?
    public let companions: [CompanionMove]

    public init(
        source: URL,
        destination: URL,
        capturedAt: Date,
        matchedText: String,
        wasRenamed: Bool,
        timeSource: TimeSource = .filename,
        sourceRelativePath: String? = nil,
        companions: [CompanionMove] = []
    ) {
        self.source = source
        self.destination = destination
        self.capturedAt = capturedAt
        self.matchedText = matchedText
        self.wasRenamed = wasRenamed
        self.timeSource = timeSource
        self.sourceRelativePath = sourceRelativePath
        self.companions = companions
    }

    public var filename: String { source.lastPathComponent }
    public var destinationFilename: String { destination.lastPathComponent }
    public var directoryName: String {
        destination.deletingLastPathComponent().lastPathComponent
    }
}

public struct SortGroup: Equatable, Hashable, Sendable, Identifiable {
    public var id: Date { start }
    public let start: Date
    public let end: Date
    public let directoryName: String
    public let directoryURL: URL
    public let relativeDirectoryPath: String
    public let moves: [PlannedMove]

    public init(
        start: Date,
        end: Date,
        directoryName: String,
        directoryURL: URL,
        moves: [PlannedMove],
        relativeDirectoryPath: String? = nil
    ) {
        self.start = start
        self.end = end
        self.directoryName = directoryName
        self.directoryURL = directoryURL
        self.relativeDirectoryPath = relativeDirectoryPath ?? directoryName
        self.moves = moves
    }
}

/// A read-only preview. Creating a plan never creates folders or moves files.
public struct SortPlan: Equatable, Sendable {
    public let rootURL: URL
    public let intervalMinutes: Int
    public let groups: [SortGroup]
    public let unclassified: [UnclassifiedFile]
    public let scannedFileCount: Int

    public init(
        rootURL: URL,
        intervalMinutes: Int,
        groups: [SortGroup],
        unclassified: [UnclassifiedFile],
        scannedFileCount: Int
    ) {
        self.rootURL = rootURL
        self.intervalMinutes = intervalMinutes
        self.groups = groups
        self.unclassified = unclassified
        self.scannedFileCount = scannedFileCount
    }

    public var movableCount: Int {
        groups.reduce(0) { $0 + $1.moves.count }
    }

    public var renamedCount: Int {
        groups.reduce(0) { partial, group in
            partial + group.moves.filter(\.wasRenamed).count
        }
    }

    public var unclassifiedCount: Int { unclassified.count }
    public var exifCount: Int {
        groups.reduce(0) { partial, group in
            partial + group.moves.filter { $0.timeSource.isEXIF }.count
        }
    }
    public var isEmpty: Bool { movableCount == 0 }

    public var xmpCount: Int {
        groups.reduce(0) { partial, group in
            partial + group.moves.reduce(0) { count, move in
                count + move.companions.filter { $0.kind == .xmp }.count
            }
        }
    }

    /// True when any date folder is nested under a month or year folder.
    public var usesMonthOrYearFolders: Bool {
        groups.contains { $0.relativeDirectoryPath != $0.directoryName }
    }
}

public struct MoveRecord: Equatable, Hashable, Sendable, Identifiable, Codable {
    public var id: URL { source }
    public let source: URL
    public let destination: URL
    public let wasRenamed: Bool
    public let timeSource: TimeSource
    public let companions: [CompanionMove]

    public init(
        source: URL,
        destination: URL,
        wasRenamed: Bool,
        timeSource: TimeSource = .filename,
        companions: [CompanionMove] = []
    ) {
        self.source = source
        self.destination = destination
        self.wasRenamed = wasRenamed
        self.timeSource = timeSource
        self.companions = companions
    }

    public var destinationFilename: String { destination.lastPathComponent }
    public var directoryName: String {
        destination.deletingLastPathComponent().lastPathComponent
    }
}

public struct MoveResult: Equatable, Sendable, Codable {
    public let rootURL: URL
    public let intervalMinutes: Int
    public let moved: [MoveRecord]
    public let createdDirectoryURLs: [URL]

    public init(
        rootURL: URL,
        intervalMinutes: Int,
        moved: [MoveRecord],
        createdDirectoryURLs: [URL]
    ) {
        self.rootURL = rootURL
        self.intervalMinutes = intervalMinutes
        self.moved = moved
        self.createdDirectoryURLs = createdDirectoryURLs
    }

    public var movedCount: Int { moved.count }
    public var renamedCount: Int { moved.filter(\.wasRenamed).count }
    public var exifCount: Int { moved.filter { $0.timeSource.isEXIF }.count }
    public var xmpCount: Int {
        moved.reduce(0) { partial, record in
            partial + record.companions.filter { $0.kind == .xmp }.count
        }
    }
}

public struct UndoResult: Equatable, Sendable {
    public let rootURL: URL
    public let restored: [MoveRecord]
    public let removedDirectoryURLs: [URL]
    public let recreatedDirectoryURLs: [URL]

    public init(
        rootURL: URL,
        restored: [MoveRecord],
        removedDirectoryURLs: [URL],
        recreatedDirectoryURLs: [URL] = []
    ) {
        self.rootURL = rootURL
        self.restored = restored
        self.removedDirectoryURLs = removedDirectoryURLs
        self.recreatedDirectoryURLs = recreatedDirectoryURLs
    }

    public var restoredCount: Int { restored.count }
    public var restoredXMPCount: Int {
        restored.reduce(0) { partial, record in
            partial + record.companions.filter { $0.kind == .xmp }.count
        }
    }
    public var recreatedCount: Int { recreatedDirectoryURLs.count }
}

public enum PlannerError: Error, LocalizedError, Equatable, Sendable {
    case notDirectory(URL)
    case invalidInterval(Int)
    case invalidDayStartMinutes(Int)
    case dayStartRequiresDailyInterval(Int)
    case cannotReadDirectory(URL, String)
    case destinationBlocked(URL)

    public var errorDescription: String? {
        switch self {
        case .notDirectory(let url):
            return "“\(url.lastPathComponent)”不是一个文件夹，请重新选择。"
        case .invalidInterval(let value):
            return "分类间隔必须在 1 到 1440 分钟之间，当前为 \(value) 分钟。"
        case .invalidDayStartMinutes(let value):
            return "一天的开始时间必须在 00:00 到 23:59 之间，当前为 \(value) 分钟。"
        case .dayStartRequiresDailyInterval(let value):
            return "只有选择“1 天”间隔时才可自定义一天开始时间，当前开始时间为 \(value) 分钟。"
        case .cannotReadDirectory(let url, let detail):
            return "无法读取文件夹“\(url.lastPathComponent)”：\(detail)"
        case .destinationBlocked(let url):
            return "无法创建文件夹“\(url.lastPathComponent)”，因为根目录中已有同名的非文件夹项目。请先移走或重命名它。"
        }
    }
}

public struct SortMoveError: Error, LocalizedError, Equatable, Sendable {
    public let failedItem: URL
    public let reason: String
    public let rollbackFailures: [String]

    public init(failedItem: URL, reason: String, rollbackFailures: [String] = []) {
        self.failedItem = failedItem
        self.reason = reason
        self.rollbackFailures = rollbackFailures
    }

    public var errorDescription: String? {
        var message = "整理未完成，处理“\(failedItem.lastPathComponent)”时出错：\(reason)"
        if rollbackFailures.isEmpty {
            message += "\n\n已尝试把本次已经移动的文件放回原位。"
        } else {
            message += "\n\n自动恢复时有 \(rollbackFailures.count) 项未成功，请检查以下位置：\n"
            message += rollbackFailures.joined(separator: "\n")
            message += "\n\n建议先在访达中核对这些文件，再决定是否重试。"
        }
        return message
    }
}
