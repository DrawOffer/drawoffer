import Foundation

/// Beijing time, the one time zone the product shows and counts days in.
///
/// Times travel as UTC ISO 8601; only their wall-clock reading is fixed to Asia/Shanghai, whatever
/// zone the Mac is set to. Use `Beijing.calendar` for day math and `Beijing.formatter` for display
/// instead of `Calendar.current`, `TimeZone.current` or a bare `DateFormatter()`.
public enum Beijing {
    public static let identifier = "Asia/Shanghai"
    public static let timeZone = TimeZone(identifier: identifier) ?? TimeZone(secondsFromGMT: 8 * 3600)!

    /// Gregorian, Beijing zone, current locale for week rules that callers do not set themselves.
    public static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.locale = Locale.current
        return calendar
    }()

    public static let chinese = Locale(identifier: "zh_CN")
    public static let posix = Locale(identifier: "en_US_POSIX")

    /// 把时间写成文字：格式器按格式复用，可以放心在界面里反复调用。
    public static func text(_ date: Date, _ pattern: String, locale: Locale = .current) -> String {
        Formatters.shared.string(date, pattern, locale: locale, timeZone: timeZone)
    }

    /// A new formatter that reads dates in Beijing time. Creating one is slow: use `text` unless you need the object itself.
    public static func formatter(_ pattern: String? = nil, locale: Locale? = nil) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        if let locale { formatter.locale = locale }
        if let pattern { formatter.dateFormat = pattern }
        return formatter
    }
}
