import Foundation

public enum ScheduleError: Error, LocalizedError, Equatable, Sendable {
    case intervalOutOfRange(Int)

    public var errorDescription: String? {
        switch self {
        case .intervalOutOfRange(let value):
            return "分类间隔必须在 1 到 1440 分钟之间，当前为 \(value) 分钟。"
        }
    }
}

/// A half-open local-time interval: `[start, end)`.
public struct DateWindow: Equatable, Hashable, Sendable {
    public let start: Date
    public let end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }
}

/// Splits local calendar days into fixed-length windows anchored at 00:00.
///
/// The shortest window is one minute and the longest is one day. Because
/// windows never span more than one local day, every timestamp belongs to
/// exactly one window.
public struct GroupingSchedule: Equatable, Sendable {
    public static let allowedMinutes = 1...1440

    public let intervalMinutes: Int

    public init(intervalMinutes: Int) throws {
        guard Self.allowedMinutes.contains(intervalMinutes) else {
            throw ScheduleError.intervalOutOfRange(intervalMinutes)
        }
        self.intervalMinutes = intervalMinutes
    }

    public func window(containing date: Date, calendar: Calendar) -> DateWindow {
        let components = calendar.dateComponents([.hour, .minute], from: date)
        let minuteOfDay = (components.hour ?? 0) * 60 + (components.minute ?? 0)
        let index = minuteOfDay / intervalMinutes
        let dayStart = calendar.startOfDay(for: date)
        let start = calendar.date(
            byAdding: .minute,
            value: index * intervalMinutes,
            to: dayStart
        ) ?? dayStart
        let end = calendar.date(
            byAdding: .minute,
            value: intervalMinutes,
            to: start
        ) ?? start.addingTimeInterval(TimeInterval(intervalMinutes * 60))
        return DateWindow(start: start, end: end)
    }

    public func directoryName(for window: DateWindow, calendar: Calendar) -> String {
        "\(Self.label(for: window.start, calendar: calendar)) - \(Self.label(for: window.end, calendar: calendar))"
    }

    /// Formats a boundary as `YYYY-MM-DD HH.mm` in the calendar's time zone.
    /// Dots rather than colons avoid the Finder's colon-to-slash conversion.
    private static func label(for date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute],
            from: date
        )
        return String(
            format: "%04d-%02d-%02d %02d.%02d",
            parts.year ?? 0,
            parts.month ?? 0,
            parts.day ?? 0,
            parts.hour ?? 0,
            parts.minute ?? 0
        )
    }
}
