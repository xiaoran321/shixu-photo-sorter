import Foundation

/// A date and time recovered from a file name.
public struct ParsedFilenameDate: Equatable, Sendable {
    public let date: Date
    public let matchedText: String

    public init(date: Date, matchedText: String) {
        self.date = date
        self.matchedText = matchedText
    }
}

/// Extracts a local calendar date and time written inside a file name.
///
/// Supported examples:
/// - `IMG_20240501_123456.ARW`
/// - `DSC_2024-05-01_12-34-56.JPG`
/// - `Screenshot 2024-05-01 at 12.34.56.png`
///
/// A date without a time, a time without seconds, and impossible calendar
/// values are intentionally rejected. Only the file name is inspected; file
/// contents and EXIF metadata are never read by this parser.
public enum FilenameDateParser {
    private struct Pattern {
        let expression: NSRegularExpression

        init(_ source: String) {
            // These patterns are compile-time constants covered by unit tests.
            // A failed build here is a programming error, not user input.
            self.expression = try! NSRegularExpression(
                pattern: source,
                options: [.caseInsensitive]
            )
        }
    }

    private static let patterns: [Pattern] = [
        // 2024-05-01 12:34:56, 2024_05_01_12-34-56,
        // 2024.05.01T12.34.56, Screenshot 2024-05-01 at 12.34.56
        Pattern(#"(?<!\d)(\d{4})[-_.](\d{1,2})[-_.](\d{1,2})(?:[ _\-T]+|[ _\-]+at[ _\-]+)(\d{1,2})[-_.:](\d{1,2})[-_.:](\d{1,2})(?!\d)"#),

        // 2024-05-01_123456, 2024-05-01-123456, 2024-05-01_123456.123
        Pattern(#"(?<!\d)(\d{4})[-_.](\d{1,2})[-_.](\d{1,2})[ _\-T]?(\d{2})(\d{2})(\d{2})(?:[.,_-]\d{1,3})?(?!\d)"#),

        // 20240501123456, 20240501_123456, 20240501-123456,
        // 20240501123456_123 (up to three fractional-second digits)
        Pattern(#"(?<!\d)(\d{4})(\d{2})(\d{2})[ _\-T]?(\d{2})(\d{2})(\d{2})(?:[.,_-]\d{1,3})?(?!\d)"#)
    ]

    /// Parses `filename` as a wall-clock date/time in `timeZone`.
    ///
    /// - Parameters:
    ///   - filename: The file name (an extension is ignored if present).
    ///   - timeZone: The time zone used to interpret the wall-clock value.
    /// - Returns: The first valid date/time found, or `nil`.
    public static func parse(
        _ filename: String,
        timeZone: TimeZone = .current
    ) -> ParsedFilenameDate? {
        let baseName = (filename as NSString).deletingPathExtension
        guard !baseName.isEmpty else { return nil }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "en_US_POSIX")

        let fullRange = NSRange(baseName.startIndex..<baseName.endIndex, in: baseName)
        var result: ParsedFilenameDate?

        for pattern in patterns {
            pattern.expression.enumerateMatches(
                in: baseName,
                options: [],
                range: fullRange
            ) { match, _, stop in
                guard let match else { return }
                guard let values = integerGroups(in: match, text: baseName) else { return }
                guard let date = makeDate(values: values, calendar: calendar) else { return }
                guard let matchRange = Range(match.range, in: baseName) else { return }

                result = ParsedFilenameDate(
                    date: date,
                    matchedText: String(baseName[matchRange])
                )
                stop.pointee = true
            }
            if result != nil {
                break
            }
        }
        return result
    }

    private static func integerGroups(
        in match: NSTextCheckingResult,
        text: String
    ) -> [Int]? {
        // Every supported pattern has six capture groups: Y, M, D, h, m, s.
        guard match.numberOfRanges == 7 else { return nil }
        var values: [Int] = []
        values.reserveCapacity(6)
        for index in 1...6 {
            let range = match.range(at: index)
            guard range.location != NSNotFound,
                  let swiftRange = Range(range, in: text),
                  let value = Int(text[swiftRange]) else {
                return nil
            }
            values.append(value)
        }
        return values
    }

    private static func makeDate(values: [Int], calendar: Calendar) -> Date? {
        guard values.count == 6 else { return nil }
        let year = values[0]
        let month = values[1]
        let day = values[2]
        let hour = values[3]
        let minute = values[4]
        let second = values[5]

        guard (1900...2099).contains(year),
              (1...12).contains(month),
              (1...31).contains(day),
              (0...23).contains(hour),
              (0...59).contains(minute),
              (0...59).contains(second) else {
            return nil
        }

        var components = DateComponents()
        components.calendar = calendar
        components.timeZone = calendar.timeZone
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second

        guard let date = calendar.date(from: components) else { return nil }
        let actual = calendar.dateComponents(
            [.year, .month, .day, .hour, .minute, .second],
            from: date
        )
        guard actual.year == year,
              actual.month == month,
              actual.day == day,
              actual.hour == hour,
              actual.minute == minute,
              actual.second == second else {
            // Calendar.date(from:) can normalise values such as February 30
            // or a wall-clock time that does not exist during a DST change.
            return nil
        }
        return date
    }
}
