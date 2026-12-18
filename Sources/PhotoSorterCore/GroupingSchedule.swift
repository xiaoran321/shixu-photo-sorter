import Foundation

public enum ScheduleError: Error, LocalizedError, Equatable, Sendable {
    case intervalOutOfRange(Int)
    case dayStartOutOfRange(Int)
    case dayStartRequiresDailyInterval(Int)

    public var errorDescription: String? {
        switch self {
        case .intervalOutOfRange(let value):
            return "分类间隔必须在 1 到 1440 分钟之间，当前为 \(value) 分钟。"
        case .dayStartOutOfRange(let value):
            return "一天的开始时间必须在 00:00 到 23:59 之间，当前为 \(value) 分钟。"
        case .dayStartRequiresDailyInterval(let value):
            return "只有选择“1 天”间隔时才可自定义一天开始时间，当前为非整天间隔且开始时间为 \(value) 分钟。"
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
/// A one-day interval can optionally start at another local time, for example
/// 02:00. Then the window is `02:00–next day 02:00`, and a timestamp at 01:59
/// still belongs to the window that began on the previous calendar day.
public struct GroupingSchedule: Equatable, Sendable {
    public static let allowedMinutes = 1...1440
    public static let allowedDayStartMinutes = 0...1439

    public let intervalMinutes: Int
    public let dayStartMinutes: Int

    public init(intervalMinutes: Int, dayStartMinutes: Int = 0) throws {
        guard Self.allowedMinutes.contains(intervalMinutes) else {
            throw ScheduleError.intervalOutOfRange(intervalMinutes)
        }
        guard Self.allowedDayStartMinutes.contains(dayStartMinutes) else {
            throw ScheduleError.dayStartOutOfRange(dayStartMinutes)
        }
        guard intervalMinutes == 1440 || dayStartMinutes == 0 else {
            throw ScheduleError.dayStartRequiresDailyInterval(dayStartMinutes)
        }
        self.intervalMinutes = intervalMinutes
        self.dayStartMinutes = dayStartMinutes
    }

    public func window(containing date: Date, calendar: Calendar) -> DateWindow {
        if intervalMinutes == 1440 {
            return dailyWindow(containing: date, calendar: calendar)
        }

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

    private func dailyWindow(containing date: Date, calendar: Calendar) -> DateWindow {
        let dayStart = calendar.startOfDay(for: date)
        let todayBoundary = calendar.date(
            byAdding: .minute,
            value: dayStartMinutes,
            to: dayStart
        ) ?? dayStart

        let anchorDayStart: Date
        if date < todayBoundary {
            anchorDayStart = calendar.date(
                byAdding: .day,
                value: -1,
                to: dayStart
            ) ?? dayStart.addingTimeInterval(-86_400)
        } else {
            anchorDayStart = dayStart
        }

        let start = calendar.date(
            byAdding: .minute,
            value: dayStartMinutes,
            to: anchorDayStart
        ) ?? anchorDayStart
        let nextDayStart = calendar.date(
            byAdding: .day,
            value: 1,
            to: anchorDayStart
        ) ?? anchorDayStart.addingTimeInterval(86_400)
        let end = calendar.date(
            byAdding: .minute,
            value: dayStartMinutes,
            to: nextDayStart
        ) ?? nextDayStart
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
