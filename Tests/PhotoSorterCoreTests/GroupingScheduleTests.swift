import Foundation
import Testing
@testable import PhotoSorterCore

@Suite struct GroupingScheduleTests {
    private func date(_ name: String) throws -> Date {
        try #require(FilenameDateParser.parse(name, timeZone: shanghai)?.date)
    }

    @Test func oneHourWindowUsesHalfOpenBoundaries() throws {
        let schedule = try GroupingSchedule(intervalMinutes: 60)
        let calendar = gregorianCalendar()
        let before = schedule.window(
            containing: try date("IMG_20240501_105959.jpg"),
            calendar: calendar
        )
        let atBoundary = schedule.window(
            containing: try date("IMG_20240501_110000.jpg"),
            calendar: calendar
        )

        #expect(schedule.directoryName(for: before, calendar: calendar)
            == "2024-05-01 10.00 - 2024-05-01 11.00")
        #expect(schedule.directoryName(for: atBoundary, calendar: calendar)
            == "2024-05-01 11.00 - 2024-05-01 12.00")
        #expect(before.end == atBoundary.start)
    }

    @Test func dailyWindowEndsAtNextMidnight() throws {
        let schedule = try GroupingSchedule(intervalMinutes: 1440)
        let calendar = gregorianCalendar()
        let window = schedule.window(
            containing: try date("IMG_20240501_235959.jpg"),
            calendar: calendar
        )
        #expect(schedule.directoryName(for: window, calendar: calendar)
            == "2024-05-01 00.00 - 2024-05-02 00.00")
    }

    @Test func ninetyMinuteWindowsStayWithinTheDay() throws {
        let schedule = try GroupingSchedule(intervalMinutes: 90)
        let calendar = gregorianCalendar()
        let window = schedule.window(
            containing: try date("IMG_20240501_235959.jpg"),
            calendar: calendar
        )
        #expect(schedule.directoryName(for: window, calendar: calendar)
            == "2024-05-01 22.30 - 2024-05-02 00.00")
    }

    @Test func intervalsAreValidated() {
        #expect(throws: ScheduleError.intervalOutOfRange(0)) {
            try GroupingSchedule(intervalMinutes: 0)
        }
        #expect(throws: ScheduleError.intervalOutOfRange(1441)) {
            try GroupingSchedule(intervalMinutes: 1441)
        }
        #expect(throws: Never.self) {
            try GroupingSchedule(intervalMinutes: 1)
        }
        #expect(throws: Never.self) {
            try GroupingSchedule(intervalMinutes: 1440)
        }
    }

    @Test func timeZoneChangesTheLocalDay() throws {
        let utc = TimeZone(identifier: "UTC")!
        let newYork = TimeZone(identifier: "America/New_York")!
        let date = try #require(
            FilenameDateParser.parse("IMG_20240502_003000.jpg", timeZone: utc)?.date
        )
        let schedule = try GroupingSchedule(intervalMinutes: 1440)
        let utcCalendar = gregorianCalendar(utc)
        let newYorkCalendar = gregorianCalendar(newYork)
        let utcWindow = schedule.window(containing: date, calendar: utcCalendar)
        let nyWindow = schedule.window(containing: date, calendar: newYorkCalendar)

        #expect(schedule.directoryName(for: utcWindow, calendar: utcCalendar)
            == "2024-05-02 00.00 - 2024-05-03 00.00")
        #expect(schedule.directoryName(for: nyWindow, calendar: newYorkCalendar)
            == "2024-05-01 00.00 - 2024-05-02 00.00")
    }

    @Test func oneDayWindowCanStartAtCustomLocalTime() throws {
        let schedule = try GroupingSchedule(intervalMinutes: 1440, dayStartMinutes: 120)
        let calendar = gregorianCalendar()
        let beforeBoundary = schedule.window(
            containing: try date("IMG_20240501_015959.jpg"),
            calendar: calendar
        )
        let atBoundary = schedule.window(
            containing: try date("IMG_20240501_020000.jpg"),
            calendar: calendar
        )

        #expect(schedule.directoryName(for: beforeBoundary, calendar: calendar)
            == "2024-04-30 02.00 - 2024-05-01 02.00")
        #expect(schedule.directoryName(for: atBoundary, calendar: calendar)
            == "2024-05-01 02.00 - 2024-05-02 02.00")
        #expect(beforeBoundary.end == atBoundary.start)

        let earlyNextDay = schedule.window(
            containing: try date("IMG_20240502_010000.jpg"),
            calendar: calendar
        )
        #expect(earlyNextDay == atBoundary)
    }

    @Test func customDayStartIsValidatedAndOnlyAllowedForDailyInterval() {
        #expect(throws: ScheduleError.dayStartOutOfRange(-1)) {
            try GroupingSchedule(intervalMinutes: 1440, dayStartMinutes: -1)
        }
        #expect(throws: ScheduleError.dayStartOutOfRange(1440)) {
            try GroupingSchedule(intervalMinutes: 1440, dayStartMinutes: 1440)
        }
        #expect(throws: ScheduleError.dayStartRequiresDailyInterval(120)) {
            try GroupingSchedule(intervalMinutes: 60, dayStartMinutes: 120)
        }
        #expect(throws: Never.self) {
            try GroupingSchedule(intervalMinutes: 1440, dayStartMinutes: 120)
        }
        #expect(throws: Never.self) {
            try GroupingSchedule(intervalMinutes: 1440, dayStartMinutes: 1439)
        }
    }
}
