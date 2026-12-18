import AppKit
import Foundation
import PhotoSorterCore
import SwiftUI
import UniformTypeIdentifiers

public enum IntervalChoice: String, CaseIterable, Identifiable, Sendable {
    case oneHour
    case sixHours
    case twelveHours
    case oneDay
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .oneHour: return "1 小时"
        case .sixHours: return "6 小时"
        case .twelveHours: return "12 小时"
        case .oneDay: return "1 天"
        case .custom: return "自定义"
        }
    }

    public var fixedMinutes: Int? {
        switch self {
        case .oneHour: return 60
        case .sixHours: return 360
        case .twelveHours: return 720
        case .oneDay: return 1440
        case .custom: return nil
        }
    }
}

@MainActor
public final class AppModel: ObservableObject {
    @Published public private(set) var folderURL: URL?
    @Published public private(set) var plan: SortPlan?
    @Published public private(set) var result: MoveResult?
    @Published public private(set) var isScanning = false
    @Published public private(set) var isSorting = false
    @Published public private(set) var isUndoing = false
    @Published public var errorMessage: String?
    @Published public var undoCompletionMessage: String?
    @Published public private(set) var choice: IntervalChoice
    @Published public private(set) var customMinutes: Int
    @Published public private(set) var moveXMPCompanions: Bool
    @Published public private(set) var dayStartMinutes: Int
    @Published public private(set) var history: [SortHistoryEntry] = []
    @Published public private(set) var historyStorageWarning: String?
    @Published public var expandedGroupIDs: Set<Date> = []
    @Published public var isDropTargeted = false

    private let defaults: UserDefaults
    private let timeZone: TimeZone
    private let historyStore: SortHistoryStore
    private var scanTask: Task<Void, Never>?
    private var dayStartRescanTask: Task<Void, Never>?
    private var scanGeneration = 0
    private var currentHistoryEntryID: UUID?

    /// The on-disk history keeps the most recent successful sort operations.
    public static let historyLimit = 50

    private static let choiceKey = "shixu.intervalChoice"
    private static let customMinutesKey = "shixu.customMinutes"
    private static let moveXMPCompanionsKey = "shixu.moveXMPCompanions"
    private static let dayStartMinutesKey = "shixu.dayStartMinutes"

    public init(
        defaults: UserDefaults = .standard,
        timeZone: TimeZone = .current,
        choice: IntervalChoice? = nil,
        customMinutes: Int? = nil,
        moveXMPCompanions: Bool? = nil,
        dayStartMinutes: Int? = nil,
        historyFileURL: URL? = nil
    ) {
        self.defaults = defaults
        self.timeZone = timeZone

        let storedChoice = defaults.string(forKey: Self.choiceKey)
            .flatMap(IntervalChoice.init(rawValue:))
        self.choice = choice ?? storedChoice ?? .oneHour

        let storedMinutes = defaults.integer(forKey: Self.customMinutesKey)
        let validStoredMinutes = GroupingSchedule.allowedMinutes.contains(storedMinutes)
            ? storedMinutes
            : 30
        let candidateMinutes = customMinutes ?? validStoredMinutes
        self.customMinutes = min(
            max(candidateMinutes, GroupingSchedule.allowedMinutes.lowerBound),
            GroupingSchedule.allowedMinutes.upperBound
        )
        self.moveXMPCompanions = moveXMPCompanions
            ?? defaults.bool(forKey: Self.moveXMPCompanionsKey)

        let storedDayStart = defaults.integer(forKey: Self.dayStartMinutesKey)
        let validDayStart = GroupingSchedule.allowedDayStartMinutes.contains(storedDayStart)
            ? storedDayStart
            : 0
        let requestedDayStart = dayStartMinutes ?? validDayStart
        self.dayStartMinutes = min(
            max(requestedDayStart, GroupingSchedule.allowedDayStartMinutes.lowerBound),
            GroupingSchedule.allowedDayStartMinutes.upperBound
        )
        self.historyStore = SortHistoryStore(
            fileURL: historyFileURL ?? SortHistoryStore.defaultFileURL()
        )
        loadStoredHistory()
    }

    private func loadStoredHistory() {
        do {
            history = Self.limitedHistory(try historyStore.load())
            historyStorageWarning = nil
        } catch {
            history = []
            historyStorageWarning = error.localizedDescription
        }
    }

    private static func limitedHistory(_ entries: [SortHistoryEntry]) -> [SortHistoryEntry] {
        var seen = Set<UUID>()
        let sorted = entries.sorted { lhs, rhs in
            if lhs.completedAt == rhs.completedAt {
                return lhs.id.uuidString > rhs.id.uuidString
            }
            return lhs.completedAt > rhs.completedAt
        }
        var limited: [SortHistoryEntry] = []
        for entry in sorted where seen.insert(entry.id).inserted {
            limited.append(entry)
            if limited.count >= historyLimit { break }
        }
        return limited
    }

    @discardableResult
    private func recordHistory(for result: MoveResult) -> SortHistoryEntry {
        let entry = SortHistoryEntry(completedAt: Date(), result: result)
        history = Self.limitedHistory([entry] + history)
        saveHistory()
        return entry
    }

    private func saveHistory() {
        do {
            try historyStore.save(history)
            historyStorageWarning = nil
        } catch {
            historyStorageWarning = error.localizedDescription
        }
    }

    private func markHistoryUndone(_ id: UUID, at date: Date = Date()) {
        guard let index = history.firstIndex(where: { $0.id == id }),
              history[index].undoneAt == nil else {
            return
        }
        history[index].undoneAt = date
        saveHistory()
    }

    public var intervalMinutes: Int {
        choice.fixedMinutes ?? customMinutes
    }

    public var isBusy: Bool { isSorting || isUndoing }

    public var canUndo: Bool {
        result != nil && !isBusy && !isScanning
    }

    public var intervalSummary: String {
        if choice == .oneDay {
            return "每天 \(dayStartTimeLabel) 起"
        }
        let minutes = intervalMinutes
        if minutes % 1440 == 0 {
            return "每 \(minutes / 1440) 天"
        }
        if minutes % 60 == 0 {
            return "每 \(minutes / 60) 小时"
        }
        return "每 \(minutes) 分钟"
    }

    public var dayStartTimeLabel: String {
        String(format: "%02d:%02d", dayStartMinutes / 60, dayStartMinutes % 60)
    }

    public var intervalDetail: String {
        if choice == .oneDay {
            return "每天从 \(dayStartTimeLabel) 开始，到次日同一时间"
        }
        return "从每天 00:00 开始，按固定长度切分"
    }

    private var effectiveDayStartMinutes: Int {
        choice == .oneDay ? dayStartMinutes : 0
    }

    // MARK: - Folder selection

    public func chooseFolder() {
        guard !isBusy else { return }
        let panel = NSOpenPanel()
        panel.title = "选择要整理的文件夹"
        panel.message = "选择包含照片的大文件夹。会递归扫描所有子目录；根目录中已生成的时间文件夹会跳过。"
        panel.prompt = "选择文件夹"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = false
        panel.allowsMultipleSelection = false
        panel.treatsFilePackagesAsDirectories = false
        panel.resolvesAliases = true

        if panel.runModal() == .OK, let url = panel.url {
            selectFolder(url)
        }
    }

    public func selectFolder(_ url: URL) {
        guard !isBusy else { return }
        let normalized = url.standardizedFileURL
        guard isPlainDirectory(normalized) else {
            errorMessage = "请拖入或选择一个普通的文件夹，而不是应用程序、文件包或单个文件。"
            return
        }

        scanTask?.cancel()
        scanGeneration += 1
        folderURL = normalized
        plan = nil
        result = nil
        currentHistoryEntryID = nil
        expandedGroupIDs = []
        errorMessage = nil
        undoCompletionMessage = nil
        startScan(
            folder: normalized,
            intervalMinutes: intervalMinutes,
            includeXMPCompanions: moveXMPCompanions,
            dayStartMinutes: effectiveDayStartMinutes,
            debounce: false
        )
    }

    private func isPlainDirectory(_ url: URL) -> Bool {
        guard url.isFileURL else { return false }
        guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey]) else {
            return false
        }
        return values.isDirectory == true && values.isPackage != true
    }

    // MARK: - Drop handling

    public func acceptDrop(providers: [NSItemProvider]) -> Bool {
        guard !isBusy else { return false }
        guard providers.count == 1, let provider = providers.first,
              provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) else {
            errorMessage = providers.count > 1
                ? "一次只能拖入一个文件夹，请逐个整理。"
                : "没有读取到文件夹，请从访达重新拖入一个文件夹。"
            return false
        }

        provider.loadItem(
            forTypeIdentifier: UTType.fileURL.identifier,
            options: nil
        ) { [weak self] item, _ in
            let droppedURL: URL?
            if let data = item as? Data {
                droppedURL = URL(dataRepresentation: data, relativeTo: nil)
            } else if let url = item as? URL {
                droppedURL = url
            } else if let url = item as? NSURL {
                droppedURL = url as URL
            } else if let text = item as? String {
                droppedURL = URL(string: text)
            } else {
                droppedURL = nil
            }

            Task { @MainActor [weak self] in
                guard let self else { return }
                if let droppedURL, droppedURL.isFileURL {
                    self.selectFolder(droppedURL)
                } else {
                    self.errorMessage = "没有读取到文件夹，请从访达重新拖入一个文件夹。"
                }
            }
        }
        return true
    }

    // MARK: - Interval settings

    public func setChoice(_ newChoice: IntervalChoice) {
        guard newChoice != choice, !isBusy else { return }
        choice = newChoice
        defaults.set(newChoice.rawValue, forKey: Self.choiceKey)
        rescan(debounce: false)
    }

    public func setCustomMinutes(_ newValue: Int) {
        let clamped = min(
            max(newValue, GroupingSchedule.allowedMinutes.lowerBound),
            GroupingSchedule.allowedMinutes.upperBound
        )
        guard clamped != customMinutes, !isBusy else { return }
        customMinutes = clamped
        defaults.set(clamped, forKey: Self.customMinutesKey)
        if choice == .custom {
            rescan(debounce: true)
        }
    }

    public func setMoveXMPCompanions(_ enabled: Bool) {
        guard enabled != moveXMPCompanions, !isBusy else { return }
        moveXMPCompanions = enabled
        defaults.set(enabled, forKey: Self.moveXMPCompanionsKey)
        rescan(debounce: false)
    }

    public func setDayStartMinutes(_ newValue: Int, debounce: Bool = false) {
        let clamped = min(
            max(newValue, GroupingSchedule.allowedDayStartMinutes.lowerBound),
            GroupingSchedule.allowedDayStartMinutes.upperBound
        )
        guard clamped != dayStartMinutes, !isBusy else { return }
        dayStartMinutes = clamped
        defaults.set(clamped, forKey: Self.dayStartMinutesKey)
        if choice == .oneDay {
            dayStartRescanTask?.cancel()
            if debounce {
                dayStartRescanTask = Task { [weak self] in
                    try? await Task.sleep(nanoseconds: 180_000_000)
                    guard let self, !Task.isCancelled, !self.isBusy,
                          self.choice == .oneDay else {
                        return
                    }
                    self.rescan(debounce: false)
                }
            } else {
                rescan(debounce: false)
            }
        }
    }

    // MARK: - Scanning and sorting

    public func rescan(debounce: Bool = false) {
        guard let folderURL, !isBusy else { return }
        scanTask?.cancel()
        scanGeneration += 1
        startScan(
            folder: folderURL,
            intervalMinutes: intervalMinutes,
            includeXMPCompanions: moveXMPCompanions,
            dayStartMinutes: effectiveDayStartMinutes,
            debounce: debounce
        )
    }

    public func reloadCurrentFolder() {
        guard !isBusy, folderURL != nil else { return }
        result = nil
        currentHistoryEntryID = nil
        errorMessage = nil
        plan = nil
        expandedGroupIDs = []
        rescan(debounce: false)
    }

    private func startScan(
        folder: URL,
        intervalMinutes: Int,
        includeXMPCompanions: Bool,
        dayStartMinutes: Int,
        debounce: Bool
    ) {
        let generation = scanGeneration
        isScanning = true
        if plan?.intervalMinutes != intervalMinutes {
            plan = nil
            expandedGroupIDs = []
        }

        let zone = timeZone
        scanTask = Task { [weak self] in
            if debounce {
                try? await Task.sleep(nanoseconds: 220_000_000)
            }
            guard !Task.isCancelled else { return }

            do {
                let newPlan = try await Task.detached(priority: .userInitiated) {
                    try Planner.makePlan(
                        folderURL: folder,
                        intervalMinutes: intervalMinutes,
                        timeZone: zone,
                        moveXMPCompanions: includeXMPCompanions,
                        dayStartMinutes: dayStartMinutes
                    )
                }.value
                guard let self, !Task.isCancelled, self.scanGeneration == generation else {
                    return
                }
                self.plan = newPlan
                self.expandedGroupIDs = Set(newPlan.groups.prefix(2).map(\.start))
                self.isScanning = false
            } catch {
                guard let self, !Task.isCancelled, self.scanGeneration == generation else {
                    return
                }
                self.plan = nil
                self.expandedGroupIDs = []
                self.isScanning = false
                self.errorMessage = Self.message(for: error)
            }
        }
    }

    public func startSorting() {
        guard !isBusy, !isScanning, let currentPlan = plan, !currentPlan.isEmpty else {
            return
        }
        let generation = scanGeneration
        isSorting = true
        undoCompletionMessage = nil

        Task { [weak self] in
            do {
                let moveResult = try await Task.detached(priority: .userInitiated) {
                    try FileMover.execute(currentPlan)
                }.value
                guard let self, self.scanGeneration == generation else { return }
                self.isSorting = false
                self.plan = nil
                self.expandedGroupIDs = []
                self.result = moveResult
                let entry = self.recordHistory(for: moveResult)
                self.currentHistoryEntryID = entry.id
            } catch {
                guard let self else { return }
                self.isSorting = false
                self.errorMessage = Self.message(for: error)
                // The preview is stale after any failed attempt. The rescan
                // reflects what is actually left in the folder and waits for
                // the user to confirm a fresh preview.
                self.rescan(debounce: false)
            }
        }
    }

    /// Reverses the successful sort shown on the current completion page.
    /// It restores the exact original paths and removes time folders created
    /// by that sort when they are empty. Nothing is overwritten.
    public func undoLastSort() {
        guard let currentResult = result,
              let historyID = currentHistoryEntryID,
              !isBusy, !isScanning else { return }
        beginUndo(result: currentResult, historyID: historyID)
    }

    /// Reverses a successful sort chosen from the persistent history. The
    /// complete undo preflight still applies; an operation cannot be undone
    /// twice, and later operations may need to be undone first if they moved
    /// the same files again.
    public func undoHistoryEntry(_ entry: SortHistoryEntry) {
        undoHistoryEntry(id: entry.id)
    }

    public func undoHistoryEntry(id: UUID) {
        guard let entry = history.first(where: { $0.id == id }),
              !entry.isUndone, !isBusy, !isScanning else { return }
        beginUndo(result: entry.result, historyID: id)
    }

    private func beginUndo(result: MoveResult, historyID: UUID) {
        let generation = scanGeneration
        isUndoing = true

        Task { [weak self] in
            do {
                let undoResult = try await Task.detached(priority: .userInitiated) {
                    try FileMover.undo(result)
                }.value
                guard let self, self.scanGeneration == generation else { return }
                self.isUndoing = false
                self.markHistoryUndone(historyID)
                if self.currentHistoryEntryID == historyID {
                    self.result = nil
                    self.currentHistoryEntryID = nil
                    self.expandedGroupIDs = []
                }
                self.undoCompletionMessage = Self.undoSummary(undoResult)
                if self.result == nil,
                   self.folderURL?.standardizedFileURL.path
                    == result.rootURL.standardizedFileURL.path {
                    self.rescan(debounce: false)
                }
            } catch {
                guard let self else { return }
                self.isUndoing = false
                self.errorMessage = Self.message(for: error)
            }
        }
    }

    public func clearError() {
        errorMessage = nil
    }

    public func clearUndoCompletion() {
        undoCompletionMessage = nil
    }

    public func revealInFinder() {
        guard let folderURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([folderURL])
    }

    // MARK: - Group expansion

    public func toggleGroup(_ id: Date) {
        if expandedGroupIDs.contains(id) {
            expandedGroupIDs.remove(id)
        } else {
            expandedGroupIDs.insert(id)
        }
    }

    private static func message(for error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
    }

    private static func undoSummary(_ result: UndoResult) -> String {
        let removed = result.removedDirectoryURLs.count
        let folderText = removed > 0
            ? "，并移除了 \(removed) 个本次新建的空文件夹"
            : ""
        let recreated = result.recreatedDirectoryURLs.count
        let recreatedText = recreated > 0
            ? "，并重建了 \(recreated) 个被删除的原文件夹"
            : ""
        let xmpCount = result.restoredXMPCount
        let xmpText = xmpCount > 0 ? "，\(xmpCount) 个 XMP 附属文件也已放回" : ""
        return "已撤回所选整理：\(result.restoredCount) 个文件已回到原来的位置\(recreatedText)\(xmpText)\(folderText)。"
    }
}
