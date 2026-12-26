import Foundation

/// A calendar day without a time or a time zone, so a plan never shifts when the clock does.
public struct Day: Codable, Hashable, Comparable, Sendable, Identifiable {
    /// Days since 1 January 1970.
    public var number: Int
    public var id: Int { number }

    public init(number: Int) { self.number = number }

    public init(_ date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    public init(year: Int, month: Int, day: Int) {
        let date = Self.utc.date(from: DateComponents(year: year, month: month, day: day)) ?? .distantPast
        number = Int((date.timeIntervalSince1970 / 86400).rounded(.down))
    }

    public init(from decoder: any Decoder) throws {
        number = try decoder.singleValueContainer().decode(Int.self)
    }

    public func encode(to encoder: any Encoder) throws {
        var box = encoder.singleValueContainer()
        try box.encode(number)
    }

    /// Monday is 0.
    public var weekday: Int { ((number + 3) % 7 + 7) % 7 }
    public var monday: Day { self - weekday }

    public var components: DateComponents {
        Self.utc.dateComponents([.year, .month, .day], from: utcDate)
    }

    public func date(minutes: Int = 0, calendar: Calendar = .current) -> Date {
        var parts = components
        parts.hour = minutes / 60
        parts.minute = minutes % 60
        return calendar.date(from: parts) ?? utcDate
    }

    public enum Style: Sendable { case short, long, full, weekday }

    public func text(_ style: Style) -> String {
        let base = Date.FormatStyle(locale: Locale(identifier: "en_GB"), calendar: Self.utc, timeZone: .gmt)
        return switch style {
        case .short: utcDate.formatted(base.day().month(.abbreviated))
        case .long: utcDate.formatted(base.day().month(.wide).year())
        case .full: utcDate.formatted(base.weekday(.wide).day().month(.wide)).replacingOccurrences(of: ",", with: "")
        case .weekday: utcDate.formatted(base.weekday(.wide))
        }
    }

    public static let names = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    public static let fullNames = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    public static func < (a: Day, b: Day) -> Bool { a.number < b.number }
    public static func + (a: Day, b: Int) -> Day { Day(number: a.number + b) }
    public static func - (a: Day, b: Int) -> Day { Day(number: a.number - b) }
    public static func - (a: Day, b: Day) -> Int { a.number - b.number }

    private var utcDate: Date { Date(timeIntervalSince1970: Double(number) * 86400) }
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()
}
