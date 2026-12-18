import Foundation
import ImageIO

/// A date/time recovered from image metadata and the tag it came from.
public struct ParsedEXIFDate: Equatable, Sendable {
    public let date: Date
    public let rawValue: String
    public let source: TimeSource

    public init(date: Date, rawValue: String, source: TimeSource) {
        self.date = date
        self.rawValue = rawValue
        self.source = source
    }
}

/// Parses the value of an EXIF/TIFF date-time tag.
///
/// EXIF normally uses `YYYY:MM:DD HH:MM:SS`. A few cameras write dash- or
/// slash-separated dates, fractional seconds, or an ISO-style `T`. Offset
/// suffixes are accepted but intentionally not applied: the value is grouped
/// as the camera's wall-clock timestamp, just like a filename timestamp.
public enum EXIFDateTimeParser {
    private static let expression = try! NSRegularExpression(
        pattern: #"^\s*(\d{4})[:\-/.](\d{1,2})[:\-/.](\d{1,2})[ T](\d{1,2}):(\d{1,2}):(\d{1,2})(?:\.\d+)?(?:Z|[+\-]\d{2}:?\d{2})?\s*$"#,
        options: [.caseInsensitive]
    )

    public static func parse(
        _ rawValue: String,
        timeZone: TimeZone = .current
    ) -> Date? {
        let cleaned = rawValue.trimmingCharacters(
            in: CharacterSet.whitespacesAndNewlines.union(
                CharacterSet(charactersIn: "\0")
            )
        )
        guard !cleaned.isEmpty else { return nil }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Locale(identifier: "en_US_POSIX")

        let range = NSRange(cleaned.startIndex..<cleaned.endIndex, in: cleaned)
        guard let match = expression.firstMatch(in: cleaned, options: [], range: range),
              match.numberOfRanges == 7 else {
            return nil
        }

        var values: [Int] = []
        values.reserveCapacity(6)
        for index in 1...6 {
            let groupRange = match.range(at: index)
            guard groupRange.location != NSNotFound,
                  let swiftRange = Range(groupRange, in: cleaned),
                  let value = Int(cleaned[swiftRange]) else {
                return nil
            }
            values.append(value)
        }
        return FilenameDateParser.makeDate(values: values, calendar: calendar)
    }
}

/// Reads EXIF date tags through macOS ImageIO without decoding the full image.
///
/// Tag priority is DateTimeOriginal (capture time), DateTimeDigitized, then
/// the TIFF DateTime (modified time). Files that ImageIO cannot read as an
/// image, or that have no valid date tag, simply return `nil`.
public enum EXIFDateTimeReader {
    public static func read(
        from url: URL,
        timeZone: TimeZone = .current
    ) -> ParsedEXIFDate? {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithURL(url as CFURL, options) else {
            return nil
        }
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, options)
            as? [CFString: Any] else {
            return nil
        }

        let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any]
        if let raw = exif?[kCGImagePropertyExifDateTimeOriginal] as? String,
           let date = EXIFDateTimeParser.parse(raw, timeZone: timeZone) {
            return ParsedEXIFDate(
                date: date,
                rawValue: clean(raw),
                source: .exifDateTimeOriginal
            )
        }
        if let raw = exif?[kCGImagePropertyExifDateTimeDigitized] as? String,
           let date = EXIFDateTimeParser.parse(raw, timeZone: timeZone) {
            return ParsedEXIFDate(
                date: date,
                rawValue: clean(raw),
                source: .exifDateTimeDigitized
            )
        }

        let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        if let raw = tiff?[kCGImagePropertyTIFFDateTime] as? String,
           let date = EXIFDateTimeParser.parse(raw, timeZone: timeZone) {
            return ParsedEXIFDate(
                date: date,
                rawValue: clean(raw),
                source: .exifDateTime
            )
        }
        return nil
    }

    private static func clean(_ raw: String) -> String {
        raw.trimmingCharacters(
            in: CharacterSet.whitespacesAndNewlines.union(
                CharacterSet(charactersIn: "\0")
            )
        )
    }
}
